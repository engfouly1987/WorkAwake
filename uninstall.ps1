<#
    Removes WorkAwake for the current user.

    Run:  powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
#>
$dest = Join-Path $env:LOCALAPPDATA 'WorkAwake'
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'WorkAwake.lnk'

# Stop it (this also releases the keep-awake request, so normal sleep returns)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object { $_.CommandLine -match 'WorkAwake\.ps1' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 800

if (Test-Path $link) { Remove-Item $link -Force }
if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }

Write-Host 'WorkAwake has been removed. Windows sleep settings are back to normal.' -ForegroundColor Green
