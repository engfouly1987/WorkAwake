# WorkAwake

**Keeps Windows awake only while your work apps are running.** A tray icon lets you switch between Auto, Always and Off.

[العربية](README.ar.md)

You start a long job, such as an AI agent, a build, a download or a render, and walk away. Windows goes to sleep and the job stops. Keeping the PC awake all the time works, but it wastes battery and heat when you're not working.

WorkAwake watches a list of programs you choose. While any of them is running, the PC stays awake. When you close them, normal sleep comes back by itself.

## Features

- **Three modes from the tray icon**
  - **Auto:** awake only while one of your apps is running
  - **Always:** awake until you change it
  - **Off:** normal Windows sleep
- **Color shows the state:** 🟢 awake · 🟡 Auto, waiting for your apps · ⚪ Off
- **Double-click** the icon to switch Off ↔ the last mode you used
- **Your own app list** in a plain text file (*Edit apps list...* in the menu). Changes apply within 30 seconds.
- **Works on Modern Standby laptops** (see below)
- **Remembers your choice** after a restart
- **Start with Windows** on/off from the menu
- **Arabic or English** menu, depending on your Windows language
- **Nothing to download or trust:** one readable PowerShell script, using the Windows API that video players and presentation apps use. It doesn't change your power plan or need admin rights.

## Why "Keep screen on" matters (Modern Standby)

Most laptops sold in recent years use **Modern Standby** (`powercfg /a` shows *Standby (S0 Low Power Idle)*). On these machines, when the screen turns off for inactivity, the PC goes into standby **even if a program asked Windows to stay awake**. That's why many keep-awake tools seem to "not work".

WorkAwake keeps the screen on while it keeps the PC awake. This is on by default and can be turned off from the menu. If your PC has classic sleep (S3), you can turn it off and let the screen go dark while the PC keeps working.

## Install

Requirements: Windows 10 or 11. Windows PowerShell 5.1 is built in.

1. Download this repository (**Code ▸ Download ZIP**) and extract it.
2. In the extracted folder, right-click an empty area ▸ **Open in Terminal**, then run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```

This copies WorkAwake to `%LOCALAPPDATA%\WorkAwake`, adds it to Startup and starts it. No admin rights are needed. Run the same command again to update; your app list and settings are kept.

> Windows 11 may hide new tray icons under the **^** arrow. Drag the round icon onto the taskbar to keep it visible.

## Choose your apps

Right-click the icon ▸ **Edit apps list...** opens `apps.txt` in Notepad. Use one program per line, by process name (`.exe` is optional):

```text
codex
python
ollama
# chrome      <- lines starting with # are ignored
```

To find a program's name, open Task Manager ▸ **Details**, or run `Get-Process | Select-Object Name`.

Browsers are listed but commented out, because most people keep one open all day, and that would keep the PC awake all the time.

## Check that it works

```powershell
powercfg /requests
```

While WorkAwake is keeping the PC awake, `powershell.exe` appears under **SYSTEM**, and under **DISPLAY** if *Keep screen on* is enabled.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

## Troubleshooting

| Problem | What to check |
|---|---|
| No icon | Look under the **^** arrow next to the clock. Check `%LOCALAPPDATA%\WorkAwake\WorkAwake.log`. |
| PC still sleeps in Auto | Is your app's name in `apps.txt` exactly as in Task Manager ▸ Details? Is *Keep screen on* enabled (Modern Standby)? |
| PC sleeps when I close the lid | That is the lid setting, not idle sleep. No app can override it. Change it in *Control Panel ▸ Power Options ▸ Choose what closing the lid does*. |
| PC sleeps when the battery is very low | That is intentional in Windows. |

## How it works

Every 30 seconds WorkAwake checks whether one of your apps is running. Then it calls [`SetThreadExecutionState`](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-setthreadexecutionstate) with `ES_SYSTEM_REQUIRED` (and `ES_DISPLAY_REQUIRED` if *Keep screen on* is enabled) to stay awake, or with `ES_CONTINUOUS` alone to allow normal sleep again. Windows clears the request when WorkAwake exits.

## License

[MIT](LICENSE)
