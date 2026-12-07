<div align="center">
  <img src="assets/icon.svg" alt="WindowAssist" width="88" height="88" />
  <h1>WindowAssist</h1>
  <p>Per-monitor virtual desktops, a drag-and-drop workspace overview, a floating scratchpad, and AltSnap-style mouse controls for Windows 10 and 11.</p>

  <p>
    <a href="https://github.com/DOBOFood/WindowAssist/releases/latest"><img src="https://img.shields.io/github/v/release/DOBOFood/WindowAssist?include_prereleases&style=flat-square&label=Release&color=0078D7" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/Windows-10%20%7C%2011%20(x64)-0078D7?style=flat-square" alt="Windows 10 | 11 (x64)" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="License" /></a>
  </p>

  <p>
    <a href="https://github.com/DOBOFood/WindowAssist/releases/latest">Download ZIP</a> ·
    <a href="#why-floating-windows">Why floating windows?</a> ·
    <a href="#features">Features</a> ·
    <a href="#shortcuts">Shortcuts</a> ·
    <a href="#install">Install</a>
  </p>
</div>

![Workspace overview and Pocket](.github/media/overview.jpg)

## Why floating windows

Most people assume tiling window managers are the goal for keyboard productivity, until they use one on Windows. Forced grids get in the way of games, dialogs, and small tools, and you end up maintaining window rules just to stop layouts from jumping when a popup opens. Floating windows work better for most daily work: you can keep a browser or editor maximized, tuck a terminal or chat window over a corner, and leave everything else where you put it. Windows falls short on workspace navigation: built-in virtual desktops switch every monitor together with an animation, and tools like AltSnap only drag and resize without managing desktops. WindowAssist keeps normal floating windows and fixes the navigation around them.

| | Windows built-in | Komorebi / GlazeWM | WindowAssist |
| :--- | :--- | :--- | :--- |
| Desktop scope | All monitors together | Per monitor | Per monitor (up to 9) |
| Switching | Animated | Instant | Instant |
| Window layout | Floating | Forced tiling | Floating |
| Move and resize | Title bar and edges | Keyboard and gaps | Drag anywhere + Aero Snap |
| Overview and scratchpad | Win+Tab only | None built in | Drag-and-drop Overview + Pocket |
| Configuration | Windows Settings | YAML files | Settings UI |

## Features

### Per-monitor virtual desktops

Switching to desktop 3 on your main screen leaves your browser or docs untouched on the second monitor, with no transition animation. Hold <kbd>NumLock</kbd> + <kbd>Shift</kbd> while switching to outline the active window and carry it with you. An optional on-screen badge shows the current desktop number, and window coordinates are saved to `state.json` and Win32 properties so windows do not stay off-screen if the app closes unexpectedly.

### Overview canvas and The Pocket

Press <kbd>NumLock</kbd> + <kbd>Tab</kbd> (or <kbd>Space</kbd>) to open a full-screen overview of the workspaces on your active monitor. You can hover cards to peek at windows, <kbd>Ctrl</kbd>-click several windows to drag them together to another desktop, right-click for quick actions (center at 70%, maximize, minimize, close), or middle-click to close apps and remove workspaces. It includes five visual styles: Classic, Frosted Glass, Minimalist, Compact, and High Contrast.

Drag any window into **The Pocket** (or press <kbd>NumLock</kbd> + <kbd>C</kbd>) to detach it from individual desktops. Summon or hide pocketed tools over any workspace with <kbd>NumLock</kbd> + <kbd>MButton</kbd>, or cycle through them with <kbd>NumLock</kbd> + <kbd>F</kbd>. When you click behind a pocketed window, it fades to 50% opacity so you can read or type underneath, then returns to 100% when focused again.

### Mouse dragging, Aero Snap, and window layering

Hold <kbd>NumLock</kbd> anywhere inside a window:

- Drag <kbd>LButton</kbd> to move a window from anywhere inside it, pulling maximized windows under your cursor.
- Drag <kbd>RButton</kbd> for 9-zone resizing from the nearest edge or corner.
- Drag to any screen edge or corner for native Aero Snap previews.
- Click <kbd>LButton</kbd> (Layer Peeker) to bring the window directly under your cursor to the front, or keep clicking in the same spot to cycle through overlapping windows.
- Click <kbd>RButton</kbd> or press <kbd>E</kbd> to pin a floating window above other windows on the active desktop.

### Title bars and cross-desktop Alt+Tab

Win32 windows can auto-hide their title bars to save vertical space and reveal them when you hover the top edge, with dark DWM captions applied where supported (browsers, games, and custom frames are ignored). The built-in <kbd>Alt</kbd> + <kbd>Tab</kbd> switcher lists windows across all desktops with `WS 1`, `WS 2` badges, and jumps straight to that window and desktop when you release <kbd>Alt</kbd> or click a card. An optional setting also hides the taskbar's running task list.

### Settings UI

Press <kbd>NumLock</kbd> + <kbd>I</kbd> to change keybindings, appearance, and profiles in a graphical settings window. If your keyboard has no <kbd>NumLock</kbd>, you can replace the primary modifier across the whole profile with <kbd>CapsLock</kbd>, <kbd>Alt</kbd>, <kbd>Win</kbd>, or another key in one click. Settings also include Task Scheduler autostart (with admin rights and no UAC prompt at login), 12 UI languages, and JSON export/import.

![WindowAssist keybindings settings](.github/media/settings.png)

## Shortcuts

All shortcuts can be rebound in Settings (<kbd>NumLock</kbd> + <kbd>I</kbd>).

| Action | Default shortcut |
| :--- | :--- |
| Workspace overview | <kbd>NumLock</kbd> + <kbd>Tab</kbd> or <kbd>Space</kbd> |
| Switch desktop (1-9) | <kbd>NumLock</kbd> + <kbd>1</kbd>..<kbd>9</kbd> |
| Carry window to desktop (1-9) | <kbd>NumLock</kbd> + <kbd>Shift</kbd> + <kbd>1</kbd>..<kbd>9</kbd> |
| Previous / next desktop | <kbd>NumLock</kbd> + <kbd>Z</kbd> / <kbd>X</kbd> (or <kbd>WheelUp</kbd> / <kbd>WheelDown</kbd>) |
| Move / resize window (mouse) | Hold <kbd>NumLock</kbd> + drag <kbd>LButton</kbd> / <kbd>RButton</kbd> |
| Move / resize window (keyboard) | <kbd>NumLock</kbd> + <kbd>Arrows</kbd> / <kbd>NumLock</kbd> + <kbd>Alt</kbd> + <kbd>Arrows</kbd> |
| Layer Peeker / pin window | Hold <kbd>NumLock</kbd> + click <kbd>LButton</kbd> / <kbd>RButton</kbd> (or <kbd>E</kbd>) |
| Pocket: toggle / cycle / summon | <kbd>NumLock</kbd> + <kbd>C</kbd> / <kbd>F</kbd> / <kbd>MButton</kbd> |
| Cross-desktop switcher | <kbd>Alt</kbd> + <kbd>Tab</kbd> |
| Close / minimize window | <kbd>NumLock</kbd> + <kbd>Q</kbd> / <kbd>A</kbd> |
| Settings / reload / panic recover | <kbd>NumLock</kbd> + <kbd>I</kbd> / <kbd>Ctrl</kbd>+<kbd>R</kbd> / <kbd>Insert</kbd> |

## Install

Download `WindowAssist-vX.Y.Z.zip` from [Releases](https://github.com/DOBOFood/WindowAssist/releases/latest), extract it anywhere, and run `WindowAssist.exe`. Because the binary is unsigned, Windows SmartScreen may ask for confirmation on the first launch (**More info -> Run anyway**).

To run or build from source on Windows 10 (1809+) or 11 (x64) with [AutoHotkey v2.0+](https://www.autohotkey.com/):

```bash
git clone https://github.com/DOBOFood/WindowAssist.git
cd WindowAssist
WindowAssist.ahk   # or run build.bat to compile into dist/
```

WindowAssist requests Administrator privileges on launch so hotkeys and window dragging work over elevated windows (Task Manager, Windows Terminal, IDEs). Any temporary registry tweaks (`ForegroundFlashCount`, `ForegroundLockTimeout`) are backed up to `system-backup.json` and restored when you exit. If anything ever gets stuck, press <kbd>NumLock</kbd> + <kbd>Insert</kbd> (the panic key) to unhook hotkeys and pull every window back to your primary display.

## License

[MIT License](LICENSE)
