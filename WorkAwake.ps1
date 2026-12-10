<#
    WorkAwake - keeps Windows awake only while your work apps are running.
    https://github.com/engfouly1987/WorkAwake  (MIT License)

    Tray icon next to the clock:
      green  = keeping the PC awake
      amber  = Auto mode, none of your apps is running (normal sleep)
      gray   = Off (normal sleep)
    Right-click the icon for the menu. Double-click it to switch Off <-> the last mode.

    Files next to this script:
      apps.txt       - the programs to watch (one per line), editable from the menu
      state.json     - your last choices (mode, keep screen on)
      WorkAwake.log  - start/stop and errors, for troubleshooting
#>

# ---- Paths & timing --------------------------------------------------------
$AppDir            = $PSScriptRoot
$AppsFile          = Join-Path $AppDir 'apps.txt'
$StateFile         = Join-Path $AppDir 'state.json'
$LogFile           = Join-Path $AppDir 'WorkAwake.log'
$StartupLink       = Join-Path ([Environment]::GetFolderPath('Startup')) 'WorkAwake.lnk'
$CheckEverySeconds = 30

$DefaultApps = @'
# WorkAwake - one program per line (process name, ".exe" is optional).
# The PC stays awake while ANY of these is running (in Auto mode).
# Find a name in Task Manager > Details, or run:  Get-Process | Select-Object Name
# Lines starting with # are ignored. Changes apply within 30 seconds.

# AI apps / agents
claude
ChatGPT
codex
ollama

# Dev tools
Code
Cursor
node
python

# Browsers - remove the # to watch them too
# (not on by default: most people keep a browser open all day)
# chrome
# msedge
# firefox
'@

# ---- Log ---------------------------------------------------------------------
function Write-Log([string]$msg) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Remove-Item $LogFile -Force }
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" | Add-Content -Path $LogFile -Encoding UTF8
    } catch {}
}
trap {
    Write-Log "ERROR line $($_.InvocationInfo.ScriptLineNumber): $_"
    break
}

# The tray icon needs a single-threaded apartment. Relaunch if needed.
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

# Single instance only: if another copy is already running, exit quietly.
$createdNew = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Local\WorkAwake', [ref]$createdNew)
if (-not $createdNew) { Write-Log 'another copy is already running -> exit'; exit }

Write-Log "start pid=$PID ps=$($PSVersionTable.PSVersion)"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class WorkAwakePower {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);
    [DllImport("user32.dll")]
    public static extern bool DestroyIcon(IntPtr hIcon);
}
"@

$ES_CONTINUOUS       = [uint32]2147483648   # 0x80000000
$ES_SYSTEM_REQUIRED  = [uint32]1
$ES_DISPLAY_REQUIRED = [uint32]2

# ---- Text (Arabic if Windows is in Arabic, English otherwise) ----------------
$IsArabic = (Get-UICulture).TwoLetterISOLanguageName -eq 'ar'
if ($IsArabic) {
    $T = @{
        Auto      = 'تلقائي: يبقى الجهاز مستيقظًا أثناء تشغيل برامجي'
        On        = 'مستيقظ دائمًا'
        Off       = 'إيقاف: السكون العادي'
        Screen    = 'إبقاء الشاشة مضاءة (مطلوب في معظم الحواسيب الحديثة)'
        EditApps  = 'تعديل قائمة البرامج...'
        Startup   = 'التشغيل مع ويندوز'
        Exit      = 'خروج'
        StApp     = 'مستيقظ: {0} قيد التشغيل'
        StOn      = 'مستيقظ دائمًا'
        StWait    = 'تلقائي: لا توجد برامج قيد التشغيل'
        StOff     = 'متوقف: السكون العادي'
        ScreenSfx = ' + الشاشة'
    }
} else {
    $T = @{
        Auto      = 'Auto: stay awake while my apps run'
        On        = 'Always stay awake'
        Off       = 'Off: normal sleep'
        Screen    = 'Keep screen on (needed on most modern laptops)'
        EditApps  = 'Edit apps list...'
        Startup   = 'Start with Windows'
        Exit      = 'Exit'
        StApp     = 'Awake: {0} is running'
        StOn      = 'Awake: always'
        StWait    = 'Auto: none of your apps is running'
        StOff     = 'Off: normal sleep'
        ScreenSfx = ' + screen'
    }
}

# ---- Saved state ---------------------------------------------------------------
$State = @{ Mode = 'Auto'; LastOnMode = 'Auto'; ScreenOn = $true }
try {
    if (Test-Path $StateFile) {
        $saved = Get-Content $StateFile -Raw | ConvertFrom-Json
        if ($saved.Mode -in 'Auto', 'On', 'Off') { $State.Mode = $saved.Mode }
        if ($saved.LastOnMode -in 'Auto', 'On')  { $State.LastOnMode = $saved.LastOnMode }
        if ($null -ne $saved.ScreenOn)           { $State.ScreenOn = [bool]$saved.ScreenOn }
    }
} catch { Write-Log "could not read state: $_" }

function Save-State {
    try { $State | ConvertTo-Json | Set-Content -Path $StateFile -Encoding UTF8 } catch { Write-Log "could not save state: $_" }
}

# ---- Apps list -----------------------------------------------------------------
# The parsed list is cached and the file is only re-read when its timestamp changes.
$script:AppsCache = @()
$script:AppsStamp = $null
function Get-AppList {
    $item = Get-Item -LiteralPath $AppsFile -ErrorAction Ignore
    if (-not $item) {
        Set-Content -Path $AppsFile -Value $DefaultApps -Encoding UTF8
        $item = Get-Item -LiteralPath $AppsFile
    }
    if ($item.LastWriteTimeUtc -ne $script:AppsStamp) {
        $script:AppsCache = @(Get-Content -LiteralPath $AppsFile -Encoding UTF8 |
            ForEach-Object { ($_ -replace '#.*$', '').Trim() -replace '\.exe$', '' } |
            Where-Object { $_ })
        $script:AppsStamp = $item.LastWriteTimeUtc
    }
    $script:AppsCache
}

# ---- Start with Windows ----------------------------------------------------------
function Set-Startup([bool]$enable) {
    try {
        if ($enable) {
            $shell = New-Object -ComObject WScript.Shell
            $lnk = $shell.CreateShortcut($StartupLink)
            $lnk.TargetPath       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            $lnk.Arguments        = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
            $lnk.WorkingDirectory = $AppDir
            $lnk.WindowStyle      = 7   # minimized
            $lnk.Description      = 'WorkAwake'
            $lnk.Save()
        } elseif (Test-Path $StartupLink) {
            Remove-Item $StartupLink -Force
        }
    } catch { Write-Log "startup shortcut: $_" }
}

# ---- Icons: green = awake, amber = waiting, gray = off -------------------------------
function New-DotIcon([System.Drawing.Color]$color) {
    $bmp = New-Object System.Drawing.Bitmap 16, 16
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $brush = New-Object System.Drawing.SolidBrush $color
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(170, 0, 0, 0)), 1
    $g.FillEllipse($brush, 1, 1, 13, 13)
    $g.DrawEllipse($pen, 1, 1, 13, 13)
    $g.Dispose(); $brush.Dispose(); $pen.Dispose()
    $h = $bmp.GetHicon()
    $icon = [System.Drawing.Icon]([System.Drawing.Icon]::FromHandle($h).Clone())
    [void][WorkAwakePower]::DestroyIcon($h)
    $bmp.Dispose()
    return $icon
}
$Icons = @{
    Awake = New-DotIcon ([System.Drawing.Color]::FromArgb(46, 204, 113))
    Idle  = New-DotIcon ([System.Drawing.Color]::FromArgb(241, 196, 15))
    Off   = New-DotIcon ([System.Drawing.Color]::FromArgb(150, 150, 150))
}

# ---- Tray menu -----------------------------------------------------------------------
[System.Windows.Forms.Application]::EnableVisualStyles()
$menu = New-Object System.Windows.Forms.ContextMenuStrip
if ($IsArabic) { $menu.RightToLeft = [System.Windows.Forms.RightToLeft]::Yes }

function New-MenuItem([string]$text, [scriptblock]$onClick) {
    $item = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList $text
    if ($onClick) { $item.add_Click($onClick) }
    [void]$menu.Items.Add($item)
    return $item
}
function Add-Separator {
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
}

$miStatus = New-MenuItem 'WorkAwake' $null
$miStatus.Enabled = $false
Add-Separator
$miAuto   = New-MenuItem $T.Auto { Set-Mode 'Auto' }
$miOn     = New-MenuItem $T.On   { Set-Mode 'On' }
$miOff    = New-MenuItem $T.Off  { Set-Mode 'Off' }
Add-Separator
$miScreen = New-MenuItem $T.Screen {
    $State.ScreenOn = -not $State.ScreenOn
    Save-State
    Update-Awake
}
$miApps   = New-MenuItem $T.EditApps {
    [void](Get-AppList)   # creates the file if it is missing
    Start-Process notepad.exe -ArgumentList "`"$AppsFile`""
}
$miStart  = New-MenuItem $T.Startup {
    Set-Startup (-not (Test-Path $StartupLink))
    $miStart.Checked = Test-Path $StartupLink
}
Add-Separator
$miExit   = New-MenuItem $T.Exit { $ctx.ExitThread() }

# The Startup shortcut only matters when the menu is shown, so check it then
# instead of on every timer tick.
$menu.add_Opening({ $miStart.Checked = Test-Path $StartupLink })

$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.ContextMenuStrip = $menu
$tray.add_MouseDoubleClick({
    if ($State.Mode -eq 'Off') { Set-Mode $State.LastOnMode } else { Set-Mode 'Off' }
})

function Set-Mode([string]$mode) {
    $State.Mode = $mode
    if ($mode -ne 'Off') { $State.LastOnMode = $mode }
    Save-State
    Update-Awake
    Update-Timer
}

# Only Auto mode has to poll for apps. On and Off set a continuous execution state
# once (in Update-Awake), which Windows keeps until it is changed, so the timer can stop.
function Update-Timer {
    $timer.Enabled = ($State.Mode -eq 'Auto')
}

# ---- The actual work: ask Windows to stay awake, or let it sleep ----------------------
$script:LastApplied = $null
function Update-Awake {
    try {
        $app = $null
        if ($State.Mode -eq 'Auto') {
            $apps = @(Get-AppList)
            if ($apps.Count -gt 0) {
                # -ErrorAction Ignore: names that are not running produce no ErrorRecords
                $app = Get-Process -Name $apps -ErrorAction Ignore | Select-Object -First 1
            }
        }
        $awake = ($State.Mode -eq 'On') -or ($null -ne $app)

        if ($awake) {
            $flags = $ES_CONTINUOUS -bor $ES_SYSTEM_REQUIRED
            if ($State.ScreenOn) { $flags = $flags -bor $ES_DISPLAY_REQUIRED }
        } else {
            $flags = $ES_CONTINUOUS
        }

        # Nothing changed since the last tick: the execution state (ES_CONTINUOUS)
        # and the tray icon/menu are still correct, so skip the work.
        $appName = if ($app) { $app.ProcessName } else { '' }
        $key = "$($State.Mode)|$($State.ScreenOn)|$flags|$appName"
        if ($key -eq $script:LastApplied) { return }

        [void][WorkAwakePower]::SetThreadExecutionState([uint32]$flags)

        switch ($State.Mode) {
            'On'  { $status = $T.StOn;  $tray.Icon = $Icons.Awake }
            'Off' { $status = $T.StOff; $tray.Icon = $Icons.Off }
            default {
                if ($app) { $status = $T.StApp -f $app.ProcessName; $tray.Icon = $Icons.Awake }
                else      { $status = $T.StWait; $tray.Icon = $Icons.Idle }
            }
        }
        if ($awake -and $State.ScreenOn) { $status += $T.ScreenSfx }

        $miStatus.Text = $status
        $tip = "WorkAwake - $status"
        if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 63) }   # Windows tooltip limit
        $tray.Text = $tip

        $miAuto.Checked   = ($State.Mode -eq 'Auto')
        $miOn.Checked     = ($State.Mode -eq 'On')
        $miOff.Checked    = ($State.Mode -eq 'Off')
        $miScreen.Checked = $State.ScreenOn

        $script:LastApplied = $key
    } catch { Write-Log "Update-Awake error: $_" }
}

# ---- Run -------------------------------------------------------------------------------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $CheckEverySeconds * 1000
$timer.add_Tick({ Update-Awake })

$ctx = New-Object System.Windows.Forms.ApplicationContext
try {
    Update-Awake
    $miStart.Checked = Test-Path $StartupLink
    $tray.Visible = $true
    Update-Timer
    Write-Log "tray icon shown, mode=$($State.Mode) screen=$($State.ScreenOn)"
    [System.Windows.Forms.Application]::Run($ctx)
}
finally {
    # Release the keep-awake request and remove the icon when WorkAwake stops
    Write-Log 'stopped'
    $timer.Stop()
    [void][WorkAwakePower]::SetThreadExecutionState($ES_CONTINUOUS)
    $tray.Visible = $false
    $tray.Dispose()
    try { $script:mutex.ReleaseMutex() } catch {}
}
