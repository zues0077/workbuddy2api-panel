# WorkBuddy2API 面板启动器（Windows）—— 双击 启动面板.bat 即可。
#
# 做三件事：
#   1) 首次运行按 config.example.json 生成 config.json，并写入随机 api_key
#      （程序自带的默认生成路径不会带设备令牌配置，所以这里自己播种）。
#   2) 自动定位本机官方 WorkBuddy 的 turing-sdk 与 Electron 宿主，写进
#      upstream.device_token_sdk_dir / upstream.device_token_node，
#      内置设备令牌供给器（4ea2c16）就会每 4 分钟自动刷新 X-Device-Token。
#   3) 启动 wb2api.exe（无窗口）；带 -Console 或 WB2A_CONSOLE=1 时用控制台版。
param(
    [switch]$Console,
    [string]$ConfigPath
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location -LiteralPath $root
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

function New-ApiKey {
    $bytes = New-Object byte[] 18
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $rng.Dispose()
    $b64 = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    return 'sk-' + $b64
}

function Write-Json($path, $obj) {
    $json = $obj | ConvertTo-Json -Depth 32
    [IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

$sdk = Find-TuringSdk

if (-not (Test-Path -LiteralPath $ConfigPath)) {
    $example = Join-Path $root 'config.example.json'
    if (Test-Path -LiteralPath $example) {
        $cfg = Get-Content -LiteralPath $example -Raw -Encoding UTF8 | ConvertFrom-Json
        $cfg.api_key = New-ApiKey
        $cfg.listen = '127.0.0.1:7863'
        if ($sdk) {
            $cfg.upstream.device_token_sdk_dir = $sdk.SdkDir
            $cfg.upstream.device_token_node = $sdk.NodeExe
            $cfg.upstream.device_token_intl = $false
        }
        $cfg.pool.max_in_flight = 2
        Write-Json $ConfigPath $cfg
        Write-Host '[初始化] 已生成 config.json（含随机 api_key）。'
    } else {
        Write-Host '[提示] 未找到 config.example.json，将由程序首次启动自行生成 config.json。'
    }
} elseif ($sdk) {
    # 已存在配置：只在为空时补，不覆盖用户手改过的路径。
    try {
        $cfg = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $dirty = $false
        if (-not $cfg.upstream.device_token_sdk_dir -and $sdk.SdkDir) {
            $cfg.upstream.device_token_sdk_dir = $sdk.SdkDir; $dirty = $true
        }
        if (-not $cfg.upstream.device_token_node -and $sdk.NodeExe) {
            $cfg.upstream.device_token_node = $sdk.NodeExe; $dirty = $true
        }
        if ($dirty) {
            Write-Json $ConfigPath $cfg
            Write-Host ("[设备令牌] 已写入本机 SDK 路径：{0}" -f $sdk.SdkDir)
        }
    } catch {
        Write-Host ("[警告] 读取 config.json 失败（未改动）：{0}" -f $_.Exception.Message)
    }
}

if ($sdk) {
    Write-Host ("[设备令牌] SDK = {0}" -f $sdk.SdkDir)
    Write-Host ("[设备令牌] 宿主 = {0}" -f $sdk.NodeExe)
} else {
    Write-Host '[提示] 未找到官方 WorkBuddy 的 turing-sdk；CN 账号接入设备令牌前会反复 401。'
    Write-Host '       装好官方客户端后重跑本脚本，或在面板「配置」里手工填 device_token_sdk_dir。'
}

$useConsole = $Console -or ($env:WB2A_CONSOLE -and $env:WB2A_CONSOLE -ne '0')
if ($useConsole) {
    & (Join-Path $root 'wb2api-console.exe') -config $ConfigPath
    exit $LASTEXITCODE
}

$exe = Join-Path $root 'wb2api.exe'
if (-not (Test-Path -LiteralPath $exe)) { Write-Host "[错误] 缺少 $exe"; exit 1 }
Start-Process -FilePath $exe -ArgumentList @('-config', $ConfigPath) -WorkingDirectory $root -WindowStyle Hidden
Write-Host ''
Write-Host '面板已在后台启动：http://127.0.0.1:7863/panel'
Write-Host '  - 停止：运行 停止面板.bat'
Write-Host '  - 看控制台输出：先 set WB2A_CONSOLE=1 再运行 启动面板.bat'
Start-Sleep -Seconds 2
