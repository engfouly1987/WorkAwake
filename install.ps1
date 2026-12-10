<#
    Installs WorkAwake for the current user. No admin rights needed.

    - copies WorkAwake.ps1 to %LOCALAPPDATA%\WorkAwake
    - adds it to Startup so it runs with Windows
    - starts it now (the icon appears next to the clock)

    Run:  powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
$ErrorActionPreference = 'Stop'

$src  = Join-Path $PSScriptRoot 'WorkAwake.ps1'
$dest = Join-Path $env:LOCALAPPDATA 'WorkAwake'
$script = Join-Path $dest 'WorkAwake.ps1'
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'WorkAwake.lnk'
$ps   = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$args_ = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`""

if (-not (Test-Path $src)) { throw "WorkAwake.ps1 was not found next to install.ps1 ($PSScriptRoot)." }

# Stop a running copy (e.g. when updating)
$pids = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
    Where-Object { $_.CommandLine -match 'WorkAwake\.ps1' } |
    ForEach-Object { $_.ProcessId })
if ($pids.Count -gt 0) {
    Stop-Process -Id $pids -Force -ErrorAction SilentlyContinue
    # Wait only as long as needed (max 5 s) instead of a fixed pause
    try { Wait-Process -Id $pids -Timeout 5 -ErrorAction Ignore } catch {}
}

# Copy (your apps.txt and settings are kept when updating)
New-Item -ItemType Directory -Path $dest -Force | Out-Null
Copy-Item $src $script -Force
Unblock-File $script

# Start with Windows
$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut($link)
$lnk.TargetPath       = $ps
$lnk.Arguments        = $args_
$lnk.WorkingDirectory = $dest
$lnk.WindowStyle      = 7
$lnk.Description      = 'WorkAwake'
$lnk.Save()

# Start now
Start-Process $ps -ArgumentList $args_ -WindowStyle Hidden

Write-Host ''
Write-Host 'WorkAwake is installed and running.' -ForegroundColor Green
Write-Host "  Folder : $dest"
Write-Host '  Look for the round icon next to the clock (it may be under the ^ arrow).'
Write-Host '  Right-click it for the menu. "Edit apps list..." chooses which programs keep the PC awake.'
