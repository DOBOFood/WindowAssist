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
            "fullscreen_next", () => FullscreenSwitcher.Cycle(1),
            "fullscreen_prev", () => FullscreenSwitcher.Cycle(-1),
            "window_close", CloseActiveWindow,
            "window_minimize", MinimizeActiveWindow,
            "window_pin", () => ToggleFloatingWindows(),
            "layer_peeker", () => LayerPeeker.OnClick(),
            "legacy_peeker", () => LayerPeeker.OnClick(),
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
    static currentMouseModifiers := []
    static currentPeekerShortcuts := []
    static isRecording := false
    static lockHeld := Map()
    static lockTapUsed := Map()
    static peekerOnlyLock := Map()
    static altGrDown := false
    static lastLCtrlDownTick := 0

    static _ToBool(val) {
        if (val is String) {
            s := StrLower(Trim(val))
            return (s != "" && s != "0" && s != "false" && s != "no" && s != "off")
        }
        return !!val
    }

    static _MapGetByStr(m, keyStr, defaultVal := 0) {
        if !(m is Map)
            return defaultVal
        ks := String(keyStr)
        if (m.Has(ks))
            return m[ks]
        for k, v in m {
            if (String(k) == ks)
                return v
        }
        return defaultVal
    }

    static _MapHasStr(m, keyStr) {
        if !(m is Map)
            return false
        ks := String(keyStr)
        if (m.Has(ks))
            return true
        for k, _ in m {
            if (String(k) == ks)
                return true
        }
        return false
    }

    static _MapDeleteStr(m, keyStr) {
        if !(m is Map)
            return
        ks := String(keyStr)
        if (m.Has(ks)) {
            m.Delete(ks)
            return
        }
        toDel := []
        for k, _ in m {
            if (String(k) == ks)
                toDel.Push(k)
        }
        for k in toDel
            m.Delete(k)
    }

    static GetActiveProfileName() {
        return String(ConfigManager.Get("hotkeys.activeProfile", "default"))
    }

    static GetPeekerMode() {
        mode := StrLower(Trim(String(ConfigManager.Get("general.peeker.mode", "new"))))
        return (mode == "legacy") ? "legacy" : "new"
    }

    static IsPeekerModifierClickEnabled() {
        return (this.GetPeekerMode() == "new") && this._ToBool(ConfigManager.Get("general.peeker.activateByModifierClick", false))
    }

    static _WrapNotPeekerCond(cond) {
        if (cond == 0)
            return (*) => !LayerPeeker.IsActive()
        return (*) => (!LayerPeeker.IsActive() && cond())
    }

    static IsAltGrActive() {
        return this.altGrDown || (GetKeyState("RAlt", "P") && GetKeyState("LCtrl", "P"))
    }

    static _TrackAltGrDown(side) {
        if (side == "LCtrl") {
            this.lastLCtrlDownTick := A_TickCount
        } else if (side == "RAlt") {
            if (GetKeyState("LCtrl", "P") || (A_TickCount - this.lastLCtrlDownTick) <= 50)
                this.altGrDown := true
        }
    }

    static _TrackAltGrUp(side) {
        if (side == "RAlt" || side == "LCtrl") {
            if (!GetKeyState("RAlt", "P"))
                this.altGrDown := false
        }
    }

    static IsMouseButtonToken(tok) {
        switch StrLower(Trim(String(tok))) {
            case "lbutton", "rbutton", "mbutton", "xbutton1", "xbutton2", "wheelup", "wheeldown", "wheelleft", "wheelright":
                return true
        }
        return false
    }

    static IsModifierToken(tok) {
        switch StrLower(Trim(String(tok))) {
            case "ctrl", "control", "lctrl", "rctrl", "alt", "lalt", "ralt", "shift", "lshift", "rshift", "win", "windows", "lwin", "rwin", "numlock", "capslock", "scrolllock":
                return true
        }
        return false
    }

    static IsLockToken(tok) {
        switch StrLower(Trim(String(tok))) {
            case "numlock", "capslock", "scrolllock":
                return true
        }
        return false
    }

    static NormalizeLockToken(tok) {
        switch StrLower(Trim(String(tok))) {
            case "numlock": return "NumLock"
            case "capslock": return "CapsLock"
            case "scrolllock": return "ScrollLock"
        }
        return ""
    }

    static IsPureModifierShortcut(scStr) {
        parts := StrSplit(Trim(String(scStr)), "+")
        count := 0
        for p in parts {
            t := Trim(p)
            if (t == "")
                continue
            if (!this.IsModifierToken(t))
                return false
            count++
        }
        return (count > 0)
    }

    static _CanonicalModToken(tok) {
        low := StrLower(Trim(String(tok)))
        switch low {
            case "ctrl", "control", "lctrl": return "lctrl"
            case "rctrl": return "rctrl"
            case "alt", "lalt": return "lalt"
            case "ralt": return "ralt"
            case "shift", "lshift": return "lshift"
            case "rshift": return "rshift"
            case "win", "windows", "lwin": return "lwin"
            case "rwin": return "rwin"
        }
        return low
    }

    static _NormalizeModSetKey(modsStr) {
        parts := StrSplit(Trim(String(modsStr)), "+")
        seen := Map()
        tokens := []
        for p in parts {
            t := Trim(p)
            if (t == "")
                continue
            c := this._CanonicalModToken(t)
            if (!seen.Has(c)) {
                seen[c] := true
                tokens.Push(c)
            }
        }
        if (tokens.Length == 0)
            return ""
        i := 2
        while (i <= tokens.Length) {
            cur := tokens[i]
            j := i - 1
            while (j >= 1 && StrCompare(tokens[j], cur, false) > 0) {
                tokens[j + 1] := tokens[j]
                j--
            }
            tokens[j + 1] := cur
            i++
        }
        out := ""
        for idx, t in tokens {
            out .= (idx > 1 ? "+" : "") t
        }
        return out
    }

    static SplitShortcutMouseButton(scStr) {
        parts := StrSplit(Trim(String(scStr)), "+")
        clean := []
        for p in parts {
            t := Trim(p)
            if (t != "")
                clean.Push(t)
        }
        if (clean.Length == 0)
            return 0
        last := clean[clean.Length]
        if (!this.IsMouseButtonToken(last))
            return 0
        mods := ""
        Loop clean.Length - 1 {
            mods .= (A_Index > 1 ? " + " : "") clean[A_Index]
        }
        return Map("mods", mods, "button", last)
    }

    static ShortcutMatchesMouseDragTap(scStr, mouseModStr, btnName := "LButton") {
        split := this.SplitShortcutMouseButton(scStr)
        if !(split is Map)
            return false
        if (StrLower(split["button"]) != StrLower(Trim(String(btnName))))
            return false
        modKey := this._NormalizeModSetKey(mouseModStr)
        if (modKey == "")
            return false
        return (this._NormalizeModSetKey(split["mods"]) == modKey)
    }

    static ShortcutContainsToken(scStr, tok) {
        target := this._CanonicalModToken(tok)
        if (target == "")
            return false
        for p in StrSplit(Trim(String(scStr)), "+") {
            t := Trim(p)
            if (t == "")
                continue
            if (this._CanonicalModToken(t) == target)
                return true
            ; Generic token matches either side
            tLow := StrLower(t)
            tokLow := StrLower(Trim(String(tok)))
            if ((tLow == "alt" && (tokLow == "lalt" || tokLow == "ralt")) || ((tLow == "ctrl" || tLow == "control") && (tokLow == "lctrl" || tokLow == "rctrl")) || (tLow == "shift" && (tokLow == "lshift" || tokLow == "rshift")) || ((tLow == "win" || tLow == "windows") && (tokLow == "lwin" || tokLow == "rwin")))
                return true
        }
        return false
    }

    static _GetProfileBinds(profileName := "") {
        if (profileName == "")
            profileName := this.GetActiveProfileName()
        else
            profileName := String(profileName)
        profiles := ConfigManager.Get("hotkeys.profiles", Map())
        if !(profiles is Map)
            return Map()
        if (this._MapHasStr(profiles, profileName)) {
            b := this._MapGetByStr(profiles, profileName, Map())
            return (b is Map) ? b : Map()
        }
        if (this._MapHasStr(profiles, "default")) {
            b := this._MapGetByStr(profiles, "default", Map())
            return (b is Map) ? b : Map()
        }
        return Map()
    }

    static _GetMouseModifiers(binds := 0, profileName := "") {
        if (profileName == "")
            profileName := this.GetActiveProfileName()
        else
            profileName := String(profileName)
        if !(binds is Map)
            binds := this._GetProfileBinds(profileName)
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
        return mouseMods
    }

    static MatchMouseDragTapAction(mouseModStr := "", btnName := "LButton", stateFn := 0) {
        mode := this.GetPeekerMode()
        profileName := this.GetActiveProfileName()
        binds := this._GetProfileBinds(profileName)
        btnLow := StrLower(Trim(String(btnName)))
        trimmedMod := Trim(String(mouseModStr))

        if (mode == "new") {
            if (this.IsPeekerModifierClickEnabled() && btnLow == "lbutton") {
                candidates := (trimmedMod != "") ? [trimmedMod] : this._GetMouseModifiers(binds, profileName)
                for modStr in candidates {
                    m := Trim(String(modStr))
                    if (m != "" && this.AreShortcutTokensPressed(m, stateFn))
                        return Map("kind", "new_click", "shortcut", m)
                }
            }
            return 0
        }

        legacyList := binds.Has("legacy_peeker") ? this._ToArrayList(binds["legacy_peeker"]) : ["LAlt + LButton"]
        modsToCheck := (trimmedMod != "") ? [trimmedMod] : this._GetMouseModifiers(binds, profileName)
        for scStr in legacyList {
            for mMod in modsToCheck {
                if (this.ShortcutMatchesMouseDragTap(scStr, mMod, btnName))
                    return Map("kind", "legacy", "shortcut", Trim(String(scStr)))
            }
        }
        return 0
    }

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
            if this.AreShortcutTokensPressed(pref)
                return true
        }
        return false
    }

    static _IsTokenPressed(tok, stateFn := 0) {
        k := Trim(String(tok))
        if (k == "")
            return false
        if (stateFn) {
            return !!stateFn(k)
        }
        switch k, false {
            case "Ctrl", "Control":
                return !!GetKeyState("Ctrl", "P")
            case "Alt":
                return !!GetKeyState("Alt", "P")
            case "Shift":
                return !!GetKeyState("Shift", "P")
            case "Win", "Windows":
                return !!(GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
            case "NumLock", "CapsLock", "ScrollLock":
                normLock := this.NormalizeLockToken(k)
                return !!(this.lockHeld.Get(normLock, false) || GetKeyState(normLock, "P"))
            default:
                return !!GetKeyState(k, "P")
        }
    }

    static AreShortcutTokensPressed(scStr, stateFn := 0) {
        parts := StrSplit(Trim(String(scStr)), "+")
        clean := []
        hasExplicitRight := false
        hasGenericCtrlOrAlt := false
        for p in parts {
            k := Trim(p)
            if (k == "")
                continue
            clean.Push(k)
            low := StrLower(k)
            if (low == "ralt" || low == "rctrl")
                hasExplicitRight := true
            else if (low == "alt" || low == "lalt" || low == "ctrl" || low == "control" || low == "lctrl")
                hasGenericCtrlOrAlt := true
        }
        if (clean.Length == 0)
            return false

        if (!stateFn && hasGenericCtrlOrAlt && !hasExplicitRight && this.IsAltGrActive())
            return false

        for k in clean {
            if (!this._IsTokenPressed(k, stateFn))
                return false
        }
        return true
    }

    static CheckShortcutPressed(str) {
        return this.AreShortcutTokensPressed(str)
    }

    static GetPrimaryModifier(profileName := "") {
        profileName := (profileName == "") ? this.GetActiveProfileName() : String(profileName)
        primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
        if (primaryMods is Map && this._MapHasStr(primaryMods, profileName)) {
            primMod := Trim(String(this._MapGetByStr(primaryMods, profileName, "")))
            if (primMod != "")
                return primMod
        }
        return "LAlt"
    }

    static IsPrimaryModifierDown() {
        primMod := this.GetPrimaryModifier()
        return this._IsTokenPressed(primMod)
    }

    static OnPrimaryModifierUp() {
        if (!this.AreMovePrefixKeysPressed())
            EndPendingMove()
        WheelSwitcher.CommitIfPending()
        CrossWorkspaceAltTab.CommitPendingSwitch()
    }

    static _SyncLockHeldStates() {
        for tok in ["NumLock", "CapsLock", "ScrollLock"] {
            if (!GetKeyState(tok, "P")) {
                this.lockHeld[tok] := false
                this.lockTapUsed[tok] := false
            }
        }
    }

    static MarkActiveLocksUsed() {
        for tok in ["NumLock", "CapsLock", "ScrollLock"] {
            if (this.lockHeld.Get(tok, false) || GetKeyState(tok, "P"))
                this.lockTapUsed[tok] := true
        }
    }

    static _ToggleLockState(tok) {
        try {
            isOn := GetKeyState(tok, "T")
            switch tok {
                case "NumLock": SetNumLockState(!isOn)
                case "CapsLock": SetCapsLockState(!isOn)
                case "ScrollLock": SetScrollLockState(!isOn)
            }
        }
    }

    static _OnLockKeyDown(tok, isMove, isPrimary, isPeeker) {
        wasAlreadyHeld := this.lockHeld.Get(tok, false)
        this.lockHeld[tok] := true
        if (!wasAlreadyHeld)
            this.lockTapUsed[tok] := false
        if (isMove && this.AreMovePrefixKeysPressed())
            StartPendingMove()
        if (isPeeker && !this.isRecording && !wasAlreadyHeld)
            this.OnPeekerKeyDown()
    }

    static _OnLockKeyUp(tok, isMove, isPrimary, isPeeker) {
        this.lockHeld[tok] := false
        wasUsed := this.lockTapUsed.Get(tok, false)
        if (LayerPeeker.IsActive())
            wasUsed := true
        if (isPeeker)
            this.OnPeekerKeyUp(tok)
        if (isPrimary)
            this.OnPrimaryModifierUp()
        else if (isMove && !this.AreMovePrefixKeysPressed())
            EndPendingMove()
        this.lockTapUsed[tok] := false
        if (this.peekerOnlyLock.Get(tok, false) && !wasUsed)
            this._ToggleLockState(tok)
    }

    static OnPeekerKeyDown() {
        if (this.isRecording)
            return
        if (this.GetPeekerMode() != "new" || this.IsPeekerModifierClickEnabled())
            return
        if (LayerPeeker.IsActive())
            return
        for scStr in this.currentPeekerShortcuts {
            if (this.IsPureModifierShortcut(scStr) && this.AreShortcutTokensPressed(scStr)) {
                if (LayerPeeker.Start(scStr, 0, false))
                    this.MarkActiveLocksUsed()
                break
            }
        }
    }

    static OnPeekerKeyUp(releasedTok := "") {
        if (LayerPeeker.IsActive())
            LayerPeeker.OnTriggerKeyUp(releasedTok)
        if (LayerPeeker.HasSuppressedShortcut())
            LayerPeeker.CheckSuppressedRelease()
    }

    static _MakeLockDownFn(tok, isMove, isPrimary, isPeeker) {
        return (*) => this._OnLockKeyDown(tok, isMove, isPrimary, isPeeker)
    }

    static _MakeLockUpFn(tok, isMove, isPrimary, isPeeker) {
        return (*) => this._OnLockKeyUp(tok, isMove, isPrimary, isPeeker)
    }

    static _MakeModDownFn(altGrSide, isMove, isPeeker) {
        return (*) => (
            (altGrSide != "" ? this._TrackAltGrDown(altGrSide) : 0),
            (isMove && this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0),
            (isPeeker ? this.OnPeekerKeyDown() : 0)
        )
    }

    static _MakeModUpFn(altGrSide, isMove, isPrimary, isPeeker, releasedTok) {
        return (*) => (
            (altGrSide != "" ? this._TrackAltGrUp(altGrSide) : 0),
            (isPeeker ? this.OnPeekerKeyUp(releasedTok) : 0),
            (isPrimary && !this.IsPrimaryModifierDown() ? this.OnPrimaryModifierUp() : ((isMove && !this.AreMovePrefixKeysPressed()) ? EndPendingMove() : 0))
        )
    }

    static _MakeMouseMoveFn(modStr) {
        return () => MoveWindowWithMouse(modStr)
    }

    static _MakeMouseResizeFn(modStr) {
        return () => ResizeWindowWithMouse(modStr)
    }

    static _MakePeekerStarterFn(scStr) {
        return () => (LayerPeeker.Start(scStr, 0, false) ? HotkeyManager.MarkActiveLocksUsed() : 0)
    }

    static _MakePeekerUpFn(lastTok) {
        return (*) => HotkeyManager.OnPeekerKeyUp(lastTok)
    }

    static _MakeComboMoveDownFn() {
        return (*) => (this.AreMovePrefixKeysPressed() ? StartPendingMove() : 0)
    }

    static _MakeComboMoveUpFn(isLastPrimary) {
        return (*) => (EndPendingMove(), (isLastPrimary && !this.IsPrimaryModifierDown()) ? this.OnPrimaryModifierUp() : 0)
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
        this.peekerOnlyLock := Map()

        primaryMod := this.GetPrimaryModifier()
        primaryLower := StrLower(primaryMod)
        if (primaryLower == "control")
            primaryLower := "ctrl"
        else if (primaryLower == "windows")
            primaryLower := "win"

        tokenFlags := Map()
        addTokenFlag(tok, flagName) {
            t := Trim(String(tok))
            if (t == "")
                return
            pLower := StrLower(t)
            if (pLower == "control")
                pLower := "ctrl"
            else if (pLower == "windows")
                pLower := "win"
            if (!tokenFlags.Has(pLower)) {
                tokenFlags[pLower] := { tok: t, isMove: false, isPrimary: false, isPeeker: false, isMouse: false }
            }
            tokenFlags[pLower].%flagName% := true
        }

        for pref in this.currentModifiers {
            s := Trim(pref)
            if (s == "")
                continue

            parts := StrSplit(s, "+")
            for rawPart in parts
                addTokenFlag(rawPart, "isMove")

            lastPart := Trim(parts[parts.Length])
            mods := ""
            Loop parts.Length - 1 {
                p := Trim(parts[A_Index])
                switch p, false {
                    case "Ctrl", "Control": mods .= "^"
                    case "LCtrl": mods .= "<^"
                    case "RCtrl": mods .= ">^"
                    case "Alt": mods .= "!"
                    case "LAlt": mods .= "<!"
                    case "RAlt": mods .= ">!"
                    case "Shift": mods .= "+"
                    case "LShift": mods .= "<+"
                    case "RShift": mods .= ">+"
                    case "Win", "Windows": mods .= "#"
                    case "LWin": mods .= "<#"
                    case "RWin": mods .= ">#"
                }
            }

            if (mods != "") {
                lastLower := StrLower(lastPart)
                if (lastLower == "control")
                    lastLower := "ctrl"
                else if (lastLower == "windows")
                    lastLower := "win"
                this._AddPrefixHook("~*" mods lastPart, this._MakeComboMoveDownFn())
                this._AddPrefixHook("~*" mods lastPart " Up", this._MakeComboMoveUpFn(lastLower == primaryLower))
            }
        }

        if (primaryMod != "")
            addTokenFlag(primaryMod, "isPrimary")

        for mMod in this.currentMouseModifiers {
            for rawPart in StrSplit(Trim(String(mMod)), "+")
                addTokenFlag(rawPart, "isMouse")
        }

        peekerMode := this.GetPeekerMode()
        modClick := this.IsPeekerModifierClickEnabled()
        if (peekerMode == "new") {
            if (modClick) {
                for mMod in this.currentMouseModifiers {
                    for rawPart in StrSplit(Trim(String(mMod)), "+")
                        addTokenFlag(rawPart, "isPeeker")
                }
            } else {
                for scStr in this.currentPeekerShortcuts {
                    if (this.IsPureModifierShortcut(scStr)) {
                        for rawPart in StrSplit(Trim(String(scStr)), "+")
                            addTokenFlag(rawPart, "isPeeker")
                    }
                }
            }
        }

        sideHooks := Map()
        mergeSideHook(hookKey, altGrSide, isMove, isPrimary, isPeeker, isMouse, isLock := false) {
            if (!sideHooks.Has(hookKey)) {
                sideHooks[hookKey] := {
                    tok: hookKey,
                    altGrSide: altGrSide,
                    isMove: false,
                    isPrimary: false,
                    isPeeker: false,
                    isMouse: false,
                    isLock: isLock
                }
            }
            entry := sideHooks[hookKey]
            if (altGrSide != "")
                entry.altGrSide := altGrSide
            entry.isMove := entry.isMove || isMove
            entry.isPrimary := entry.isPrimary || isPrimary
            entry.isPeeker := entry.isPeeker || isPeeker
            entry.isMouse := entry.isMouse || isMouse
            entry.isLock := entry.isLock || isLock
        }

        for pLower, info in tokenFlags {
            p := info.tok
            isMove := info.isMove
            isPrimary := info.isPrimary
            isPeeker := info.isPeeker
            isMouse := info.isMouse

            if (!isMove && !isPrimary && !isPeeker && !isMouse)
                continue

            if (this.IsLockToken(p)) {
                normLock := this.NormalizeLockToken(p)
                mergeSideHook(normLock, "", isMove, isPrimary, isPeeker, isMouse, true)
                continue
            }

            switch p, false {
                case "Shift":
                    mergeSideHook("LShift", "", isMove, isPrimary, isPeeker, isMouse)
                    mergeSideHook("RShift", "", isMove, isPrimary, isPeeker, isMouse)
                case "LShift":
                    mergeSideHook("LShift", "", isMove, isPrimary, isPeeker, isMouse)
                case "RShift":
                    mergeSideHook("RShift", "", isMove, isPrimary, isPeeker, isMouse)
                case "Ctrl", "Control":
                    mergeSideHook("LCtrl", "LCtrl", isMove, isPrimary, isPeeker, isMouse)
                    mergeSideHook("RCtrl", "", isMove, isPrimary, isPeeker, isMouse)
                case "LCtrl":
                    mergeSideHook("LCtrl", "LCtrl", isMove, isPrimary, isPeeker, isMouse)
                case "RCtrl":
                    mergeSideHook("RCtrl", "", isMove, isPrimary, isPeeker, isMouse)
                case "Alt":
                    mergeSideHook("LAlt", "", isMove, isPrimary, isPeeker, isMouse)
                    mergeSideHook("RAlt", "RAlt", isMove, isPrimary, isPeeker, isMouse)
                case "LAlt":
                    mergeSideHook("LAlt", "", isMove, isPrimary, isPeeker, isMouse)
                case "RAlt":
                    mergeSideHook("RAlt", "RAlt", isMove, isPrimary, isPeeker, isMouse)
                case "Win", "Windows":
                    mergeSideHook("LWin", "", isMove, isPrimary, isPeeker, isMouse)
                    mergeSideHook("RWin", "", isMove, isPrimary, isPeeker, isMouse)
                case "LWin":
                    mergeSideHook("LWin", "", isMove, isPrimary, isPeeker, isMouse)
                case "RWin":
                    mergeSideHook("RWin", "", isMove, isPrimary, isPeeker, isMouse)
                default:
                    mergeSideHook(p, "", isMove, isPrimary, isPeeker, isMouse)
            }
        }

        for hookKey, hInfo in sideHooks {
            if (!hInfo.isMove && !hInfo.isPrimary && !hInfo.isPeeker)
                continue
            if (hInfo.isLock) {
                if (hInfo.isPeeker && !hInfo.isPrimary && !hInfo.isMove && !hInfo.isMouse)
                    this.peekerOnlyLock[hookKey] := true
                this._AddPrefixHook("*" hookKey, this._MakeLockDownFn(hookKey, hInfo.isMove, hInfo.isPrimary, hInfo.isPeeker))
                this._AddPrefixHook("*" hookKey " Up", this._MakeLockUpFn(hookKey, hInfo.isMove, hInfo.isPrimary, hInfo.isPeeker))
            } else {
                this._AddPrefixHook("~*" hookKey, this._MakeModDownFn(hInfo.altGrSide, hInfo.isMove, hInfo.isPeeker))
                this._AddPrefixHook("~*" hookKey " Up", this._MakeModUpFn(hInfo.altGrSide, hInfo.isMove, hInfo.isPrimary, hInfo.isPeeker, hookKey))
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
        this._SyncLockHeldStates()

        if (this.isRecording)
            return

        profileName := (profileName == "") ? this.GetActiveProfileName() : String(profileName)

        profiles := ConfigManager.Get("hotkeys.profiles", Map())
        if !(profiles is Map)
            return
        if (!this._MapHasStr(profiles, profileName))
            profileName := "default"
        if (!this._MapHasStr(profiles, profileName))
            return

        binds := this._MapGetByStr(profiles, profileName, Map())
        if !(binds is Map)
            return

        if (binds.Has("move_window_prefix"))
            this.currentModifiers := this._ToArrayList(binds["move_window_prefix"])
        else
            this.currentModifiers := []

        mouseMods := this._GetMouseModifiers(binds, profileName)
        this.currentMouseModifiers := mouseMods

        peekerMode := this.GetPeekerMode()
        modClick := this.IsPeekerModifierClickEnabled()
        if (peekerMode == "new" && !modClick) {
            this.currentPeekerShortcuts := binds.Has("layer_peeker") ? this._ToArrayList(binds["layer_peeker"]) : ["Alt + Ctrl"]
        } else {
            this.currentPeekerShortcuts := []
        }

        this.RegisterPrefixHooks()

        delayedBinds := []

        for mMod in mouseMods {
            mModTrim := Trim(String(mMod))
            if (mModTrim == "")
                continue
            moveSc := mModTrim " + LButton"
            resizeSc := mModTrim " + RButton"
            moveFn := this._MakeMouseMoveFn(mModTrim)
            resizeFn := this._MakeMouseResizeFn(mModTrim)

            for desc in this.ParseShortcutString(moveSc, false) {
                cond := this._WrapNotPeekerCond(desc["cond"])
                this._RegisterSingle(desc["key"], cond, moveFn, moveSc)
            }
            for desc in this.ParseShortcutString(resizeSc, false) {
                cond := this._WrapNotPeekerCond(desc["cond"])
                this._RegisterSingle(desc["key"], cond, resizeFn, resizeSc)
            }
        }

        ; Peeker mode-specific bindings (mutually exclusive: new vs legacy)
        if (peekerMode == "legacy") {
            legacyList := binds.Has("legacy_peeker") ? this._ToArrayList(binds["legacy_peeker"]) : ["LAlt + LButton"]
            legacyFn := this._WithLogging("legacy_peeker", () => LayerPeeker.OnClick())
            for scStr in legacyList {
                sTrim := Trim(String(scStr))
                if (sTrim == "")
                    continue
                overlapsMouseDrag := false
                for mMod in mouseMods {
                    if (this.ShortcutMatchesMouseDragTap(sTrim, mMod, "LButton") || this.ShortcutMatchesMouseDragTap(sTrim, mMod, "RButton")) {
                        overlapsMouseDrag := true
                        break
                    }
                }
                if (overlapsMouseDrag)
                    continue
                for desc in this.ParseShortcutString(sTrim, false, true) {
                    cond := this._WrapNotPeekerCond(desc["cond"])
                    this._RegisterSingle(desc["key"], cond, legacyFn, sTrim)
                }
            }
        } else if (!modClick) {
            ; New mode with keyboard shortcuts: non-pure-modifier combos use starter hotkey + Up hook
            for scStr in this.currentPeekerShortcuts {
                sTrim := Trim(String(scStr))
                if (sTrim == "" || this.IsPureModifierShortcut(sTrim))
                    continue
                starterFn := this._MakePeekerStarterFn(sTrim)
                for desc in this.ParseShortcutString(sTrim, false, true) {
                    ; Intentionally NOT wrapped with _WrapNotPeekerCond so key auto-repeat never leaks
                    if (desc["cond"] != 0)
                        this._RegisterSingle(desc["key"], desc["cond"], starterFn, sTrim)
                    else
                        delayedBinds.Push({ desc: desc, fn: starterFn, scStr: sTrim })
                }
                parts := StrSplit(sTrim, "+")
                lastTok := Trim(parts[parts.Length])
                if (lastTok != "") {
                    upKey := "~*" ((StrLen(lastTok) == 1) ? StrLower(lastTok) : lastTok) " Up"
                    this._AddPrefixHook(upKey, this._MakePeekerUpFn(lastTok))
                }
            }
        }

        for actionKey, shortcutVal in binds {
            if (actionKey == "move_window_prefix" || actionKey == "window_mouse_modifier" || actionKey == "window_mouse_move" || actionKey == "window_mouse_resize" || actionKey == "layer_peeker" || actionKey == "legacy_peeker")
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
            isPanic := (actionKey == "panic_key")

            for scStr in shortcutList {
                descriptors := this.ParseShortcutString(scStr, allowMovePrefix)
                for desc in descriptors {
                    cond := isPanic ? desc["cond"] : this._WrapNotPeekerCond(desc["cond"])
                    if (cond != 0) {
                        this._RegisterSingle(desc["key"], cond, actionFn, scStr)
                    } else {
                        delayedBinds.Push({ desc: desc, fn: actionFn, scStr: scStr })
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
        if (actionKey == "fullscreen_next" || actionKey == "fullscreen_prev")
            return FullscreenSwitcher.IsEnabled()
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

    static ParseShortcutString(str, allowMovePrefix := false, guardAltGr := true) {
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
        hasLShift := false
        hasRShift := false
        hasCtrl := false
        hasLCtrl := false
        hasRCtrl := false
        hasAlt := false
        hasLAlt := false
        hasRAlt := false
        hasWin := false
        hasLWin := false
        hasRWin := false
        otherPrefix := ""
        key := clean[clean.Length]

        Loop clean.Length - 1 {
            p := clean[A_Index]
            switch p, false {
                case "NumLock": hasNumLock := true
                case "Shift": hasShift := true
                case "LShift": hasLShift := true
                case "RShift": hasRShift := true
                case "Ctrl", "Control": hasCtrl := true
                case "LCtrl": hasLCtrl := true
                case "RCtrl": hasRCtrl := true
                case "Alt": hasAlt := true
                case "LAlt": hasLAlt := true
                case "RAlt": hasRAlt := true
                case "Win", "Windows": hasWin := true
                case "LWin": hasLWin := true
                case "RWin": hasRWin := true
                default: otherPrefix := p
            }
        }

        ; Custom dual-key combos (e.g. "Tab + Win")
        if (otherPrefix != "") {
            cond := this.CreateModifierCondition(hasCtrl || hasLCtrl || hasRCtrl, hasShift || hasLShift || hasRShift, hasAlt || hasLAlt || hasRAlt, hasWin || hasLWin || hasRWin, allowMovePrefix)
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
            cond := this.CreateModifierCondition(hasCtrl || hasLCtrl || hasRCtrl, hasShift || hasLShift || hasRShift, hasAlt || hasLAlt || hasRAlt, hasWin || hasLWin || hasRWin, allowMovePrefix)
            return [Map("key", "NumLock & " ahkKey, "cond", cond)]
        }

        ; Left Alt combinations (keeps Right Alt / AltGr untouched)
        if (hasLAlt && !hasAlt && !hasRAlt) {
            ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
            if (allowMovePrefix && !hasShift && !hasLShift && !hasRShift && !hasCtrl && !hasLCtrl && !hasRCtrl && !hasWin && !hasLWin && !hasRWin) {
                cond := this.CreateModifierCondition(false, false, false, false, true, true)
                return [Map("key", "*<!" ahkKey, "cond", cond)]
            }
            mods := (hasWin ? "#" : "") (hasLWin ? "<#" : "") (hasRWin ? ">#" : "")
                . (hasCtrl ? "^" : "") (hasLCtrl ? "<^" : "") (hasRCtrl ? ">^" : "")
                . "<!"
                . (hasShift ? "+" : "") (hasLShift ? "<+" : "") (hasRShift ? ">+" : "")
            return [Map("key", mods ahkKey, "cond", 0)]
        }

        ; Standard modifier combinations (Win, Ctrl, Alt, Shift, plus side-specific modifiers)
        mods := (hasWin ? "#" : "") (hasLWin ? "<#" : "") (hasRWin ? ">#" : "")
            . (hasCtrl ? "^" : "") (hasLCtrl ? "<^" : "") (hasRCtrl ? ">^" : "")
            . (hasAlt ? "!" : "") (hasLAlt ? "<!" : "") (hasRAlt ? ">!" : "")
            . (hasShift ? "+" : "") (hasLShift ? "<+" : "") (hasRShift ? ">+" : "")
        ahkKey := (StrLen(key) == 1) ? StrLower(key) : key
        cond := (guardAltGr && hasAlt && !hasLAlt && !hasRAlt && !hasRCtrl)
            ? (*) => !HotkeyManager.IsAltGrActive()
            : 0
        return [Map("key", mods ahkKey, "cond", cond)]
    }

    static StartRecording() {
        this.isRecording := true
        this._SyncLockHeldStates()
        Suspend(true)
    }

    static StopRecording() {
        this.isRecording := false
        this._SyncLockHeldStates()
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

OpenOverviewLayoutEditorForMonitor(mon, settingsGui := 0) {
    safeMon := (mon is Number || (mon is String && IsNumber(mon))) ? Integer(mon) : 0
    monCount := MonitorGetCount()
    if (safeMon < 1 || safeMon > monCount) {
        safeMon := 0
        if (settingsGui) {
            try safeMon := GetWindowMonitor(settingsGui.Hwnd)
        }
    }
    if (settingsGui) {
        try settingsGui.Hide()
    }
    opened := OverviewController.OpenLayoutEditor(safeMon)
    if (!opened && settingsGui) {
        try settingsGui.Show()
        try WinActivate("ahk_id " settingsGui.Hwnd)
    }
    return opened
}

OpenSettingsWindow(retryCount := 0) {
    static settingsGui := 0
    static webInst := 0

    if (settingsGui && settingsGui.Hwnd && DllCall("user32\IsWindow", "ptr", settingsGui.Hwnd, "int")) {
        settingsGui.Show()
        ApplySettingsWindowTheme(settingsGui.Hwnd)
        WinActivate("ahk_id " settingsGui.Hwnd)
        if (webInst) {
            WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
            activeMon := 1
            try activeMon := GetWindowMonitor(settingsGui.Hwnd)
            WebViewManager.Send(webInst, Map("action", "MONITORS_INFO", "monitors", OverviewController.GetMonitorsInfo(), "activeMonitor", activeMon))
        }
        return
    }

    if (WebViewManager.IsCreating()) {
        if (retryCount < 25)
            SetTimer(() => OpenSettingsWindow(retryCount + 1), -120)
        return
    }

    settingsGui := Gui("+Resize", "WindowAssist Settings")
    ApplySettingsWindowTheme(settingsGui.Hwnd)
    htmlFile := A_ScriptDir "\web\settings.html"
    
    onMsg := (data) => SettingsIPCHandler(data, webInst, settingsGui)

    webInst := WebViewManager.Create(settingsGui.Hwnd, htmlFile, onMsg, true)
    if (!webInst) {
        settingsGui.Destroy()
        settingsGui := 0
        webInst := 0
        return
    }

    settingsGui.OnEvent("Size", (guiObj, minMax, w, h) => WebViewManager.Resize(webInst, w, h))
    settingsGui.OnEvent("Close", (guiObj) => (
        HotkeyManager.StopRecording(),
        PinnedBorderManager.ClearPreview(),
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
            activeMon := 1
            if (settingsGui) {
                try activeMon := GetWindowMonitor(settingsGui.Hwnd)
            }
            WebViewManager.Send(webInst, Map("action", "LOAD_CONFIG", "config", ConfigManager.configData))
            WebViewManager.Send(webInst, Map("action", "MONITORS_INFO", "monitors", OverviewController.GetMonitorsInfo(), "activeMonitor", activeMon))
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
            if (binds.Has("__PRIMARY_MODIFIER__"))
                binds.Delete("__PRIMARY_MODIFIER__")

            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            if !(profiles is Map)
                profiles := Map()
            profiles[pName] := binds
            ConfigManager.Set("hotkeys.profiles", profiles)

            primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
            if !(primaryMods is Map)
                primaryMods := Map()
            primaryMods[pName] := newMod
            ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)

            HotkeyManager.isRecording := false
            Suspend(false)
            HotkeyManager.ApplyProfile(pName)
        }
    }
    else if (action == "SET_SETTING") {
        if (data.Has("key") && data.Has("value")) {
            keyPath := data["key"]
            val := data["value"]
            if (keyPath == "hotkeys.activeProfile")
                val := String(val)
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

            activeProf := HotkeyManager.GetActiveProfileName()
            if (InStr(keyPath, "hotkeys.profiles." activeProf) || InStr(keyPath, "hotkeys.activeProfile")
                || keyPath == "general.pocket.enabled" || keyPath == "general"
                || keyPath == "general.peeker.mode" || keyPath == "general.peeker.activateByModifierClick"
                || keyPath == "general.peeker"
                || keyPath == "general.fullscreenSwitch.enabled" || keyPath == "general.fullscreenSwitch") {
                HotkeyManager.ApplyProfile(activeProf)
            }
            if ((keyPath == "general.pocket.enabled" || keyPath == "general") && OverviewController.isOpen) {
                OverviewController.PushStateToWeb(OverviewController.currentMon)
            }
        }
    }
    else if (action == "PREVIEW_PINNED_BORDER") {
        enabled := data.Has("enabled") ? !!data["enabled"] : ConfigManager.Get("appearance.pinnedBorder.enabled", true)
        color := data.Has("color") ? String(data["color"]) : ConfigManager.Get("appearance.pinnedBorder.color", "#0078D7")
        width := data.Has("width") ? data["width"] : ConfigManager.Get("appearance.pinnedBorder.width", 2)
        opacity := data.Has("opacity") ? data["opacity"] : ConfigManager.Get("appearance.pinnedBorder.opacity", 90)
        PinnedBorderManager.ApplyPreview(enabled, color, width, opacity)
    }
    else if (action == "CLEAR_PINNED_BORDER_PREVIEW") {
        PinnedBorderManager.ClearPreview()
    }
    else if (action == "OPEN_OVERVIEW_LAYOUT_EDITOR") {
        mon := 0
        if (data.Has("monitor") && IsNumber(data["monitor"])) {
            cand := Integer(data["monitor"])
            if (cand >= 1 && cand <= MonitorGetCount())
                mon := cand
        }
        if (mon < 1 && settingsGui) {
            try mon := GetWindowMonitor(settingsGui.Hwnd)
        }
        SetTimer(() => OpenOverviewLayoutEditorForMonitor(mon, settingsGui), -10)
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
            newProf := String(data["profile"])
            ConfigManager.Set("hotkeys.activeProfile", newProf)
            HotkeyManager.ApplyProfile(newProf)
        }
    }
    else if (action == "SAVE_KEYBIND_PROFILE") {
        if data.Has("profile") {
            pName := String(data["profile"])
            binds := data.Has("binds") && (data["binds"] is Map) ? data["binds"] : Map()
            if (binds.Has("__PRIMARY_MODIFIER__"))
                binds.Delete("__PRIMARY_MODIFIER__")

            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            if !(profiles is Map)
                profiles := Map()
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
            oldName := String(data["oldName"])
            newName := String(data["newName"])
            profiles := ConfigManager.Get("hotkeys.profiles", Map())
            if (profiles is Map && HotkeyManager._MapHasStr(profiles, oldName)) {
                binds := HotkeyManager._MapGetByStr(profiles, oldName, Map())
                HotkeyManager._MapDeleteStr(profiles, oldName)
                profiles[newName] := binds
                ConfigManager.Set("hotkeys.profiles", profiles)

                primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
                if (primaryMods is Map && HotkeyManager._MapHasStr(primaryMods, oldName)) {
                    pm := HotkeyManager._MapGetByStr(primaryMods, oldName, "LAlt")
                    HotkeyManager._MapDeleteStr(primaryMods, oldName)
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
            pName := String(data["profile"])
            if (pName != "default") {
                profiles := ConfigManager.Get("hotkeys.profiles", Map())
                if (profiles is Map && HotkeyManager._MapHasStr(profiles, pName))
                    HotkeyManager._MapDeleteStr(profiles, pName)
                ConfigManager.Set("hotkeys.profiles", profiles)

                primaryMods := ConfigManager.Get("hotkeys.primaryModifiers", Map())
                if (primaryMods is Map && HotkeyManager._MapHasStr(primaryMods, pName))
                    HotkeyManager._MapDeleteStr(primaryMods, pName)
                ConfigManager.Set("hotkeys.primaryModifiers", primaryMods)

                ConfigManager.Set("hotkeys.activeProfile", "default")
                HotkeyManager.ApplyProfile("default")
            }
        }
    }
}
