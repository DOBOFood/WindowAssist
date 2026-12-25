#Requires AutoHotkey v2.0

/**
 * Click-through, non-activating border overlay manager for pinned Always-on-Top
 * floating windows. Renders sharp 4-strip frames via SetWindowRgn + WS_EX_LAYERED
 * alpha so color, thickness, and opacity update cheaply without full-window bitmaps.
 */
class PinnedBorderManager {
    static DefaultEnabled := true
    static DefaultColor := "#0078D7"
    static DefaultWidth := 2
    static DefaultOpacity := 90
    static MinWidth := 1
    static MaxWidth := 15
    static MinOpacity := 0
    static MaxOpacity := 100
    static WatchdogIntervalMs := 250

    ; hwnd -> { gui, hwnd, rect, bw, dpi, colorHex, alpha }
    static borders := Map()
    static borderHwndToTarget := Map()
    static _previewStyle := 0
    static _watchdogTimer := 0
    static _winEventCallback := 0
    static _winEventHooks := []
    static _updating := false

    static ResolveStyle(configMap := "") {
        if (IsObject(this._previewStyle))
            return this._previewStyle

        if (configMap is Map) {
            enabled := this.DefaultEnabled
            rawColor := this.DefaultColor
            rawWidth := this.DefaultWidth
            rawOpacity := this.DefaultOpacity
            if (configMap.Has("appearance") && (configMap["appearance"] is Map)) {
                appCfg := configMap["appearance"]
                if (appCfg.Has("pinnedBorder") && (appCfg["pinnedBorder"] is Map)) {
                    pb := appCfg["pinnedBorder"]
                    if pb.Has("enabled")
                        enabled := !!pb["enabled"]
                    if pb.Has("color")
                        rawColor := pb["color"]
                    if pb.Has("width")
                        rawWidth := pb["width"]
                    if pb.Has("opacity")
                        rawOpacity := pb["opacity"]
                }
            }
        } else {
            enabled := !!ConfigManager.Get("appearance.pinnedBorder.enabled", this.DefaultEnabled)
            rawColor := ConfigManager.Get("appearance.pinnedBorder.color", this.DefaultColor)
            rawWidth := ConfigManager.Get("appearance.pinnedBorder.width", this.DefaultWidth)
            rawOpacity := ConfigManager.Get("appearance.pinnedBorder.opacity", this.DefaultOpacity)
        }

        color := OsdRenderer.NormalizeHex(rawColor, this.DefaultColor)
        width := OsdRenderer.ClampInt(rawWidth, this.MinWidth, this.MaxWidth, this.DefaultWidth)
        opacity := OsdRenderer.ClampInt(rawOpacity, this.MinOpacity, this.MaxOpacity, this.DefaultOpacity)

        return {
            enabled: enabled,
            color: color,
            colorHex: SubStr(color, 2),
            width: width,
            opacity: opacity,
            alpha: Round(opacity * 2.55)
        }
    }

    static ComputeScaledWidth(baseWidth, dpi) {
        safeBase := OsdRenderer.ClampInt(baseWidth, this.MinWidth, this.MaxWidth, this.DefaultWidth)
        safeDpi := (IsNumber(dpi) && dpi > 0) ? dpi : 96
        return Max(1, Round(safeBase * (safeDpi / 96.0)))
    }

    static ComputeEffectiveWidth(baseWidth, dpi, rectW, rectH) {
        if (rectW <= 0 || rectH <= 0)
            return 0
        scaled := this.ComputeScaledWidth(baseWidth, dpi)
        maxFit := Max(1, Floor(Min(rectW, rectH) / 2))
        return Min(scaled, maxFit)
    }

    static ShouldShowBorderForState(style, isOverviewOpen, isTracked, isOffscreen, isDesktopPinned, isOnActiveWs, isEligible, isTopMost, isMinimized, isCloaked, isVisible) {
        if (!IsObject(style) || !style.enabled || style.alpha <= 0)
            return false
        if (isOverviewOpen || !isTracked || isOffscreen || !isDesktopPinned || !isOnActiveWs)
            return false
        if (!isEligible || !isTopMost || isMinimized || isCloaked || !isVisible)
            return false
        return true
    }

    static ComputeSetWindowPosFlags(posChanged, sizeChanged, zChanged, needsShow) {
        flags := 0x0010 ; SWP_NOACTIVATE
        if (!posChanged && !sizeChanged)
            flags |= 0x0003 ; SWP_NOMOVE | SWP_NOSIZE
        else if (!sizeChanged)
            flags |= 0x0001 ; SWP_NOSIZE
        else if (!posChanged)
            flags |= 0x0002 ; SWP_NOMOVE
        if (!zChanged)
            flags |= 0x0004 ; SWP_NOZORDER
        if (needsShow)
            flags |= 0x0040 ; SWP_SHOWWINDOW
        return flags
    }

    static IsBorderHwnd(hwnd) {
        return !!(hwnd && this.borderHwndToTarget.Has(hwnd))
    }

    static GetTargetFromBorder(hwnd) {
        return (hwnd && this.borderHwndToTarget.Has(hwnd)) ? this.borderHwndToTarget[hwnd] : 0
    }

    static ApplyConfig(changedKey := "") {
        if (changedKey == "" || changedKey == "appearance" || changedKey == "appearance.pinnedBorder"
            || InStr(changedKey, "appearance.pinnedBorder.") == 1) {
            this._previewStyle := 0
        }
        this.SyncAll()
    }

    static ApplyPreview(enabled, color, width, opacity) {
        normColor := OsdRenderer.NormalizeHex(color, this.DefaultColor)
        clampedWidth := OsdRenderer.ClampInt(width, this.MinWidth, this.MaxWidth, this.DefaultWidth)
        clampedOpacity := OsdRenderer.ClampInt(opacity, this.MinOpacity, this.MaxOpacity, this.DefaultOpacity)
        this._previewStyle := {
            enabled: !!enabled,
            color: normColor,
            colorHex: SubStr(normColor, 2),
            width: clampedWidth,
            opacity: clampedOpacity,
            alpha: Round(clampedOpacity * 2.55)
        }
        this.SyncAll()
    }

    static ClearPreview() {
        if (IsObject(this._previewStyle)) {
            this._previewStyle := 0
            this.SyncAll()
        }
    }

    static OnOverviewChanged(isOpen) {
        if (isOpen) {
            this.HideAll()
            this._StopWatchdog()
            return
        }
        this.SyncAll()
    }

    static HideAll() {
        for _, entry in this.borders {
            if (entry && entry.gui) {
                try entry.gui.Hide()
            }
        }
    }

    static RemoveAll() {
        targets := []
        for hwnd in this.borders
            targets.Push(hwnd)
        for hwnd in targets
            this.RemoveBorder(hwnd)
        this.borderHwndToTarget := Map()
    }

    static RemoveBorder(hwnd) {
        if (!hwnd || !this.borders.Has(hwnd))
            return
        entry := this.borders[hwnd]
        this.borders.Delete(hwnd)
        if (entry && entry.hwnd && this.borderHwndToTarget.Has(entry.hwnd))
            this.borderHwndToTarget.Delete(entry.hwnd)
        if (entry && entry.gui) {
            try entry.gui.Destroy()
        }
        if (this.borders.Count == 0)
            this._StopWatchdog()
    }

    static Shutdown() {
        this._previewStyle := 0
        this._StopWatchdog()
        this._DisableHooks()
        this.RemoveAll()
    }

    static _HasAnyPinnedActiveDesktop() {
        global desktopStates, currentWorkspaces
        for monIdx, curWs in currentWorkspaces {
            stateKey := monIdx "_" curWs
            if (desktopStates.Has(stateKey) && desktopStates[stateKey])
                return true
        }
        return false
    }

    static _GetExStyle(hwnd) {
        if (!hwnd || !DllCall("user32\IsWindow", "ptr", hwnd, "int"))
            return 0
        return DllCall((A_PtrSize == 8 ? "user32\GetWindowLongPtr" : "user32\GetWindowLong"), "ptr", hwnd, "int", -20, "ptr")
    }

    static _ShouldTrackWindow(hwnd, style) {
        global wsWindows, desktopStates, currentWorkspaces
        if (!hwnd || this.IsBorderHwnd(hwnd))
            return false
        if (!IsObject(style) || !style.enabled || style.alpha <= 0)
            return false
        if (OverviewController.isOpen)
            return false
        if (!wsWindows.Has(hwnd))
            return false
        info := wsWindows[hwnd]
        if (info.ws <= 0 || info.isOffscreen)
            return false

        stateKey := info.mon "_" info.ws
        if (!desktopStates.Has(stateKey) || !desktopStates[stateKey])
            return false
        if (!currentWorkspaces.Has(info.mon) || currentWorkspaces[info.mon] != info.ws)
            return false

        isVisible := false
        isTopMost := false
        isMinimized := false
        isCloaked := false
        try {
            if (!WinExist("ahk_id " hwnd))
                return false
            isVisible := !!DllCall("user32\IsWindowVisible", "ptr", hwnd, "int")
            if (!isVisible)
                return false
            isTopMost := !!(this._GetExStyle(hwnd) & 0x8)
            if (!isTopMost)
                return false
            isMinimized := !!(WinGetStyle("ahk_id " hwnd) & 0x20000000)
            if (isMinimized)
                return false
            isCloaked := IsWindowCloaked(hwnd)
            if (isCloaked)
                return false
        } catch {
            return false
        }

        isEligible := IsEligibleFloatingWindow(hwnd)
        return this.ShouldShowBorderForState(
            style,
            OverviewController.isOpen,
            true,
            !!info.isOffscreen,
            true,
            true,
            isEligible,
            isTopMost,
            isMinimized,
            isCloaked,
            isVisible
        )
    }

    static GetWindowBounds(hwnd) {
        if (!hwnd)
            return 0
        try {
            rectBuf := Buffer(16, 0)
            ; DWMWA_EXTENDED_FRAME_BOUNDS = 9
            if (DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", rectBuf, "uint", 16) == 0) {
                rx := NumGet(rectBuf, 0, "int")
                ry := NumGet(rectBuf, 4, "int")
                rw := NumGet(rectBuf, 8, "int") - rx
                rh := NumGet(rectBuf, 12, "int") - ry
                if (rw > 0 && rh > 0)
                    return { x: rx, y: ry, w: rw, h: rh }
            }
            if (DllCall("user32\GetWindowRect", "ptr", hwnd, "ptr", rectBuf, "int")) {
                rx := NumGet(rectBuf, 0, "int")
                ry := NumGet(rectBuf, 4, "int")
                rw := NumGet(rectBuf, 8, "int") - rx
                rh := NumGet(rectBuf, 12, "int") - ry
                if (rw > 0 && rh > 0)
                    return { x: rx, y: ry, w: rw, h: rh }
            }
            wx := 0, wy := 0, ww := 0, wh := 0
            WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
            if (ww > 0 && wh > 0)
                return { x: wx, y: wy, w: ww, h: wh }
        } catch {
            return 0
        }
        return 0
    }

    static _ApplyRegion(bHwnd, w, h, bw) {
        if (w <= 0 || h <= 0)
            return false
        if (bw <= 0 || w <= bw * 2 || h <= bw * 2) {
            hRgnFull := DllCall("gdi32\CreateRectRgn", "int", 0, "int", 0, "int", w, "int", h, "ptr")
            if (!hRgnFull)
                return false
            if (!DllCall("user32\SetWindowRgn", "ptr", bHwnd, "ptr", hRgnFull, "int", 1)) {
                DllCall("gdi32\DeleteObject", "ptr", hRgnFull)
                return false
            }
            return true
        }

        hRgnOuter := DllCall("gdi32\CreateRectRgn", "int", 0, "int", 0, "int", w, "int", h, "ptr")
        hRgnInner := DllCall("gdi32\CreateRectRgn", "int", bw, "int", bw, "int", w - bw, "int", h - bw, "ptr")
        hRgnDiff := DllCall("gdi32\CreateRectRgn", "int", 0, "int", 0, "int", 0, "int", 0, "ptr")
        if (!hRgnOuter || !hRgnInner || !hRgnDiff) {
            if (hRgnOuter)
                DllCall("gdi32\DeleteObject", "ptr", hRgnOuter)
            if (hRgnInner)
                DllCall("gdi32\DeleteObject", "ptr", hRgnInner)
            if (hRgnDiff)
                DllCall("gdi32\DeleteObject", "ptr", hRgnDiff)
            return false
        }

        DllCall("gdi32\CombineRgn", "ptr", hRgnDiff, "ptr", hRgnOuter, "ptr", hRgnInner, "int", 4) ; RGN_DIFF
        ok := !!DllCall("user32\SetWindowRgn", "ptr", bHwnd, "ptr", hRgnDiff, "int", 1)
        if (!ok)
            DllCall("gdi32\DeleteObject", "ptr", hRgnDiff)
        DllCall("gdi32\DeleteObject", "ptr", hRgnOuter)
        DllCall("gdi32\DeleteObject", "ptr", hRgnInner)
        return ok
    }

    static _CreateBorderEntry(targetHwnd, style) {
        ; Click-through, layered, non-activating tool window excluded from taskbar/Alt+Tab
        g := Gui("-Caption -Border +AlwaysOnTop +ToolWindow -DPIScale +E0x80000 +E0x20 +E0x08000000")
        g.BackColor := style.colorHex
        g.Show("Hide")
        bHwnd := g.Hwnd
        DllCall("user32\SetLayeredWindowAttributes", "ptr", bHwnd, "uint", 0, "uchar", style.alpha, "uint", 2) ; LWA_ALPHA

        entry := {
            gui: g,
            hwnd: bHwnd,
            rect: { x: 0, y: 0, w: 0, h: 0 },
            bw: 0,
            dpi: 0,
            colorHex: style.colorHex,
            alpha: style.alpha
        }
        this.borders[targetHwnd] := entry
        this.borderHwndToTarget[bHwnd] := targetHwnd
        return entry
    }

    static _ResolveZOrderTarget(targetHwnd, borderHwnd) {
        if (!targetHwnd || !DllCall("user32\IsWindow", "ptr", targetHwnd, "int"))
            return { needsChange: false, insertAfter: 0 }

        prev := DllCall("user32\GetWindow", "ptr", targetHwnd, "uint", 3, "ptr") ; GW_HWNDPREV
        if (prev == borderHwnd)
            return { needsChange: false, insertAfter: 0 }

        ; Walk strictly above targetHwnd using Win32 APIs that ignore DetectHiddenWindows,
        ; so hidden WS_EX_TOPMOST overlays (for example SnapPreview) act as valid anchors
        ; instead of falling back to HWND_TOPMOST and jumping over a front pinned window.
        seen := Map()
        cur := prev
        steps := 0
        while (cur && steps < 512) {
            if (seen.Has(cur))
                break
            seen[cur] := true
            steps++
            if (cur != borderHwnd && DllCall("user32\IsWindow", "ptr", cur, "int")) {
                if (this._GetExStyle(cur) & 0x8) ; WS_EX_TOPMOST
                    return { needsChange: true, insertAfter: cur }
            }
            cur := DllCall("user32\GetWindow", "ptr", cur, "uint", 3, "ptr") ; GW_HWNDPREV
        }
        return { needsChange: true, insertAfter: -1 } ; HWND_TOPMOST
    }

    static UpdateBorder(hwnd, style := "", preValidated := false) {
        if (!hwnd || this.IsBorderHwnd(hwnd) || this._updating)
            return
        if (!IsObject(style))
            style := this.ResolveStyle()

        if (!preValidated && !this._ShouldTrackWindow(hwnd, style)) {
            this.RemoveBorder(hwnd)
            return
        }

        bounds := this.GetWindowBounds(hwnd)
        if (!IsObject(bounds) || bounds.w <= 0 || bounds.h <= 0) {
            this.RemoveBorder(hwnd)
            return
        }

        this._updating := true
        try {
            dpi := OsdRenderer.GetMonitorDpi(bounds.x, bounds.y, bounds.x + bounds.w, bounds.y + bounds.h)
            bw := this.ComputeEffectiveWidth(style.width, dpi, bounds.w, bounds.h)
            if (bw <= 0) {
                this.RemoveBorder(hwnd)
                return
            }

            entry := 0
            created := false
            if (this.borders.Has(hwnd)) {
                existing := this.borders[hwnd]
                if (existing && existing.hwnd && DllCall("user32\IsWindow", "ptr", existing.hwnd, "int")) {
                    entry := existing
                } else {
                    this.RemoveBorder(hwnd)
                }
            }
            if (!entry) {
                entry := this._CreateBorderEntry(hwnd, style)
                created := true
            }

            bHwnd := entry.hwnd
            posChanged := (created || entry.rect.x != bounds.x || entry.rect.y != bounds.y)
            sizeChanged := (created || entry.rect.w != bounds.w || entry.rect.h != bounds.h)
            bwChanged := (created || entry.bw != bw)
            colorChanged := (!created && entry.colorHex != style.colorHex)
            alphaChanged := (!created && entry.alpha != style.alpha)
            isVisible := !!DllCall("user32\IsWindowVisible", "ptr", bHwnd, "int")

            if (colorChanged) {
                try entry.gui.BackColor := style.colorHex
                entry.colorHex := style.colorHex
            }
            if (alphaChanged) {
                DllCall("user32\SetLayeredWindowAttributes", "ptr", bHwnd, "uint", 0, "uchar", style.alpha, "uint", 2)
                entry.alpha := style.alpha
            }
            if (sizeChanged || bwChanged) {
                if (this._ApplyRegion(bHwnd, bounds.w, bounds.h, bw))
                    entry.bw := bw
            }
            if (colorChanged) {
                DllCall("user32\RedrawWindow", "ptr", bHwnd, "ptr", 0, "ptr", 0, "uint", 0x0105) ; RDW_INVALIDATE | RDW_ERASE | RDW_UPDATENOW
            }

            zInfo := this._ResolveZOrderTarget(hwnd, bHwnd)
            needsShow := (!isVisible)
            if (posChanged || sizeChanged || zInfo.needsChange || needsShow) {
                flags := this.ComputeSetWindowPosFlags(posChanged, sizeChanged, zInfo.needsChange, needsShow)
                DllCall("user32\SetWindowPos", "ptr", bHwnd, "ptr", zInfo.insertAfter
                    , "int", bounds.x, "int", bounds.y, "int", bounds.w, "int", bounds.h
                    , "uint", flags)
                entry.rect := { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h }
            }
            entry.dpi := dpi
        } catch {
            this.RemoveBorder(hwnd)
        } finally {
            this._updating := false
        }
    }

    static SyncWindow(hwnd) {
        style := this.ResolveStyle()
        if (!style.enabled || style.alpha <= 0 || OverviewController.isOpen) {
            this.RemoveBorder(hwnd)
            if (!style.enabled || style.alpha <= 0)
                this._DisableHooks()
            return
        }
        if (this._HasAnyPinnedActiveDesktop())
            this._EnableHooks()
        else
            this._DisableHooks()

        this.UpdateBorder(hwnd, style)
        if (this.borders.Count > 1)
            this.SyncZOrder()
        if (this.borders.Count > 0)
            this._StartWatchdog()
        else
            this._StopWatchdog()
    }

    static SyncAll() {
        global wsWindows
        style := this.ResolveStyle()
        if (!style.enabled || style.alpha <= 0) {
            this._StopWatchdog()
            this._DisableHooks()
            this.RemoveAll()
            return
        }

        if (OverviewController.isOpen) {
            this._StopWatchdog()
            this.HideAll()
            return
        }

        hasPinnedDesktop := this._HasAnyPinnedActiveDesktop()
        if (!hasPinnedDesktop) {
            this._StopWatchdog()
            this._DisableHooks()
            this.RemoveAll()
            return
        }

        this._EnableHooks()

        seenValid := Map()
        for hwnd in wsWindows {
            if (this._ShouldTrackWindow(hwnd, style)) {
                seenValid[hwnd] := true
                this.UpdateBorder(hwnd, style, true)
            }
        }

        toRemove := []
        for hwnd in this.borders {
            if (!seenValid.Has(hwnd))
                toRemove.Push(hwnd)
        }
        for hwnd in toRemove
            this.RemoveBorder(hwnd)

        this.SyncZOrder()
        if (this.borders.Count > 0)
            this._StartWatchdog()
        else
            this._StopWatchdog()
    }

    static SyncZOrder() {
        if (this.borders.Count == 0 || OverviewController.isOpen || this._updating)
            return
        this._updating := true
        try {
            ; Walk top-to-bottom so higher pinned windows settle before lower ones
            for hwnd in WinGetList() {
                if (!this.borders.Has(hwnd))
                    continue
                entry := this.borders[hwnd]
                if (!entry || !entry.hwnd || !DllCall("user32\IsWindow", "ptr", entry.hwnd, "int"))
                    continue
                zInfo := this._ResolveZOrderTarget(hwnd, entry.hwnd)
                if (zInfo.needsChange) {
                    DllCall("user32\SetWindowPos", "ptr", entry.hwnd, "ptr", zInfo.insertAfter
                        , "int", 0, "int", 0, "int", 0, "int", 0
                        , "uint", 0x0013) ; SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
                }
            }
        } finally {
            this._updating := false
        }
    }

    static Watchdog() {
        style := this.ResolveStyle()
        if (!style.enabled || style.alpha <= 0 || OverviewController.isOpen || !this._HasAnyPinnedActiveDesktop()) {
            if (!style.enabled || style.alpha <= 0 || !this._HasAnyPinnedActiveDesktop()) {
                this._DisableHooks()
                this.RemoveAll()
            } else {
                this.HideAll()
            }
            this._StopWatchdog()
            return
        }

        if (this.borders.Count == 0) {
            this._StopWatchdog()
            return
        }

        targets := []
        for hwnd in this.borders
            targets.Push(hwnd)
        for hwnd in targets
            this.UpdateBorder(hwnd, style)
        if (this.borders.Count > 1)
            this.SyncZOrder()
    }

    static _StartWatchdog() {
        if (this._watchdogTimer || this.borders.Count == 0 || OverviewController.isOpen)
            return
        this._watchdogTimer := ObjBindMethod(this, "Watchdog")
        SetTimer(this._watchdogTimer, this.WatchdogIntervalMs)
    }

    static _StopWatchdog() {
        if (this._watchdogTimer) {
            try SetTimer(this._watchdogTimer, 0)
            this._watchdogTimer := 0
        }
    }

    static _EnableHooks() {
        if (this._winEventHooks.Length > 0)
            return
        if (!this._winEventCallback)
            this._winEventCallback := CallbackCreate(ObjBindMethod(this, "_OnWinEvent"), "C", 7)
        static rangeDefs := [
            [0x0016, 0x0017], ; EVENT_SYSTEM_MINIMIZESTART..MINIMIZEEND
            [0x8001, 0x8003], ; EVENT_OBJECT_DESTROY..HIDE
            [0x800B, 0x800B], ; EVENT_OBJECT_LOCATIONCHANGE
            [0x8017, 0x8018]  ; EVENT_OBJECT_CLOAKED..UNCLOAKED
        ]
        for rangeDef in rangeDefs {
            hHook := DllCall("user32\SetWinEventHook"
                , "uint", rangeDef[1], "uint", rangeDef[2]
                , "ptr", 0
                , "ptr", this._winEventCallback
                , "uint", 0, "uint", 0
                , "uint", 0, "ptr")
            if (hHook)
                this._winEventHooks.Push(hHook)
        }
    }

    static _DisableHooks() {
        for hHook in this._winEventHooks {
            if (hHook)
                try DllCall("user32\UnhookWinEvent", "ptr", hHook)
        }
        this._winEventHooks := []
        if (this._winEventCallback) {
            try CallbackFree(this._winEventCallback)
            this._winEventCallback := 0
        }
    }

    static _OnWinEvent(hHook, event, hwnd, idObject, idChild, dwEventThread, dwmsEventTime) {
        global wsWindows
        if (!hwnd || idObject != 0 || idChild != 0 || this.IsBorderHwnd(hwnd))
            return
        try {
            if (event == 0x8001 || event == 0x8003 || event == 0x0016 || event == 0x8017) {
                ; DESTROY / HIDE / MINIMIZESTART / CLOAKED
                if (this.borders.Has(hwnd))
                    this.RemoveBorder(hwnd)
                return
            }
            if (event == 0x800B) {
                ; LOCATIONCHANGE
                if (this.borders.Has(hwnd)) {
                    this.UpdateBorder(hwnd)
                } else if (wsWindows.Has(hwnd)) {
                    this._TryAttachWindow(hwnd, false)
                }
                return
            }
            if (event == 0x8002 || event == 0x0017 || event == 0x8018) {
                ; SHOW / MINIMIZEEND / UNCLOAKED
                if (wsWindows.Has(hwnd))
                    this._TryAttachWindow(hwnd, true)
            }
        }
    }

    static _TryAttachWindow(hwnd, alignIfMissing) {
        global wsWindows, desktopStates, currentWorkspaces
        if (!wsWindows.Has(hwnd))
            return
        info := wsWindows[hwnd]
        if (info.ws <= 0 || info.isOffscreen)
            return
        if (!currentWorkspaces.Has(info.mon) || currentWorkspaces[info.mon] != info.ws)
            return
        stateKey := info.mon "_" info.ws
        if (!desktopStates.Has(stateKey) || !desktopStates[stateKey])
            return
        style := this.ResolveStyle()
        if (!style.enabled || style.alpha <= 0 || OverviewController.isOpen)
            return
        isTop := !!(this._GetExStyle(hwnd) & 0x8)
        if (!isTop) {
            if (!alignIfMissing || !IsEligibleFloatingWindow(hwnd))
                return
            AlignWindowToDesktopState(hwnd, false)
            isTop := !!(this._GetExStyle(hwnd) & 0x8)
            if (!isTop)
                return
        }
        if (!this._ShouldTrackWindow(hwnd, style))
            return
        this.UpdateBorder(hwnd, style, true)
        if (this.borders.Count > 0)
            this._StartWatchdog()
    }
}
