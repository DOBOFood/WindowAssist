#Requires AutoHotkey v2.0

class ActionCatalog {
    static catalog := Map()

    static Init() {
        this.catalog := Map(
            "move_window_prefix", Map("type", "prefix"),
            "overview_toggle", () => OverviewController.Toggle(),
            "radial_menu", () => RadialMenu.Open(A_ThisHotkey),
            "pocket_toggle_window", () => PocketManager.ToggleCurrentWindow(),
            "pocket_cycle", () => PocketManager.Cycle(),
            "pocket_summon", () => PocketManager.ToggleSummon(),
            "workspace_switch_1", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(1) : SwitchWorkspace(GetCurrentTargetMonitor(), 1)),
            "workspace_switch_2", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(2) : SwitchWorkspace(GetCurrentTargetMonitor(), 2)),
            "workspace_switch_3", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(3) : SwitchWorkspace(GetCurrentTargetMonitor(), 3)),
            "workspace_switch_4", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(4) : SwitchWorkspace(GetCurrentTargetMonitor(), 4)),
            "workspace_switch_5", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(5) : SwitchWorkspace(GetCurrentTargetMonitor(), 5)),
            "workspace_switch_6", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(6) : SwitchWorkspace(GetCurrentTargetMonitor(), 6)),
            "workspace_switch_7", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(7) : SwitchWorkspace(GetCurrentTargetMonitor(), 7)),
            "workspace_switch_8", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(8) : SwitchWorkspace(GetCurrentTargetMonitor(), 8)),
            "workspace_switch_9", () => (HotkeyManager.IsMovePrefixActive() ? MoveActiveWindowAndFollow(9) : SwitchWorkspace(GetCurrentTargetMonitor(), 9)),
            "workspace_move_1", () => MoveActiveWindowAndFollow(1),
            "workspace_move_2", () => MoveActiveWindowAndFollow(2),
            "workspace_move_3", () => MoveActiveWindowAndFollow(3),
            "workspace_move_4", () => MoveActiveWindowAndFollow(4),
            "workspace_move_5", () => MoveActiveWindowAndFollow(5),
            "workspace_move_6", () => MoveActiveWindowAndFollow(6),
            "workspace_move_7", () => MoveActiveWindowAndFollow(7),
            "workspace_move_8", () => MoveActiveWindowAndFollow(8),
            "workspace_move_9", () => MoveActiveWindowAndFollow(9),
            "workspace_prev", () => (HotkeyManager.IsMovePrefixActive() ? (WheelSwitcher.Cancel(), MoveActiveWindowDeltaAndFollow(-1)) : SwitchWorkspaceDelta(-1)),
            "workspace_next", () => (HotkeyManager.IsMovePrefixActive() ? (WheelSwitcher.Cancel(), MoveActiveWindowDeltaAndFollow(1)) : SwitchWorkspaceDelta(1)),
            "window_close", CloseActiveWindow,
            "window_minimize", MinimizeActiveWindow,
            "window_pin", () => ToggleFloatingWindows(),
            "layer_peeker", () => LayerPeeker.OnClick(),
            "window_mouse_modifier", Map("type", "prefix"),
            "window_mouse_move", () => MoveWindowWithMouse(),
            "window_mouse_resize", () => ResizeWindowWithMouse(),
            "window_move_left", () => MoveActiveWindowBy(-WindowMover.KeyboardStepPx(), 0),
            "window_move_right", () => MoveActiveWindowBy(WindowMover.KeyboardStepPx(), 0),
            "window_move_up", () => MoveActiveWindowBy(0, -WindowMover.KeyboardStepPx()),
            "window_move_down", () => MoveActiveWindowBy(0, WindowMover.KeyboardStepPx()),
            "window_resize_wider", () => ResizeActiveWindowBy(WindowMover.KeyboardStepPx(), 0),
            "window_resize_narrower", () => ResizeActiveWindowBy(-WindowMover.KeyboardStepPx(), 0),
            "window_resize_taller", () => ResizeActiveWindowBy(0, WindowMover.KeyboardStepPx()),
            "window_resize_shorter", () => ResizeActiveWindowBy(0, -WindowMover.KeyboardStepPx()),
            "open_settings", () => OpenSettingsWindow(),
            "reload_script", () => Reload(),
            "panic_key", () => HotkeyManager.TriggerPanic(),
            "alt_tab", () => CrossWorkspaceAltTab.Cycle(1)
        )
    }

    static Get(actionKey) {
        if (!this.catalog.Count)
            this.Init()
        return this.catalog.Has(actionKey) ? this.catalog[actionKey] : 0
    }
}

CloseActiveWindow() {
    try WinClose("A")
}

MinimizeActiveWindow() {
    try WinMinimize("A")
}

class HotkeyManager {
    static activeBinds := []
    static activePrefixHooks := []
    static currentModifiers := ["LAlt + Shift"]
    static isRecording := false

    static CreateModifierCondition(hasCtrl, hasShift, hasAlt, hasWin, allowMovePrefix := false, ignoreLAlt := false) {
        return (*) => (
            (hasCtrl ? GetKeyState("Ctrl", "P") : !GetKeyState("Ctrl", "P")) &&
            (hasShift ? GetKeyState("Shift", "P") : (!GetKeyState("Shift", "P") || (allowMovePrefix && HotkeyManager.IsMovePrefixActive()))) &&
            (ignoreLAlt ? !GetKeyState("RAlt", "P") : (hasAlt ? GetKeyState("Alt", "P") : !GetKeyState("Alt", "P"))) &&
            (hasWin ? (GetKeyState("LWin", "P") || GetKeyState("RWin", "P")) : (!GetKeyState("LWin", "P") && !GetKeyState("RWin", "P")))
        )
    }

    static Init() {
        ActionCatalog.Init()
        this.RegisterBaseHooks()
        this.ApplyProfile()
        return true
    }

    static IsMovePrefixActive() {
        global pendingMove
        if (pendingMove.hwnd && WinExist("ahk_id " pendingMove.hwnd))
            return true

        return this.AreMovePrefixKeysPressed()
    }

    static AreMovePrefixKeysPressed() {
        if (this.currentModifiers.Length == 0)
            return false

        for pref in this.currentModifiers {
            if this.CheckShortcutPressed(pref)
                return true
        }
        return false
    }

    static CheckShortcutPressed(str) {
        parts := StrSplit(Trim(str), "+")
        if (parts.Length == 0)
            return false

        for p in parts {
            k := Trim(p)
            if (k == "")
                continue
            switch k, false {
                case "Ctrl", "Control":
                    if (!GetKeyState("Ctrl", "P"))
                        return false
                case "Alt":
                    if (!GetKeyState("Alt", "P"))
                        return false
                case "Shift":
                    if (!GetKeyState("Shift", "P"))
                        return false
                case "Win":
                    if (!GetKeyState("LWin", "P") && !GetKeyState("RWin", "P"))
                        return false
                default:
                    if (!GetKeyState(k, "P"))
                        return false
            }
        }
        return true
    }

    static GetPrimaryModifier(profileName := "") {
        if (profileName == "")
            profileName := ConfigManager.Get("hotkeys.activeProfile", "default")
        primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
        if (primaryMods is Map && primaryMods.Has(profileName)) {
            mod := Trim(String(primaryMods[profileName]))
            if (mod != "")
                return mod
        }
        return "LAlt"
    }

    static IsPrimaryModifierDown() {
        mod := this.GetPrimaryModifier()
        switch mod, false {
            case "Ctrl", "Control":
                return GetKeyState("Ctrl", "P")
            case "Alt":
                return GetKeyState("Alt", "P")
            case "Shift":
                return GetKeyState("Shift", "P")
            case "Win":
                return (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
            default:
                return GetKeyState(mod, "P")
        }
    }

    static OnPrimaryModifierUp() {
        if (!this.AreMovePrefixKeysPressed())
            EndPendingMove()
        WheelSwitcher.CommitIfPending()
        CrossWorkspaceAltTab.CommitPendingSwitch()
    }

    static RegisterBaseHooks() {
        this.RegisterPrefixHooks()
    }

    static _AddPrefixHook(hk, fn) {
        try {
            Hotkey(hk, fn, "On")
            this.activePrefixHooks.Push(hk)
        }
    }

    static RegisterPrefixHooks() {
        for hk in this.activePrefixHooks {
            try Hotkey(hk, "Off")
        }
        this.activePrefixHooks := []

        primaryMod := this.GetPrimaryModifier()
        primaryLower := StrLower(primaryMod)
        if (primaryLower == "control")
            primaryLower := "ctrl"
        else if (primaryLower == "windows")
            primaryLower := "win"

        seenTokens := Map()
        tokensToRegister := []

        for pref in this.currentModifiers {
            s := Trim(pref)
            if (s == "")
                continue

            parts := StrSplit(s, "+")
            for rawPart in parts {
                p := Trim(rawPart)
                if (p == "")
                    continue
                tokensToRegister.Push(p)
            }

            lastPart := Trim(parts[parts.Length])
            mods := ""
            Loop parts.Length - 1 {
                p := Trim(parts[A_Index])
                switch p, false {
                    case "Ctrl", "Control": mods .= "^"
                    case "Alt": mods .= "!"
                    case "LAlt": mods .= "<!"
                    case "Shift": mods .= "+"
                    case "Win": mods .= "#"
                }
            }

            if (mods != "") {
                lastLower := StrLower(lastPart)
                if (lastLower == "control")
                    lastLower := "ctrl"
                else if (lastLower == "windows")
                    lastLower := "win"
                this._AddPrefixHook("~*" mods lastPart, (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                this._AddPrefixHook("~*" mods lastPart " Up", (*) => (EndPendingMove(), (lastLower == primaryLower && !this.IsPrimaryModifierDown()) ? this.OnPrimaryModifierUp() : 0))
            }
        }

        if (primaryMod != "")
            tokensToRegister.Push(primaryMod)

        for p in tokensToRegister {
            pLower := StrLower(p)
            if (pLower == "control")
                pLower := "ctrl"
            else if (pLower == "windows")
                pLower := "win"
            if seenTokens.Has(pLower)
                continue
            seenTokens[pLower] := true

            isPrimary := (pLower == primaryLower)
            switch p, false {
                case "Shift":
                    this._AddPrefixHook("~*LShift", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*LShift Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                    this._AddPrefixHook("~*RShift", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*RShift Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                case "Ctrl", "Control":
                    this._AddPrefixHook("~*LCtrl", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*LCtrl Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                    this._AddPrefixHook("~*RCtrl", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*RCtrl Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                case "Alt":
                    this._AddPrefixHook("~*LAlt", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*LAlt Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                    this._AddPrefixHook("~*RAlt", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*RAlt Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                case "Win":
                    this._AddPrefixHook("~*LWin", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*LWin Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                    this._AddPrefixHook("~*RWin", (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*RWin Up", (*) => (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                case "NumLock", "CapsLock", "ScrollLock":
                    this._AddPrefixHook("*" p, (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("*" p " Up", (*) => (isPrimary ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
                default:
                    this._AddPrefixHook("~*" p, (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0))
                    this._AddPrefixHook("~*" p " Up", (*) => (isPrimary ? this.OnPrimaryModifierUp() : (!this.AreMovePrefixKeysPressed() ? EndPendingMove() : 0)))
            }
        }
    }

    static UnbindAll() {
        for item in this.activeBinds {
            try {
                if (item.condFunc) {
                    HotIf(item.condFunc)
                    Hotkey(item.key, "Off")
                    HotIf()
                } else {
                    Hotkey(item.key, "Off")
                }
            }
        }
        this.activeBinds := []
    }

    static ApplyProfile(profileName := "") {
        this.UnbindAll()

        if (this.isRecording)
            return

        if (profileName == "")
            profileName := ConfigManager.Get("hotkeys.activeProfile", "default")

        profiles := ConfigManager.Get("hotkeys.profiles", Map())
        if (!profiles.Has(profileName))
            profileName := "default"

        if (!profiles.Has(profileName))
            return

        binds := profiles[profileName]
        if !(binds is Map)
            return

        if binds.Has("move_window_prefix")
            this.currentModifiers := this._ToArrayList(binds["move_window_prefix"])
        else
            this.currentModifiers := []
        this.RegisterPrefixHooks()

        delayedBinds := []

        mouseMods := binds.Has("window_mouse_modifier") ? this._ToArrayList(binds["window_mouse_modifier"]) : []
        ; Maintain backward compatibility if profile contains legacy window_mouse_move / resize keys
        if (mouseMods.Length == 0 && binds.Has("window_mouse_move")) {
            for m in this._ToArrayList(binds["window_mouse_move"]) {
                cleaned := RegExReplace(m, "\s*\+\s*LButton.*$", "")
                if (cleaned != "" && cleaned != m)
                    mouseMods.Push(cleaned)
            }
        }
        if (mouseMods.Length == 0)
            mouseMods := [this.GetPrimaryModifier(profileName)]

        for mMod in mouseMods {
            moveSc := Trim(mMod) " + LButton"
            resizeSc := Trim(mMod) " + RButton"
            
            for desc in this.ParseShortcutString(moveSc, false) {
                if (desc["cond"] != 0)
                    this._RegisterSingle(desc["key"], desc["cond"], ActionCatalog.Get("window_mouse_move"), moveSc)
                else
                    delayedBinds.Push({desc: desc, fn: ActionCatalog.Get("window_mouse_move"), scStr: moveSc})
            }
            for desc in this.ParseShortcutString(resizeSc, false) {
                if (desc["cond"] != 0)
                    this._RegisterSingle(desc["key"], desc["cond"], ActionCatalog.Get("window_mouse_resize"), resizeSc)
                else
                    delayedBinds.Push({desc: desc, fn: ActionCatalog.Get("window_mouse_resize"), scStr: resizeSc})
            }
        }

        for actionKey, shortcutVal in binds {
            if (actionKey == "move_window_prefix" || actionKey == "window_mouse_modifier" || actionKey == "window_mouse_move" || actionKey == "window_mouse_resize" || actionKey == "layer_peeker")
                continue
            if (!this.IsActionEnabled(actionKey))
                continue

            shortcutList := this._ToArrayList(shortcutVal)
            if (shortcutList.Length == 0)
                continue

            actionFn := ActionCatalog.Get(actionKey)
            if (!actionFn)
                continue
            actionFn := this._WithLogging(actionKey, actionFn)

            allowMovePrefix := (actionKey = "workspace_prev" || actionKey = "workspace_next" || SubStr(actionKey, 1, 17) = "workspace_switch_")

            for scStr in shortcutList {
                descriptors := this.ParseShortcutString(scStr, allowMovePrefix)
                for desc in descriptors {
                    if (desc["cond"] != 0) {
                        this._RegisterSingle(desc["key"], desc["cond"], actionFn, scStr)
                    } else {
                        delayedBinds.Push({desc: desc, fn: actionFn, scStr: scStr})
                    }
                }
            }
        }

        for item in delayedBinds {
            this._RegisterSingle(item.desc["key"], item.desc["cond"], item.fn, item.scStr)
        }
    }

    static _WithLogging(actionKey, actionFn) {
        return () => (ErrorLogger.Record("hotkey " actionKey), actionFn())
    }

    static IsActionEnabled(actionKey) {
        if (actionKey == "pocket_toggle_window" || actionKey == "pocket_cycle" || actionKey == "pocket_summon")
            return PocketManager.IsEnabled()
        return true
    }

    static _RegisterSingle(key, cond, actionFn, scStr) {
        try {
            if (cond != 0) {
                HotIf(cond)
                Hotkey(key, (*) => (actionFn()), "On")
                HotIf()
            } else {
                Hotkey(key, (*) => (actionFn()), "On")
            }

            this.activeBinds.Push({
                key: key,
                condFunc: cond,
                str: scStr
            })
        }
    }

    static _ToArrayList(val) {
        if (val is Array)
            return val
        arr := []
        if (val is Map) {
            Loop val.Count {
                idxKey := String(A_Index - 1)
                if val.Has(idxKey)
                    arr.Push(val[idxKey])
            }
            if (arr.Length == 0) {
                for k, v in val
                    arr.Push(v)
            }
        } else if (val != "") {
            arr.Push(String(val))
        }
        return arr
    }

    static ParseShortcutString(str, allowMovePrefix := false) {
        s := Trim(String(str))
        if (s == "")
            return []

        parts := StrSplit(s, "+")
        clean := []
        for p in parts {
            t := Trim(p)
            if (t != "")
                clean.Push(t)
        }
        if (clean.Length == 0)
            return []

        if (clean.Length == 1) {
            k := clean[1]
            return [Map("key", k, "cond", 0)]
        }

        hasNumLock := false
        hasShift := false
        hasCtrl := false
        hasAlt := false
        hasLAlt := false
        hasWin := false
        otherPrefix := ""
        key := clean[clean.Length]

        Loop clean.Length - 1 {
            p := clean[A_Index]
            switch p, false {
                case "NumLock": hasNumLock := true
                case "Shift": hasShift := true
                case "Ctrl", "Control": hasCtrl := true
                case "Alt": hasAlt := true
                case "LAlt": hasLAlt := true
                case "Win": hasWin := true
                default: otherPrefix := p
            }
        }

        ; Custom dual-key combos (e.g. "Tab + Win")
        if (otherPrefix != "") {
            cond := this.CreateModifierCondition(hasCtrl, hasShift, hasAlt || hasLAlt, hasWin, allowMovePrefix)
            if (key = "Win")
                return [
                    Map("key", otherPrefix " & LWin", "cond", cond),
                    Map("key", otherPrefix " & RWin", "cond", cond)
                ]
            if (key = "Alt")
                return [
                    Map("key", otherPrefix " & LAlt", "cond", cond),
                    Map("key", otherPrefix " & RAlt", "cond", cond)
                ]
            if (key = "Ctrl" || key = "Control")
                return [
                    Map("key", otherPrefix " & LCtrl", "cond", cond),
                    Map("key", otherPrefix " & RCtrl", "cond", cond)
                ]
            if (key = "Shift")
                return [
                    Map("key", otherPrefix " & LShift", "cond", cond),
                    Map("key", otherPrefix " & RShift", "cond", cond)
                ]
            ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
            return [Map("key", otherPrefix " & " ahkKey, "cond", cond)]
        }

        ; Combinations using NumLock as a custom prefix key
        if (hasNumLock) {
            ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
            cond := this.CreateModifierCondition(hasCtrl, hasShift, hasAlt || hasLAlt, hasWin, allowMovePrefix)
            return [Map("key", "NumLock & " ahkKey, "cond", cond)]
        }

        ; Left Alt combinations (keeps Right Alt / AltGr untouched)
        if (hasLAlt) {
            ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
            if (allowMovePrefix && !hasShift && !hasCtrl && !hasWin && !hasAlt) {
                cond := this.CreateModifierCondition(false, false, false, false, true, true)
                return [Map("key", "*<!" ahkKey, "cond", cond)]
            }
            mods := (hasWin ? "#" : "") (hasCtrl ? "^" : "") "<!" (hasShift ? "+" : "")
            return [Map("key", mods ahkKey, "cond", 0)]
        }

        ; Standard modifier combinations (Win, Ctrl, Alt, Shift)
        mods := (hasWin ? "#" : "") (hasCtrl ? "^" : "") (hasAlt ? "!" : "") (hasShift ? "+" : "")
        ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
        return [Map("key", mods ahkKey, "cond", 0)]
    }

    static StartRecording() {
        this.isRecording := true
        Suspend(true)
    }

    static StopRecording() {
        this.isRecording := false
        Suspend(false)
        this.ApplyProfile()
    }

    static TriggerPanic() {
        ExitApp()
    }
}

ApplySettingsWindowTheme(hwnd) {
    if (!hwnd || !WinExist("ahk_id " hwnd))
        return
    pref := ConfigManager.Get("appearance.settingsTheme", "auto")
    if (pref == "dark")
        isDark := 1
    else if (pref == "light")
        isDark := 0
    else
        isDark := Theme.Read()["dark"] ? 1 : 0
    try SetDwmAttribute(hwnd, 20, isDark)
    try SetDwmAttribute(hwnd, 19, isDark)
}

OpenSettingsWindow() {
    static settingsGui := 0
    static webInst := 0

    if (settingsGui && WinExist("ahk_id " settingsGui.Hwnd)) {
        ApplySettingsWindowTheme(settingsGui.Hwnd)
        WinActivate("ahk_id " settingsGui.Hwnd)
        if (webInst)
            WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
        return
    }

    settingsGui := Gui("+Resize", "WindowAssist Settings")
    ApplySettingsWindowTheme(settingsGui.Hwnd)
    htmlFile := A_ScriptDir "\web\settings.html"
    
    onMsg := (data) => SettingsIPCHandler(data, webInst, settingsGui)

    webInst := WebViewManager.Create(settingsGui.Hwnd, htmlFile, onMsg)
    if (!webInst) {
        settingsGui.Destroy()
        settingsGui := 0
        webInst := 0
        return
    }

    settingsGui.OnEvent("Size", (guiObj, minMax, w, h) => WebViewManager.Resize(webInst, w, h))
    settingsGui.OnEvent("Close", (guiObj) => (
        HotkeyManager.StopRecording(),
        Theme.Detach(),
        WebViewManager.Destroy(guiObj.Hwnd),
        settingsGui := 0,
        webInst := 0
    ))

    settingsGui.Show("w860 h620 Center")
    WebViewManager.Resize(webInst, 860, 620)
    Theme.Attach((payload) => WebViewManager.Send(webInst, payload))

    SetTimer(() => WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData)), -200)
    SetTimer(() => WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData)), -600)
}

SettingsIPCHandler(data, webInst, settingsGui := 0) {
    if !(data is Map) || !data.Has("action")
        return

    action := data["action"]

    if (action == "SETTINGS_READY") {
        if (webInst) {
            WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
            WebViewManager.Send(webInst, Map("action", "APP_INFO", "version", App.Version))
            WebViewManager.Send(webInst, Theme.Payload())
        }
        if (settingsGui)
            ApplySettingsWindowTheme(settingsGui.Hwnd)
    }
    else if (action == "START_KEY_RECORDING") {
        HotkeyManager.StartRecording()
    }
    else if (action == "STOP_KEY_RECORDING") {
        HotkeyManager.StopRecording()
    }
    else if (action == "PREVIEW_OSD") {
        kind := data.Has("kind") ? String(data["kind"]) : "1"
        ShowOSD(kind)
    }
    else if (action == "GET_RUNNING_APPS") {
        seen := Map()
        appsList := []
        for h in WinGetList() {
            if (!IsManagedWindow(h))
                continue
            pName := ""
            title := ""
            try pName := WinGetProcessName("ahk_id " h)
            try title := WinGetTitle("ahk_id " h)
            if (pName == "")
                continue
            pLow := StrLower(pName)
            if (seen.Has(pLow))
                continue
            seen[pLow] := true
            appsList.Push(Map("process", pName, "title", title))
        }
        ; Sort case-insensitively by process name
        i := 2
        while (i <= appsList.Length) {
            cur := appsList[i]
            j := i - 1
            while (j >= 1 && StrCompare(appsList[j]["process"], cur["process"], false) > 0) {
                appsList[j + 1] := appsList[j]
                j--
            }
            appsList[j + 1] := cur
            i++
        }
        if (webInst)
            WebViewManager.Send(webInst, Map("action", "RUNNING_APPS_LIST", "apps", appsList))
    }
    else if (action == "APPLY_PRIMARY_MODIFIER") {
        if (data.Has("profile") && data.Has("primaryModifier") && data.Has("binds")) {
            pName := String(data["profile"])
            newMod := String(data["primaryModifier"])
            binds := (data["binds"] is Map) ? data["binds"] : Map()

            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            profiles[pName] := binds
            ConfigManager.Set("hotkeys.profiles", profiles)

            primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
            if !(primaryMods is Map)
                primaryMods := Map()
            primaryMods[pName] := newMod
            ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)

            HotkeyManager.ApplyProfile(pName)
        }
    }
    else if (action == "SET_SETTING") {
        if (data.Has("key") && data.Has("value")) {
            keyPath := data["key"]
            val := data["value"]
            ConfigManager.Set(keyPath, val)

            if (keyPath == "appearance.settingsTheme" || keyPath == "appearance") {
                if (settingsGui)
                    ApplySettingsWindowTheme(settingsGui.Hwnd)
            }

            if (keyPath == "general.autostart.enabled" && !AutostartManager.Apply(val)) {
                ConfigManager.Set(keyPath, !val)
                if (webInst) {
                    WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
                    WebViewManager.Send(webInst, Map("action", "AUTOSTART_FAILED"))
                }
            }

            activeProf := ConfigManager.Get("hotkeys.activeProfile", "default")
            if InStr(keyPath, "hotkeys.profiles." activeProf) || InStr(keyPath, "hotkeys.activeProfile") || (keyPath == "general.pocket.enabled" || keyPath == "general") {
                HotkeyManager.ApplyProfile(activeProf)
            }
            if ((keyPath == "general.pocket.enabled" || keyPath == "general") && OverviewController.isOpen) {
                OverviewController.PushStateToWeb(OverviewController.currentMon)
            }
        }
    }
    else if (action == "EXPORT_SETTINGS") {
        prompt := data.Has("title") && data["title"] != "" ? data["title"] : "Export WindowAssist settings"
        path := FileSelect("S16", A_ScriptDir "\WindowAssist-settings.json", prompt, "JSON (*.json)")
        if (path != "") {
            SplitPath(path, , , &extension)
            if (extension == "")
                path .= ".json"
            ok := ConfigManager.ExportToFile(path)
            if (webInst)
                WebViewManager.Send(webInst, Map("action", "SETTINGS_EXPORTED", "ok", ok, "path", path))
        }
    }
    else if (action == "IMPORT_SETTINGS") {
        prompt := data.Has("title") && data["title"] != "" ? data["title"] : "Import WindowAssist settings"
        path := FileSelect(3, , prompt, "JSON (*.json)")
        if (path != "") {
            success := false
            try {
                imported := ConfigManager.PrepareImported(JSON.Load(FileRead(path, "UTF-8")))
                success := ConfigManager.Save(imported)
                if success {
                    HotkeyManager.ApplyProfile()
                    AutostartManager.Apply(ConfigManager.Get("general.autostart.enabled", false))
                }
            }
            if (webInst) {
                WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
                WebViewManager.Send(webInst, Map("action", success ? "SETTINGS_IMPORTED" : "SETTINGS_IMPORT_FAILED"))
            }
        }
    }
    else if (action == "SWITCH_KEYBIND_PROFILE") {
        if data.Has("profile") {
            newProf := data["profile"]
            ConfigManager.Set("hotkeys.activeProfile", newProf)
            HotkeyManager.ApplyProfile(newProf)
        }
    }
    else if (action == "SAVE_KEYBIND_PROFILE") {
        if data.Has("profile") {
            pName := data["profile"]
            binds := data.Has("binds") && (data["binds"] is Map) ? data["binds"] : Map()
            
            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            profiles[pName] := binds
            ConfigManager.Set("hotkeys.profiles", profiles)
            if data.Has("primaryModifier") {
                primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
                if !(primaryMods is Map)
                    primaryMods := Map()
                primaryMods[pName] := String(data["primaryModifier"])
                ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)
            }
            ConfigManager.Set("hotkeys.activeProfile", pName)
            HotkeyManager.ApplyProfile(pName)
        }
    }
    else if (action == "RENAME_KEYBIND_PROFILE") {
        if data.Has("oldName") && data.Has("newName") {
            oldName := data["oldName"]
            newName := data["newName"]
            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            if profiles.Has(oldName) {
                binds := profiles[oldName]
                profiles.Delete(oldName)
                profiles[newName] := binds
                ConfigManager.Set("hotkeys.profiles", profiles)

                primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
                if (primaryMods is Map && primaryMods.Has(oldName)) {
                    pm := primaryMods[oldName]
                    primaryMods.Delete(oldName)
                    primaryMods[newName] := pm
                    ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)
                }

                ConfigManager.Set("hotkeys.activeProfile", newName)
                HotkeyManager.ApplyProfile(newName)
            }
        }
    }
    else if (action == "DELETE_KEYBIND_PROFILE") {
        if data.Has("profile") {
            pName := data["profile"]
            if (pName != "default") {
                profiles := ConfigManager.Get("hotkeys.profiles", Map())
                if profiles.Has(pName)
                    profiles.Delete(pName)
                ConfigManager.Set("hotkeys.profiles", profiles)

                primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
                if (primaryMods is Map && primaryMods.Has(pName)) {
                    primaryMods.Delete(pName)
                    ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)
                }

                ConfigManager.Set("hotkeys.activeProfile", "default")
                HotkeyManager.ApplyProfile("default")
            }
        }
    }
}
