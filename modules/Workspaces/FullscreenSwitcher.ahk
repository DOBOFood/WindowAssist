#Requires AutoHotkey v2.0

/**
 * Cycles fullscreen windows on the active workspace of the foreground monitor.
 * Stateless: candidates are rebuilt from wsWindows on every invocation, in the
 * stable WorkspaceOrder sequence (never raw WinGetList Z-order, which would
 * ping-pong between the top two windows after each activation).
 */
class FullscreenSwitcher {
    static IsEnabled() {
        return !!ConfigManager.Get("general.fullscreenSwitch.enabled", true)
    }

    static IncludeMaximized() {
        return !!ConfigManager.Get("general.fullscreenSwitch.includeMaximized", false)
    }

    ; Pure fullscreen predicate over a window rect and the FULL monitor rect
    ; (MonitorGet, not the work area). isMaximized comes from the WS_MAXIMIZE
    ; style bit; the live wrapper ORs in its own MinMax check. Minimized
    ; windows (WS_MINIMIZE / the -32000,-32000 sentinel) never match.
    static IsFullscreenRect(style, wx, wy, ww, wh, monL, monT, monR, monB, includeMaximized) {
        if (ww <= 0 || wh <= 0 || monR <= monL || monB <= monT)
            return false
        if (wx == -32000 && wy == -32000)
            return false
        if (style & 0x20000000) ; WS_MINIMIZE
            return false

        isMaximized := (style & 0x01000000) != 0 ; WS_MAXIMIZE
        if (isMaximized) {
            if (!includeMaximized)
                return false
            return true
        }

        tol := 2 ; absorb DPI rounding on the monitor edges
        coversFullMonitor := (wx <= monL + tol && wy <= monT + tol
            && wx + ww >= monR - tol && wy + wh >= monB - tol)
        if (!coversFullMonitor)
            return false

        noCaption := (style & 0x00C00000) != 0x00C00000 ; full WS_CAPTION (WS_BORDER | WS_DLGFRAME)
        isPopupNoCaption := (style & 0x80000000) && noCaption ; WS_POPUP without WS_CAPTION
        noThickframe := !(style & 0x00040000) ; WS_THICKFRAME
        return !!(isPopupNoCaption || noCaption || noThickframe)
    }

    static IsFullscreenLike(hwnd, includeMaximized) {
        try {
            if (!hwnd || !WinExist("ahk_id " hwnd))
                return false

            minMax := WinGetMinMax("ahk_id " hwnd)
            if (minMax == -1)
                return false

            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x20000000) ; WS_MINIMIZE
                return false

            ; Independent OR branch: a false here (e.g. titleBar-eligible F11
            ; browser/Electron windows) must not veto the rect check below.
            if (IsGameOrExclusiveWindow(hwnd))
                return true

            effectiveStyle := style
            if (minMax == 1)
                effectiveStyle := effectiveStyle | 0x01000000 ; WS_MAXIMIZE

            monIdx := GetWindowMonitor(hwnd)
            monL := 0, monT := 0, monR := 0, monB := 0
            if (!MonitorGet(monIdx, &monL, &monT, &monR, &monB))
                return false

            WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
            return this.IsFullscreenRect(effectiveStyle, wx, wy, ww, wh, monL, monT, monR, monB, includeMaximized)
        } catch {
            return false
        }
    }

    ; Pure cycle step over an already-ordered candidate list.
    ; currentHwnd outside the list: next -> first, prev -> last.
    static ComputeNextCandidate(candidates, currentHwnd, dir) {
        if (!(candidates is Array) || candidates.Length == 0)
            return 0
        if (candidates.Length == 1)
            return candidates[1]

        step := (dir < 0) ? -1 : 1
        idx := 0
        for i, h in candidates {
            if (h == currentHwnd) {
                idx := i
                break
            }
        }
        if (idx == 0)
            return (step > 0) ? candidates[1] : candidates[candidates.Length]

        nextIdx := idx + step
        if (nextIdx > candidates.Length)
            nextIdx := 1
        else if (nextIdx < 1)
            nextIdx := candidates.Length
        return candidates[nextIdx]
    }

    ; Foreground window's monitor, then lastActive, then the cursor monitor.
    static ResolveTargetMonitor() {
        global wsWindows, lastActiveHwnd

        fgRoot := 0
        try {
            fgId := WinGetID("A")
            if (fgId)
                fgRoot := GetRootManagedWindow(fgId)
        } catch {
            fgRoot := 0
        }
        if (fgRoot && wsWindows.Has(fgRoot) && !wsWindows[fgRoot].isOffscreen)
            return wsWindows[fgRoot].mon

        if (lastActiveHwnd && wsWindows.Has(lastActiveHwnd) && WinExist("ahk_id " lastActiveHwnd)
            && !wsWindows[lastActiveHwnd].isOffscreen) {
            return wsWindows[lastActiveHwnd].mon
        }

        return GetCurrentTargetMonitor()
    }

    static IsCycleCandidate(hwnd, includeMaximized) {
        global wsWindows
        try {
            if (!hwnd || !WinExist("ahk_id " hwnd))
                return false
            if (!wsWindows.Has(hwnd))
                return false

            info := wsWindows[hwnd]
            if (info.isOffscreen || info.ws == 0)
                return false
            if (PocketManager.IsInPocket(hwnd) || PocketManager.IsBorderHwnd(hwnd)
                || PinnedBorderManager.IsBorderHwnd(hwnd)
                || OverviewController.IsOverviewHwnd(hwnd)) {
                return false
            }
            if (IsWindowCloaked(hwnd))
                return false
            if (!DllCall("IsWindowVisible", "ptr", hwnd, "int"))
                return false
            if (!IsManagedWindow(hwnd))
                return false

            return this.IsFullscreenLike(hwnd, includeMaximized)
        } catch {
            return false
        }
    }

    static CollectCandidates(mon, includeMaximized) {
        global wsWindows, currentWorkspaces
        result := []
        if (mon < 1 || mon > currentWorkspaces.Length)
            return result

        ws := currentWorkspaces[mon]
        ordered := WorkspaceOrder.GetOrderedHwnds(mon, ws, wsWindows)
        for h in ordered {
            if (this.IsCycleCandidate(h, includeMaximized))
                result.Push(h)
        }
        return result
    }

    static Cycle(dir) {
        if (!this.IsEnabled())
            return false

        candidates := this.CollectCandidates(this.ResolveTargetMonitor(), this.IncludeMaximized())
        if (candidates.Length == 0)
            return false

        currentHwnd := 0
        try {
            fgId := WinGetID("A")
            if (fgId)
                currentHwnd := GetRootManagedWindow(fgId)
        } catch {
            currentHwnd := 0
        }

        targetHwnd := this.ComputeNextCandidate(candidates, currentHwnd, dir)
        if (!targetHwnd || targetHwnd == currentHwnd)
            return false

        topHwnd := GetTopActiveWindow(targetHwnd)
        Win32API.ForceActivateWindow(topHwnd ? topHwnd : targetHwnd)
        return true
    }
}
