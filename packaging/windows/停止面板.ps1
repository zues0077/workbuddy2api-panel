# 停止本目录启动的 wb2api 面板进程（按可执行文件路径匹配，不误杀其它实例）。
param(
    [switch]$Quiet
)

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$mine = @(
    (Join-Path $root 'wb2api.exe'),
    (Join-Path $root 'wb2api-console.exe')
)
$hits = Get-CimInstance Win32_Process -Filter "Name='wb2api.exe' OR Name='wb2api-console.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.ExecutablePath -and ($mine -contains $_.ExecutablePath) }
if (-not $hits) {
    if (-not $Quiet) { Write-Host '本目录没有正在运行的 wb2api 进程。' }
    exit 0
}
foreach ($p in $hits) {
    if (-not $Quiet) { Write-Host ("停止 PID {0} {1}" -f $p.ProcessId, $p.ExecutablePath) }
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 1
exit 0
