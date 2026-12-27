# 定位本机官方 WorkBuddy 的 turing-sdk 与 Electron 宿主，并把路径写回 config.json。
# 为什么需要：官方客户端有两种布局（Program Files\WorkBuddy\versions\<ver> 与
# %LOCALAPPDATA%\Programs\WorkBuddyAI），版本号随客户端升级变化；写死版本目录在
# 升级后会失效，内置设备令牌供给器会报「SDK 目录不可用」。
param(
    [string]$ConfigPath,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $root 'config.json' }

function Find-TuringSdk {
    $candidates = @()
    foreach ($rootDir in @("${env:ProgramFiles}\WorkBuddy", "${env:LOCALAPPDATA}\Programs\WorkBuddyAI")) {
        if (-not (Test-Path -LiteralPath $rootDir)) { continue }
        $versions = Join-Path $rootDir 'versions'
        if (Test-Path -LiteralPath $versions) {
            foreach ($d in (Get-ChildItem -LiteralPath $versions -Directory | Sort-Object Name -Descending)) {
                $candidates += [pscustomobject]@{ Dir = $d.FullName; Hosts = @('WorkBuddy-app.exe', 'WorkBuddy.exe') }
            }
        }
        $candidates += [pscustomobject]@{ Dir = $rootDir; Hosts = @('WorkBuddyAI.exe', 'WorkBuddy-app.exe') }
    }
    foreach ($c in $candidates) {
        $sdk = Join-Path $c.Dir 'resources\app.asar.unpacked\native\turing-sdk'
        if (-not ((Test-Path -LiteralPath (Join-Path $sdk 'index.cjs')) -or
                  (Test-Path -LiteralPath (Join-Path $sdk 'build\Release\turing_sdk.node')))) { continue }
        foreach ($h in $c.Hosts) {
            $hostExe = Join-Path $c.Dir $h
            if (Test-Path -LiteralPath $hostExe) {
                return [pscustomobject]@{ SdkDir = $sdk; NodeExe = $hostExe }
            }
        }
    }
    return $null
}

$found = Find-TuringSdk
if (-not $found) {
    if (-not $Quiet) { Write-Host '未找到本机官方 WorkBuddy 的 turing-sdk；请确认已安装官方客户端，或在 config.json 里手工填写。' }
    exit 1
}
if (-not $Quiet) {
    Write-Host ("SDK 目录 : {0}" -f $found.SdkDir)
    Write-Host ("宿主程序 : {0}" -f $found.NodeExe)
}

if (-not (Test-Path -LiteralPath $ConfigPath)) {
    # config.json 尚未生成（首次启动由程序写）：把结果输出给调用方。
    Write-Output ('#SDK_DIR#' + $found.SdkDir)
    Write-Output ('#NODE_EXE#' + $found.NodeExe)
    exit 0
}
# -Quiet 的调用方（更新设备令牌.ps1）靠这两行机读结果，无论是否改写了配置都输出。
if ($Quiet) {
    Write-Output ('#SDK_DIR#' + $found.SdkDir)
    Write-Output ('#NODE_EXE#' + $found.NodeExe)
}

try {
    $cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
} catch {
    if (-not $Quiet) { Write-Host ("config.json 解析失败：{0}" -f $_.Exception.Message) }
    exit 1
}
if (-not $cfg.upstream) {
    if (-not $Quiet) { Write-Host 'config.json 缺少 upstream 段，未改动。' }
    exit 1
}
$changed = $false
if ($cfg.upstream.device_token_sdk_dir -ne $found.SdkDir) { $cfg.upstream.device_token_sdk_dir = $found.SdkDir; $changed = $true }
if ($cfg.upstream.device_token_node -ne $found.NodeExe) { $cfg.upstream.device_token_node = $found.NodeExe; $changed = $true }
if ($changed) {
    # 程序读配置会剥 BOM，但写回统一用 UTF-8 无 BOM，避免外部工具解析失败。
    $json = $cfg | ConvertTo-Json -Depth 32
    [IO.File]::WriteAllText($ConfigPath, $json, (New-Object System.Text.UTF8Encoding($false)))
    if (-not $Quiet) { Write-Host '已更新 config.json 的 upstream.device_token_sdk_dir / device_token_node。' }
} elseif (-not $Quiet) {
    Write-Host 'config.json 里的设备令牌路径已是最新，无需改动。'
}
exit 0
