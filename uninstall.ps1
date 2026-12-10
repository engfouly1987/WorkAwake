<#
    Removes WorkAwake for the current user.

    Run:  powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
#>
$dest = Join-Path $env:LOCALAPPDATA 'WorkAwake'
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'WorkAwake.lnk'

# Stop it (this also releases the keep-awake request, so normal sleep returns)
$pids = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object { $_.CommandLine -match 'WorkAwake\.ps1' } |
    ForEach-Object { $_.ProcessId })
if ($pids.Count -gt 0) {
    Stop-Process -Id $pids -Force -ErrorAction SilentlyContinue
    # Wait only as long as needed (max 5 s) instead of a fixed pause
    try { Wait-Process -Id $pids -Timeout 5 -ErrorAction Ignore } catch {}
}

if (Test-Path $link) { Remove-Item $link -Force }
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }

Write-Host 'WorkAwake has been removed. Windows sleep settings are back to normal.' -ForegroundColor Green
