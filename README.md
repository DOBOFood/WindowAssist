<div align="center">
  <img src="assets/icon.svg" alt="WindowAssist" width="88" height="88" />
  <h1>WindowAssist</h1>
  <p><strong>Independent virtual desktops for every monitor on Windows.</strong></p>
  <p>Windows switches every display at once. WindowAssist switches desktops on one monitor and leaves the others exactly where they are.</p>

  <p>
    <a href="https://github.com/DOBOFood/WindowAssist/releases/latest"><img src="https://img.shields.io/github/v/release/DOBOFood/WindowAssist?include_prereleases&style=flat-square&label=Release&color=0078D7" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/Windows-10%20%7C%2011%20(x64)-0078D7?style=flat-square" alt="Windows 10 | 11 (x64)" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="License" /></a>
  </p>

  <p>
    <a href="https://github.com/DOBOFood/WindowAssist/releases/latest">Download ZIP</a> ·
    <a href="#features">Features</a> ·
    <a href="#shortcuts">Shortcuts</a> ·
    <a href="#install">Install</a> ·
    <a href="#under-the-hood">Under the hood</a>
  </p>
</div>

<div align="center">

https://github.com/user-attachments/assets/6731c28a-3509-40db-8235-632e34b09afa

</div>

## What it is

WindowAssist is a window manager for people who don't want tiling. Windows stay floating and stay where you put them: no forced grid, no YAML rules, no layout that jumps when a popup opens.

On top of that, it adds the navigation Windows is missing. Each monitor gets its own desktops with instant switching (a mouse-wheel strip or a radial menu at the cursor), there is a drag-and-drop overview, an optional scratchpad for temporary windows, and AltSnap-style drag and resize.

## Features

- **Per-monitor virtual desktops, up to 9 on each monitor** (8 by default on primary, 4 on secondary — configurable). Switch to desktop 3 on your main screen and the browser on the second monitor stays untouched. Switching has no transition animation, and an optional on-screen badge shows the active desktop number. Hold the modifier and Shift while switching to carry the active window with you. Scrolling with the modifier held shows a compact strip of desktop icons and commits only on release, so you can flick through desktops without flicker. Empty desktops can be skipped.
- **Radial menu.** Hold the modifier and middle-click to open a ring of desktops around the cursor: up to 8 sectors, each with the desktop's main app icon and mini-icons for the rest. Flick toward a sector and release to jump there, or release in the center to cancel.
- **Overview.** A full-screen, Mission Control-style view of the active monitor's desktops. Hover to peek at windows, Ctrl-click to select several and drag them to another desktop, right-click for quick actions, middle-click to close a window. Drag a window to reorder it inside its desktop, and drag one desktop onto another to swap them. Each monitor gets its own Overview instance, so different resolutions and DPI don't make the window jump when you switch screens.
- **The Pocket.** A scratchpad that isn't tied to any single desktop. Drag a terminal or chat window into it and summon it over whatever desktop you're on. When you click behind a pocketed window, it dims to 50% opacity so you can work underneath it. If you don't need it, turn Pocket off in Settings: its sidebar disappears from the Overview and its hotkeys are freed for other actions.
- **Drag and resize from anywhere.** Hold the modifier and drag any window by its middle, or resize it from the nearest edge or corner. Windows snap to screen edges with native Aero Snap previews. Click to bring the window under the cursor to the front (Layer Peeker), keep clicking to cycle through stacked windows, and pin a window above the others.
- **Title bars, taskbar, and Alt+Tab.** Title bars can auto-hide and reappear when you hover the top edge, and you can optionally hide the Windows taskbar button list. The Alt+Tab switcher lists windows from all desktops, with the workspace number on each card. Switching desktops with the modifier updates the Alt+Tab history on release, so jumping back to the previous desktop works without a mouse click.
- **Automatic app placement.** Assign an app to a monitor and desktop in Settings, or in `config.json`, picking from your running apps. It opens in that place on every launch, and coordinates are remapped between monitors with different resolutions. Windows you move by hand stay where you put them.
- **Settings UI.** Graphical settings for keybindings, appearance (5 Overview styles and OSD styling), profiles, and autostart. The primary modifier can be switched from Left Alt to CapsLock, NumLock, Win, and others in one click. The interface is available in 12 languages, and settings can be exported and imported as JSON.

## How it compares

| | Windows built-in | Actual Virtual Desktops | PowerToys | WindowAssist |
| :--- | :--- | :--- | :--- | :--- |
| Desktops per monitor | No, all together | Yes, Independent mode | No, all together | Yes (up to 9) |
| Switching | Animated | Instant | Animated | Instant |
| Layout | Floating | Floating | Floating (+ FancyZones) | Floating, no tiling |
| Drag/resize from anywhere in a window | No | No | Yes (Grab And Move) | Yes + Aero Snap |
| Overview + scratchpad | Win+Tab only | Switcher panel | No | Drag-and-drop Overview + optional Pocket |
| Price / config | Included / Settings | Paid (trial) | Free / Settings | Free (MIT) / Settings UI |

## Shortcuts

All shortcuts can be rebound in Settings (<kbd>LAlt</kbd> + <kbd>I</kbd>). `LAlt` is the left Alt key only, so Right Alt / AltGr still works for typing special characters.

If you use <kbd>Alt</kbd> + <kbd>Shift</kbd> to switch keyboard layouts in Windows, it will clash with the default move prefix. Change the primary modifier (for example, to <kbd>NumLock</kbd> or <kbd>CapsLock</kbd>) or rebind the move prefix in Settings.

| Action | Default shortcut |
| :--- | :--- |
| Workspace overview | <kbd>LAlt</kbd> + <kbd>Space</kbd> |
| Switch desktop (1-9) | <kbd>LAlt</kbd> + <kbd>1</kbd>..<kbd>9</kbd> |
| Carry window to desktop (1-9) | <kbd>LAlt</kbd> + <kbd>Shift</kbd> + <kbd>1</kbd>..<kbd>9</kbd> |
| Previous / next desktop | <kbd>LAlt</kbd> + <kbd>Z</kbd> / <kbd>X</kbd>, or hold <kbd>LAlt</kbd> and scroll the wheel (icon strip, switches on release) |
| Next / previous fullscreen window | <kbd>LAlt</kbd> + <kbd>G</kbd> / <kbd>B</kbd> |
| Radial desktop menu | Hold <kbd>LAlt</kbd> + <kbd>MButton</kbd>, flick to a sector, release |
| Move window (mouse) | Hold <kbd>LAlt</kbd> + drag <kbd>LButton</kbd> |
| Resize window (mouse) | Hold <kbd>LAlt</kbd> + drag <kbd>RButton</kbd> |
| Move window (keyboard) | <kbd>LAlt</kbd> + <kbd>Arrows</kbd> |
| Resize window (keyboard) | <kbd>LAlt</kbd> + <kbd>Ctrl</kbd> + <kbd>Arrows</kbd> |
| Layer Peeker | Hold <kbd>LAlt</kbd> + quick-click <kbd>LButton</kbd> (drag moves) |
| Pin window above others | Hold <kbd>LAlt</kbd> + quick-click <kbd>RButton</kbd> (drag resizes), or <kbd>LAlt</kbd> + <kbd>E</kbd> |
| Pocket: toggle / cycle / summon | <kbd>LAlt</kbd> + <kbd>C</kbd> / <kbd>F</kbd> / <kbd>V</kbd> |
| Cross-desktop Alt+Tab | <kbd>Alt</kbd> + <kbd>Tab</kbd> |
| Close / minimize window | <kbd>LAlt</kbd> + <kbd>Q</kbd> / <kbd>A</kbd> |
| Settings / reload / panic key | <kbd>LAlt</kbd> + <kbd>I</kbd> / <kbd>LAlt</kbd> + <kbd>Ctrl</kbd> + <kbd>R</kbd> / <kbd>LAlt</kbd> + <kbd>Insert</kbd> |

## Install

Download `WindowAssist-vX.Y.Z.zip` from [Releases](https://github.com/DOBOFood/WindowAssist/releases/latest), extract it anywhere, and run `WindowAssist.exe`. There is no installer and no account.

The binary is unsigned, so SmartScreen may warn on the first launch. Click **More info → Run anyway**.

WindowAssist asks for Administrator rights on launch so that its hotkeys and window dragging also work over elevated windows (Task Manager, Windows Terminal, IDEs). Everything it does is in the source in this repository, so you can check it first. While it runs, it temporarily changes two registry values (`ForegroundFlashCount` and `ForegroundLockTimeout`). The originals are saved to `system-backup.json` and restored on exit.

To run or build from source, you need Windows 10 (1809 or later) or 11 (x64) and [AutoHotkey v2.0+](https://www.autohotkey.com/):

```powershell
git clone https://github.com/DOBOFood/WindowAssist.git
cd WindowAssist
.\WindowAssist.ahk   # run from source
.\build.bat          # or compile into dist\
```

`build.bat` downloads the Ahk2Exe compiler and the AutoHotkey runtime if they aren't installed.

### Uninstall

Turn off autostart in Settings, exit the app, and delete the folder. Registry values are restored on a normal exit.

If something gets stuck while WindowAssist is running, press <kbd>LAlt</kbd> + <kbd>Insert</kbd> (the panic key). It closes the app, unhooks all hotkeys, and moves windows that inactive desktops had parked off-screen back onto the primary display.

## Under the hood

- **Core:** AutoHotkey v2 with low-level mouse hooks for responsive dragging, Win32/DWM window tracking, and per-monitor desktop state saved to `state.json`, so windows are recovered after a crash.
- **UI:** WebView2 (HTML/CSS/JS) for the Overview and Settings, talking to the AHK core over IPC. Frontend defaults are generated from the AHK settings source (`tools/gen_defaults.ahk`).
- **Config:** a versioned schema with migrations for older configs, atomic saves for config and state, and registry backup and restore.
- **Delivery:** `build.bat` (Ahk2Exe) builds a portable ZIP of about 0.9 MB. A GitHub Action prepares WinGet manifest pull requests for each release, and tests and validation run on a Windows CI runner.
- **i18n:** 12 UI languages, checked for completeness by `tools/check_i18n.js`.

## Contributing

Bug reports, ideas, and pull requests are welcome in [Issues](https://github.com/DOBOFood/WindowAssist/issues) and [Pull Requests](https://github.com/DOBOFood/WindowAssist/pulls).

If you change AHK code or settings, run `tests/run.ahk` and keep generated defaults and translations in sync (`tools/gen_defaults.ahk` and `node tools/check_i18n.js`).

## License

[MIT License](LICENSE)
