# 一键接入设备令牌：定位本机官方 WorkBuddy 的 turing-sdk，生成 v3 令牌并写
# device-token.txt、推送到本机面板（需要 config.json 里已有 api_key）。
# 令牌正文不打印、不落日志；文件权限仅当前用户可读写。
param(
    [string]$ConfigPath,
    [string]$PanelUrl = 'http://127.0.0.1:7863',
    [switch]$NoPush,
    [switch]$NoWrite
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $root 'config.json' }

$locator = Join-Path $root '定位设备令牌环境.ps1'
$sdkDir = $null
$nodeExe = $null
if (Test-Path -LiteralPath $locator) {
    $out = & $locator -ConfigPath $ConfigPath -Quiet 2>$null
    foreach ($line in ($out -split "`r?`n")) {
        if ($line -match '^#SDK_DIR#(.+)$') { $sdkDir = $Matches[1].Trim() }
        if ($line -match '^#NODE_EXE#(.+)$') { $nodeExe = $Matches[1].Trim() }
    }
}
if (-not $sdkDir -or -not $nodeExe) {
    if (Test-Path -LiteralPath $ConfigPath) {
        $cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.upstream.device_token_sdk_dir) { $sdkDir = $cfg.upstream.device_token_sdk_dir }
        if ($cfg.upstream.device_token_node) { $nodeExe = $cfg.upstream.device_token_node }
    }
}
if (-not $sdkDir -or -not $nodeExe) {
    Write-Host '[错误] 未找到官方 WorkBuddy 的 turing-sdk / 宿主程序，且 config.json 里也没有配置。'
    exit 1
}
if (-not (Test-Path -LiteralPath $sdkDir)) { Write-Host "[错误] SDK 目录不存在：$sdkDir"; exit 1 }
if (-not (Test-Path -LiteralPath $nodeExe)) { Write-Host "[错误] 宿主程序不存在：$nodeExe"; exit 1 }

$script = Join-Path $root 'generate-device-token.cjs'
if (-not (Test-Path -LiteralPath $script)) { Write-Host "[错误] 缺少 $script"; exit 1 }

$apiKey = $null
$tokenFile = Join-Path $root 'device-token.txt'
if (Test-Path -LiteralPath $ConfigPath) {
    try {
        $cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $apiKey = $cfg.api_key
    } catch {}
}

$argList = @($script, '--sdk', $sdkDir)
if (-not $NoWrite) { $argList += @('--out', $tokenFile) }
if (-not $NoPush) {
    if (-not $apiKey) {
        Write-Host '[提示] config.json 里没有 api_key，跳过推送，只写 device-token.txt。'
    } else {
        $argList += @('--push', $PanelUrl, '--api-key', $apiKey, '--ttl', '900')
    }
}

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $nodeExe
$psi.Arguments = ($argList | ForEach-Object { if ($_ -match '\s' -or $_ -eq '') { '"' + ($_ -replace '"','\"') + '"' } else { $_ } }) -join ' '
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.WorkingDirectory = $root
$psi.EnvironmentVariables['ELECTRON_RUN_AS_NODE'] = '1'
$psi.EnvironmentVariables['ELECTRON_NO_ATTACH_CONSOLE'] = '1'
$proc = [System.Diagnostics.Process]::Start($psi)
$stdout = $proc.StandardOutput.ReadToEnd()
$stderr = $proc.StandardError.ReadToEnd()
$proc.WaitForExit(60000) | Out-Null
if ($proc.ExitCode -ne 0) {
    Write-Host "[失败] 设备令牌生成失败（退出码 $($proc.ExitCode)）"
    if ($stderr.Trim()) { Write-Host $stderr.Trim() }
    if ($stdout.Trim()) { Write-Host $stdout.Trim() }
    exit 1
}
Write-Host ($stdout.Trim())
if (-not $NoWrite) {
    # 收紧文件 ACL：仅当前用户可读写。
    try { icacls $tokenFile /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null } catch {}
    if (Test-Path -LiteralPath $ConfigPath) {
        try {
            $cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if (-not $cfg.upstream.device_token_file) {
                $cfg.upstream.device_token_file = $tokenFile
                # 写回必须用 UTF-8 无 BOM：Set-Content -Encoding UTF8 在 PowerShell 5.1
                # 会带 BOM，其它工具（含本脚本自己的 Get-Content 往返）解析会炸。
                $json = $cfg | ConvertTo-Json -Depth 32
                [IO.File]::WriteAllText($ConfigPath, $json, (New-Object System.Text.UTF8Encoding($false)))
                Write-Host "已在 config.json 写入 upstream.device_token_file = $tokenFile"
            }
        } catch {}
    }
}
Write-Host '完成。若面板已在运行，文件会在几秒内热生效；CN 账号请在令牌就绪后重新登录。'
exit 0
