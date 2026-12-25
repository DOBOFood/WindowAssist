#Requires AutoHotkey v2.0

class LayerPeeker {
    ; Legacy click-cycle state
    static lastPeekTime := 0
    static lastX := -1
    static lastY := -1
    static cycleHwnds := []
    static cycleIndex := 0
    static cycleMode := ""

    ; New hold-preview state
    static _isActive := false
    static ops := 0
    static activeShortcut := ""
    static enteredByModifierClick := false
    static monitorHint := 0
    static previewEntries := []      ; top-to-bottom visual order
    static previewCycleOrder := []   ; smallest-area to largest-area hwnds
    static entryByHwnd := Map()
    static selectedHwnd := 0
    static prevForegroundHwnd := 0
    static origZOrder := []
    static lastInsideHwnds := Map()
    static lastHoverX := -999999
    static lastHoverY := -999999
    static swallowedLButton := false
    static borderGui := 0
    static borderHwnd := 0
    static pollTimerFn := 0
    static suppressedShortcut := ""
    static suppressedOps := 0
    static suppressedTimerFn := 0
    static PreviewDimAlpha := 195
    static PreviewBorderWidth := 3

    static IsActive() => this._isActive
    static HasSwallowedLButton() => this.swallowedLButton
    static HasSuppressedShortcut() => (this.suppressedShortcut != "")
    static IsBorderHwnd(hwnd) => (hwnd && this.borderHwnd && hwnd == this.borderHwnd)

    static Reset() {
        this.lastPeekTime := 0
        this.lastX := -1
        this.lastY := -1
        this.cycleHwnds := []
        this.cycleIndex := 0
        this.cycleMode := ""
        if (this._isActive)
            this.Cancel()
    }

    ; ------------------------------------------------------------------
    ; Pure testable helpers
    ; ------------------------------------------------------------------

    static _GetField(obj, name, defaultVal := 0) {
        if (obj is Map)
            return obj.Has(name) ? obj[name] : defaultVal
        if (IsObject(obj) && obj.HasOwnProp(name))
            return obj.%name%
        return defaultVal
    }

    static _GetItemHwnd(item) {
        return this._GetField(item, "hwnd", 0)
    }

    static _GetItemRect(item) {
        if (item is Map)
            return item.Has("rect") ? item["rect"] : item
        if (IsObject(item) && item.HasOwnProp("rect"))
            return item.rect
        return item
    }

    static _GetRectField(rect, name) {
        return this._GetField(rect, name, 0)
    }

    static _PointInRect(x, y, rect) {
        rx := this._GetRectField(rect, "x")
        ry := this._GetRectField(rect, "y")
        rw := this._GetRectField(rect, "w")
        rh := this._GetRectField(rect, "h")
        return (rw > 0 && rh > 0 && x >= rx && x < (rx + rw) && y >= ry && y < (ry + rh))
    }

    static SortPreviewByArea(items) {
        decorated := []
        for idx, item in items {
            rect := this._GetItemRect(item)
            rw := Max(0, this._GetRectField(rect, "w"))
            rh := Max(0, this._GetRectField(rect, "h"))
            decorated.Push({ item: item, area: rw * rh, idx: idx })
        }
        i := 2
        while (i <= decorated.Length) {
            cur := decorated[i]
            j := i - 1
            while (j >= 1 && (decorated[j].area > cur.area || (decorated[j].area == cur.area && decorated[j].idx > cur.idx))) {
                decorated[j + 1] := decorated[j]
                j--
            }
            decorated[j + 1] := cur
            i++
        }
        result := []
        for d in decorated
            result.Push(d.item)
        return result
    }

    static HitTestPreview(x, y, orderedItems) {
        for item in orderedItems {
            if (this._PointInRect(x, y, this._GetItemRect(item)))
                return this._GetItemHwnd(item)
        }
        return 0
    }

    static HitTestAllPreview(x, y, orderedItems) {
        hits := []
        for item in orderedItems {
            if (this._PointInRect(x, y, this._GetItemRect(item)))
                hits.Push(this._GetItemHwnd(item))
        }
        return hits
    }

    static PickHoverCrossingTarget(insideCycleHwnds, prevInsideMap, previewOrderHwnds, selectedHwnd) {
        insideSet := Map()
        for h in insideCycleHwnds
            insideSet[h] := true

        ; Step A: Entering a new window's bounds (ordered smallest-to-largest)
        for h in insideCycleHwnds {
            if (!prevInsideMap.Has(h))
                return h
        }

        ; Step B: Leaving the currently selected window's bounds falls back to topmost remaining
        if (selectedHwnd && !insideSet.Has(selectedHwnd)) {
            for item in previewOrderHwnds {
                h := IsObject(item) ? this._GetItemHwnd(item) : item
                if (insideSet.Has(h))
                    return h
            }
            return 0
        }

        ; Step C: No border crossing -> preserve current selection (wheel/click stays put)
        return 0
    }

    static BuildRestorePlan(entries, selectedHwnd, cancelled := false, origZOrder := 0) {
        activateHwnd := (!cancelled && selectedHwnd) ? selectedHwnd : 0
        removeTopMost := []
        restoreNormal := []
        restoreAlpha := []

        ; Sort entries back to their original Z-order for non-selected windows
        byOrig := []
        for entry in entries
            byOrig.Push(entry)
        i := 2
        while (i <= byOrig.Length) {
            cur := byOrig[i]
            j := i - 1
            curZ := this._GetField(cur, "origZ", 0)
            while (j >= 1 && this._GetField(byOrig[j], "origZ", 0) > curZ) {
                byOrig[j + 1] := byOrig[j]
                j--
            }
            byOrig[j + 1] := cur
            i++
        }

        for entry in byOrig {
            h := this._GetItemHwnd(entry)
            origTop := !!this._GetField(entry, "isTopMost", false)
            if (!origTop)
                removeTopMost.Push(h)
            if (h != activateHwnd && !origTop)
                restoreNormal.Push(h)
            restoreAlpha.Push({
                hwnd: h,
                origLayered: !!this._GetField(entry, "origLayered", false),
                hasAlpha: !!this._GetField(entry, "hasAlpha", false),
                origAlpha: this._GetField(entry, "origAlpha", 255),
                wasModified: !!this._GetField(entry, "alphaModified", false)
            })
        }

        restorePlacements := []
        if (IsObject(origZOrder) && origZOrder.Length > 0) {
            restoreNormalSet := Map()
            for h in restoreNormal
                restoreNormalSet[h] := true
            origTopMostSet := Map()
            for entry in byOrig {
                if (this._GetField(entry, "isTopMost", false))
                    origTopMostSet[this._GetItemHwnd(entry)] := true
            }
            placed := Map()
            anchor := 0
            for h in origZOrder {
                if (!h || h == activateHwnd || origTopMostSet.Has(h))
                    continue
                if (restoreNormalSet.Has(h)) {
                    if (!placed.Has(h)) {
                        restorePlacements.Push({ hwnd: h, insertAfter: anchor })
                        placed[h] := true
                        anchor := h
                    }
                } else {
                    anchor := h
                }
            }
            for h in restoreNormal {
                if (!placed.Has(h)) {
                    restorePlacements.Push({ hwnd: h, insertAfter: anchor })
                    placed[h] := true
                    anchor := h
                }
            }
        } else {
            anchor := 0
            for h in restoreNormal {
                restorePlacements.Push({ hwnd: h, insertAfter: anchor })
                anchor := h
            }
        }

        return {
            activateHwnd: activateHwnd,
            removeTopMost: removeTopMost,
            restoreNormal: restoreNormal,
            restorePlacements: restorePlacements,
            restoreAlpha: restoreAlpha
        }
    }

    ; ------------------------------------------------------------------
    ; New hold-preview engine
    ; ------------------------------------------------------------------

    static _IsHoverAutoSelect() {
        if (this.ops && this.ops.HasOwnProp("hoverAutoSelect"))
            return !!this.ops.hoverAutoSelect
        return HotkeyManager._ToBool(ConfigManager.Get("general.peeker.hoverAutoSelect", false))
    }

    static _GetCursorPos() {
        if (this.ops && this.ops.HasOwnProp("getCursor"))
            return this.ops.getCursor()
        CoordMode("Mouse", "Screen")
        mx := 0, my := 0
        MouseGetPos(&mx, &my)
        return { x: mx, y: my }
    }

    static _IsWindowAlive(hwnd) {
        if (this.ops && this.ops.HasOwnProp("isAlive"))
            return !!this.ops.isAlive(hwnd)
        return !!(hwnd && DllCall("user32\IsWindow", "ptr", hwnd, "int"))
    }

    static _IsShortcutHeld(scStr) {
        if (this.ops && this.ops.HasOwnProp("isShortcutHeld"))
            return !!this.ops.isShortcutHeld(scStr)
        if (Trim(String(scStr)) == "")
            return false
        return HotkeyManager.AreShortcutTokensPressed(scStr)
    }

    static _GetWindowRect(hwnd) {
        if (this.ops && this.ops.HasOwnProp("getRect"))
            return this.ops.getRect(hwnd)
        rectBuf := Buffer(16, 0)
        ; DWMWA_EXTENDED_FRAME_BOUNDS = 9
        hr := DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", rectBuf, "uint", 16)
        if (hr == 0) {
            rx := NumGet(rectBuf, 0, "int")
            ry := NumGet(rectBuf, 4, "int")
            rw := NumGet(rectBuf, 8, "int") - rx
            rh := NumGet(rectBuf, 12, "int") - ry
            if (rw > 0 && rh > 0)
                return { x: rx, y: ry, w: rw, h: rh }
        }
        wx := 0, wy := 0, ww := 0, wh := 0
        try WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
        return { x: wx, y: wy, w: ww, h: wh }
    }

    static _WinCaptureZOrder() {
        list := []
        for h in WinGetList() {
            try {
                if (h && DllCall("user32\IsWindowVisible", "ptr", h, "int") && !IsWindowCloaked(h))
                    list.Push(h)
            }
        }
        return list
    }

    static _WinCaptureWindowState(hwnd, zIdx) {
        exStyle := 0
        try exStyle := WinGetExStyle("ahk_id " hwnd)
        isTopMost := !!(exStyle & 0x8) ; WS_EX_TOPMOST
        origLayered := !!(exStyle & 0x00080000) ; WS_EX_LAYERED
        hasAlpha := false
        origAlpha := 255
        canDim := true

        if (origLayered) {
            crKey := 0
            bAlpha := 0
            dwFlags := 0
            ok := DllCall("user32\GetLayeredWindowAttributes", "ptr", hwnd, "uint*", &crKey, "uchar*", &bAlpha, "uint*", &dwFlags, "int")
            if (ok) {
                if (dwFlags & 0x2) { ; LWA_ALPHA
                    hasAlpha := true
                    origAlpha := bAlpha
                }
                if (dwFlags & 0x1) { ; LWA_COLORKEY
                    canDim := false
                }
            } else {
                ; Window likely uses UpdateLayeredWindow -> never touch its layered attributes
                canDim := false
            }
        }

        return {
            hwnd: hwnd,
            rect: this._GetWindowRect(hwnd),
            origZ: zIdx,
            origExStyle: exStyle,
            isTopMost: isTopMost,
            origLayered: origLayered,
            hasAlpha: hasAlpha,
            origAlpha: origAlpha,
            canDim: canDim,
            alphaModified: false
        }
    }

    static _IsFloatingOnCurrentWorkspaces(hwnd) {
        global wsWindows, currentWorkspaces, Rules
        try {
            if (!hwnd || !WinExist("ahk_id " hwnd) || !DllCall("user32\IsWindowVisible", "ptr", hwnd) || IsWindowCloaked(hwnd))
                return false
            if (this.IsBorderHwnd(hwnd))
                return false
            if (this.IsTopLayerElement(hwnd))
                return false

            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x21000000) ; WS_MINIMIZE || WS_MAXIMIZE
                return false
            if (WinGetMinMax("ahk_id " hwnd) != 0)
                return false

            winClass := StrLower(WinGetClass("ahk_id " hwnd))
            if (Rules.systemClasses.Has(winClass) || winClass = "progman" || winClass = "workerw" || winClass = "shell_traywnd" || winClass = "shell_secondarytraywnd")
                return false

            procName := StrLower(WinGetProcessName("ahk_id " hwnd))
            if (Rules.ignoreProcesses.Has(procName))
                return false

            if (WinGetTitle("ahk_id " hwnd) == "")
                return false

            if (!IsMainWindow(hwnd))
                return false

            wMon := GetWindowMonitor(hwnd)
            mL := 0, mT := 0, mR := 0, mB := 0
            if (MonitorGet(wMon, &mL, &mT, &mR, &mB)) {
                wx := 0, wy := 0, ww := 0, wh := 0
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
                if (wx <= mL && wy <= mT && (wx + ww) >= mR && (wy + wh) >= mB)
                    return false
            }

            if (wsWindows.Has(hwnd)) {
                info := wsWindows[hwnd]
                curWs := currentWorkspaces.Has(info.mon) ? currentWorkspaces[info.mon] : 1
                if (info.ws != curWs || info.isOffscreen)
                    return false
            }
            return true
        } catch {
            return false
        }
    }

    static _WinCollectFloating() {
        entries := []
        zList := this._WinCaptureZOrder()
        for idx, hwnd in zList {
            if (!this._IsFloatingOnCurrentWorkspaces(hwnd))
                continue
            entries.Push(this._WinCaptureWindowState(hwnd, idx))
        }
        return { entries: entries, zOrder: zList }
    }

    static _MaskAltMenu() {
        if (this.ops) {
            if (this.ops.HasOwnProp("maskAlt"))
                this.ops.maskAlt()
            return
        }
        if (GetKeyState("Alt", "P") || GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P"))
            Send("{Blind}{vkE8}")
    }

    static _ApplyPreviewOrderToZ() {
        if (this.ops) {
            if (this.ops.HasOwnProp("applyPreviewOrder"))
                this.ops.applyPreviewOrder(this.previewOrderHwnds())
            return
        }
        ; Place preview windows in HWND_TOPMOST preserving relative order (bottom -> top)
        SWP_FLAGS := 0x0013 ; SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE
        i := this.previewEntries.Length
        while (i >= 1) {
            h := this.previewEntries[i].hwnd
            if (DllCall("user32\IsWindow", "ptr", h, "int"))
                DllCall("user32\SetWindowPos", "ptr", h, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", SWP_FLAGS)
            i--
        }
        if (this.borderHwnd && DllCall("user32\IsWindow", "ptr", this.borderHwnd, "int"))
            DllCall("user32\SetWindowPos", "ptr", this.borderHwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", SWP_FLAGS)
    }

    static previewOrderHwnds() {
        arr := []
        for e in this.previewEntries
            arr.Push(e.hwnd)
        return arr
    }

    static _ApplyPreviewOpacity() {
        if (this.ops) {
            if (this.ops.HasOwnProp("applyOpacity"))
                this.ops.applyOpacity(this.selectedHwnd)
            return
        }
        for entry in this.previewEntries {
            if (!entry.canDim || !DllCall("user32\IsWindow", "ptr", entry.hwnd, "int"))
                continue
            if (entry.hwnd == this.selectedHwnd) {
                if (entry.alphaModified) {
                    this._RestoreEntryAlpha(entry)
                    entry.alphaModified := false
                }
            } else {
                targetAlpha := entry.hasAlpha ? Min(entry.origAlpha, this.PreviewDimAlpha) : this.PreviewDimAlpha
                try {
                    WinSetTransparent(targetAlpha, "ahk_id " entry.hwnd)
                    entry.alphaModified := true
                }
            }
        }
    }

    static _RestoreEntryAlpha(entry) {
        h := entry.hwnd
        if (!h || !DllCall("user32\IsWindow", "ptr", h, "int"))
            return
        try {
            if (entry.origLayered) {
                if (entry.hasAlpha)
                    WinSetTransparent(entry.origAlpha, "ahk_id " h)
            } else {
                WinSetTransparent("Off", "ahk_id " h)
            }
        }
    }

    static _ShowBorderFor(hwnd) {
        if (this.ops) {
            if (this.ops.HasOwnProp("showBorder"))
                this.ops.showBorder(hwnd)
            return
        }
        if (!hwnd || !DllCall("user32\IsWindow", "ptr", hwnd, "int")) {
            this._HideBorder()
            return
        }
        r := this._GetWindowRect(hwnd)
        if (r.w <= 0 || r.h <= 0) {
            this._HideBorder()
            return
        }
        bw := this.PreviewBorderWidth
        accentHex := StrReplace(Theme.AccentColor(), "#", "")
        if (accentHex == "")
            accentHex := "0078D7"

        if (!this.borderGui || !DllCall("user32\IsWindow", "ptr", this.borderGui.Hwnd, "int")) {
            this.borderGui := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale +E0x20 +E0x08000000")
            this.borderHwnd := this.borderGui.Hwnd
        }
        this.borderGui.BackColor := accentHex

        hRgnOuter := DllCall("gdi32\CreateRectRgn", "int", 0, "int", 0, "int", r.w, "int", r.h, "ptr")
        hRgnInner := DllCall("gdi32\CreateRectRgn", "int", bw, "int", bw, "int", Max(bw, r.w - bw), "int", Max(bw, r.h - bw), "ptr")
        hRgnDiff  := DllCall("gdi32\CreateRectRgn", "int", 0, "int", 0, "int", 0, "int", 0, "ptr")
        DllCall("gdi32\CombineRgn", "ptr", hRgnDiff, "ptr", hRgnOuter, "ptr", hRgnInner, "int", 4) ; RGN_DIFF
        DllCall("user32\SetWindowRgn", "ptr", this.borderHwnd, "ptr", hRgnDiff, "int", 1)
        DllCall("gdi32\DeleteObject", "ptr", hRgnOuter)
        DllCall("gdi32\DeleteObject", "ptr", hRgnInner)

        this.borderGui.Show("x" r.x " y" r.y " w" r.w " h" r.h " NoActivate")
        DllCall("user32\SetWindowPos", "ptr", this.borderHwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
    }

    static _HideBorder() {
        if (this.ops) {
            if (this.ops.HasOwnProp("hideBorder"))
                this.ops.hideBorder()
            return
        }
        if (this.borderGui) {
            try this.borderGui.Destroy()
        }
        this.borderGui := 0
        this.borderHwnd := 0
    }

    static _StopPollTimer() {
        if (this.pollTimerFn) {
            SetTimer(this.pollTimerFn, 0)
            this.pollTimerFn := 0
        }
    }

    static _StopSuppressedTimer() {
        if (this.suppressedTimerFn) {
            SetTimer(this.suppressedTimerFn, 0)
            this.suppressedTimerFn := 0
        }
    }

    static _CollectInsideCycleHwnds(x, y) {
        arr := []
        for h in this.previewCycleOrder {
            if (!this.entryByHwnd.Has(h))
                continue
            e := this.entryByHwnd[h]
            if (this._PointInRect(x, y, e.rect))
                arr.Push(h)
        }
        return arr
    }

    static Start(shortcutStr, monitorHintOrOps := 0, enteredByModifierClick := false) {
        if (this._isActive)
            return false

        sc := Trim(String(shortcutStr))
        isMock := IsObject(monitorHintOrOps)
        if (this.suppressedShortcut != "" && this.suppressedShortcut == sc) {
            held := isMock && monitorHintOrOps.HasOwnProp("isShortcutHeld")
                ? !!monitorHintOrOps.isShortcutHeld(sc)
                : HotkeyManager.AreShortcutTokensPressed(sc)
            if (held)
                return false
            this.suppressedShortcut := ""
            this._StopSuppressedTimer()
        }

        this.ops := isMock ? monitorHintOrOps : 0
        this.monitorHint := isMock ? 0 : Integer(monitorHintOrOps)
        this.activeShortcut := sc
        this.enteredByModifierClick := !!enteredByModifierClick

        if (isMock && monitorHintOrOps.HasOwnProp("collect")) {
            collected := monitorHintOrOps.collect()
            rawEntries := (collected is Map) ? collected["entries"] : (collected.HasOwnProp("entries") ? collected.entries : collected)
            this.origZOrder := (collected is Map && collected.Has("zOrder")) ? collected["zOrder"] : (collected.HasOwnProp("zOrder") ? collected.zOrder : [])
        } else {
            collected := this._WinCollectFloating()
            rawEntries := collected.entries
            this.origZOrder := collected.zOrder
        }

        if (rawEntries.Length == 0) {
            this.ops := 0
            this.activeShortcut := ""
            this.enteredByModifierClick := false
            this.origZOrder := []
            return false
        }

        if (isMock && monitorHintOrOps.HasOwnProp("getForeground"))
            this.prevForegroundHwnd := monitorHintOrOps.getForeground()
        else
            this.prevForegroundHwnd := DllCall("GetForegroundWindow", "ptr")

        sorted := this.SortPreviewByArea(rawEntries)
        this.previewEntries := []
        this.previewCycleOrder := []
        this.entryByHwnd := Map()
        for idx, rawEntry in sorted {
            e := {
                hwnd: this._GetItemHwnd(rawEntry),
                rect: this._GetItemRect(rawEntry),
                origZ: this._GetField(rawEntry, "origZ", idx),
                origExStyle: this._GetField(rawEntry, "origExStyle", 0),
                isTopMost: !!this._GetField(rawEntry, "isTopMost", false),
                origLayered: !!this._GetField(rawEntry, "origLayered", false),
                hasAlpha: !!this._GetField(rawEntry, "hasAlpha", false),
                origAlpha: this._GetField(rawEntry, "origAlpha", 255),
                canDim: !!this._GetField(rawEntry, "canDim", true),
                alphaModified: false
            }
            this.previewEntries.Push(e)
            this.previewCycleOrder.Push(e.hwnd)
            this.entryByHwnd[e.hwnd] := e
        }

        pt := this._GetCursorPos()
        underCursor := this.HitTestPreview(pt.x, pt.y, this.previewEntries)
        this.selectedHwnd := underCursor ? underCursor : this.previewCycleOrder[1]

        this.lastInsideHwnds := Map()
        for h in this._CollectInsideCycleHwnds(pt.x, pt.y)
            this.lastInsideHwnds[h] := true
        this.lastHoverX := pt.x
        this.lastHoverY := pt.y
        this.swallowedLButton := false
        this._isActive := true

        this._MaskAltMenu()
        this._ApplyPreviewOrderToZ()
        this._ApplyPreviewOpacity()
        this._ShowBorderFor(this.selectedHwnd)

        if (!this.ops) {
            interval := this._IsHoverAutoSelect() ? 16 : 30
            this.pollTimerFn := ObjBindMethod(this, "_PollTick")
            SetTimer(this.pollTimerFn, interval)
        }
        return true
    }

    static _SelectPreviewWindow(hwnd, raiseToTop := true) {
        if (!hwnd || !this.entryByHwnd.Has(hwnd))
            return
        this.selectedHwnd := hwnd
        if (raiseToTop) {
            newOrder := [this.entryByHwnd[hwnd]]
            for e in this.previewEntries {
                if (e.hwnd != hwnd)
                    newOrder.Push(e)
            }
            this.previewEntries := newOrder
            this._ApplyPreviewOrderToZ()
        }
        this._ApplyPreviewOpacity()
        this._ShowBorderFor(hwnd)
    }

    static _PollTick() {
        if (!this._isActive) {
            this._StopPollTimer()
            return
        }
        if (this.CheckTriggerRelease())
            return

        ; Collect-then-delete dead windows from entryByHwnd and lastInsideHwnds
        deadSet := Map()
        for h, _ in this.entryByHwnd {
            if (!this._IsWindowAlive(h))
                deadSet[h] := true
        }
        for h, _ in this.lastInsideHwnds {
            if (!this._IsWindowAlive(h))
                deadSet[h] := true
        }
        deadHwnds := []
        for h, _ in deadSet
            deadHwnds.Push(h)
        deadFound := (deadHwnds.Length > 0)
        if (deadFound) {
            for h in deadHwnds {
                if (this.lastInsideHwnds.Has(h))
                    this.lastInsideHwnds.Delete(h)
                if (this.entryByHwnd.Has(h))
                    this.entryByHwnd.Delete(h)
            }
            aliveEntries := []
            for e in this.previewEntries {
                if (this.entryByHwnd.Has(e.hwnd))
                    aliveEntries.Push(e)
            }
            this.previewEntries := aliveEntries
            aliveCycle := []
            for h in this.previewCycleOrder {
                if (this.entryByHwnd.Has(h))
                    aliveCycle.Push(h)
            }
            this.previewCycleOrder := aliveCycle
            if (this.previewEntries.Length == 0) {
                this._EndPreview(true)
                return
            }
            if (!this.entryByHwnd.Has(this.selectedHwnd)) {
                this.selectedHwnd := this.previewEntries[1].hwnd
                this._ApplyPreviewOpacity()
                this._ShowBorderFor(this.selectedHwnd)
            }
        }

        if (!this._IsHoverAutoSelect())
            return

        pt := this._GetCursorPos()
        if (pt.x == this.lastHoverX && pt.y == this.lastHoverY && !deadFound)
            return

        this.lastHoverX := pt.x
        this.lastHoverY := pt.y

        insideCycle := this._CollectInsideCycleHwnds(pt.x, pt.y)
        newTarget := this.PickHoverCrossingTarget(insideCycle, this.lastInsideHwnds, this.previewEntries, this.selectedHwnd)

        nextInside := Map()
        for h in insideCycle
            nextInside[h] := true
        this.lastInsideHwnds := nextInside

        if (newTarget && newTarget != this.selectedHwnd)
            this._SelectPreviewWindow(newTarget, true)
    }

    static OnPreviewClick(fromHotkey := true) {
        if (!this._isActive)
            return
        if (fromHotkey)
            this.swallowedLButton := true

        pt := this._GetCursorPos()
        hits := this.HitTestAllPreview(pt.x, pt.y, this.previewEntries)
        if (hits.Length == 0)
            return

        if (hits.Length == 1) {
            if (hits[1] != this.selectedHwnd)
                this._SelectPreviewWindow(hits[1], true)
            return
        }

        ; Multiple windows under cursor: select hit window or cycle in stable area order
        if (hits[1] != this.selectedHwnd) {
            this._SelectPreviewWindow(hits[1], true)
            return
        }
        cycleHits := this._CollectInsideCycleHwnds(pt.x, pt.y)
        if (cycleHits.Length < 2)
            cycleHits := hits
        idx := 0
        for i, h in cycleHits {
            if (h == this.selectedHwnd) {
                idx := i
                break
            }
        }
        nextIdx := (idx >= cycleHits.Length) ? 1 : (idx + 1)
        this._SelectPreviewWindow(cycleHits[nextIdx], true)
    }

    static OnPreviewLButtonUp() {
        this.swallowedLButton := false
    }

    static OnPreviewWheel(delta) {
        if (!this._isActive || this.previewCycleOrder.Length == 0)
            return
        idx := 0
        for i, h in this.previewCycleOrder {
            if (h == this.selectedHwnd) {
                idx := i
                break
            }
        }
        if (idx == 0)
            idx := 1
        step := (delta >= 0) ? 1 : -1
        nextIdx := idx + step
        if (nextIdx > this.previewCycleOrder.Length)
            nextIdx := 1
        if (nextIdx < 1)
            nextIdx := this.previewCycleOrder.Length
        this._SelectPreviewWindow(this.previewCycleOrder[nextIdx], true)
    }

    static OnTriggerKeyUp(releasedTok := "") {
        if (!this._isActive)
            return false
        if (releasedTok != "" && HotkeyManager.ShortcutContainsToken(this.activeShortcut, releasedTok)) {
            ; Avoid ending generic Alt combos on unrelated side release while the other Alt is still held
            if (!this._IsShortcutHeld(this.activeShortcut)) {
                this._EndPreview(false)
                return true
            }
            if (HotkeyManager.IsLockToken(releasedTok) || !HotkeyManager.IsModifierToken(releasedTok)) {
                this._EndPreview(false)
                return true
            }
        }
        return this.CheckTriggerRelease()
    }

    static CheckTriggerRelease() {
        if (!this._isActive)
            return false
        if (!this._IsShortcutHeld(this.activeShortcut)) {
            this._EndPreview(false)
            return true
        }
        return false
    }

    static Cancel() {
        if (!this._isActive)
            return false
        sc := this.activeShortcut
        opsRef := this.ops
        stillHeld := (sc != "") ? this._IsShortcutHeld(sc) : false
        this._EndPreview(true)
        if (stillHeld) {
            this.suppressedShortcut := sc
            this.suppressedOps := opsRef
            if (!opsRef && !this.suppressedTimerFn) {
                this.suppressedTimerFn := ObjBindMethod(this, "_CheckSuppressedRelease")
                SetTimer(this.suppressedTimerFn, 25)
            }
        }
        return true
    }

    static CheckSuppressedRelease(opsOverride := 0) {
        return this._CheckSuppressedRelease(opsOverride)
    }

    static _CheckSuppressedRelease(opsOverride := 0) {
        if (this.suppressedShortcut == "") {
            this.suppressedOps := 0
            this._StopSuppressedTimer()
            return false
        }
        activeOps := IsObject(opsOverride) ? opsOverride : this.suppressedOps
        isHeld := (IsObject(activeOps) && activeOps.HasOwnProp("isShortcutHeld"))
            ? !!activeOps.isShortcutHeld(this.suppressedShortcut)
            : HotkeyManager.AreShortcutTokensPressed(this.suppressedShortcut)
        if (!isHeld) {
            this.suppressedShortcut := ""
            this.suppressedOps := 0
            this._StopSuppressedTimer()
            return true
        }
        return false
    }

    static _EndPreview(cancelled := false) {
        this._StopPollTimer()
        borderH := this.borderHwnd
        this._HideBorder()

        opsRef := this.ops
        prevFg := this.prevForegroundHwnd
        savedOrigZ := this.origZOrder
        capturedEntries := this.entryByHwnd

        filteredOrigZ := []
        for h in savedOrigZ {
            if (!h || (borderH && h == borderH))
                continue
            if (opsRef) {
                filteredOrigZ.Push(h)
                continue
            }
            if (capturedEntries.Has(h)) {
                filteredOrigZ.Push(h)
                continue
            }
            try {
                if (!DllCall("user32\IsWindow", "ptr", h, "int"))
                    continue
                if (!DllCall("user32\IsWindowVisible", "ptr", h, "int") || IsWindowCloaked(h))
                    continue
                if (WinGetExStyle("ahk_id " h) & 0x8) ; WS_EX_TOPMOST
                    continue
                filteredOrigZ.Push(h)
            } catch {
                continue
            }
        }

        plan := this.BuildRestorePlan(this.previewEntries, this.selectedHwnd, cancelled, filteredOrigZ)

        this._isActive := false
        this.activeShortcut := ""
        this.enteredByModifierClick := false
        this.previewEntries := []
        this.previewCycleOrder := []
        this.entryByHwnd := Map()
        this.selectedHwnd := 0
        this.prevForegroundHwnd := 0
        this.origZOrder := []
        this.lastInsideHwnds := Map()
        this.lastHoverX := -999999
        this.lastHoverY := -999999
        this.ops := 0

        if (opsRef) {
            if (opsRef.HasOwnProp("restore"))
                opsRef.restore(plan)
            if (plan.activateHwnd && opsRef.HasOwnProp("activate"))
                opsRef.activate(plan.activateHwnd)
            return
        }

        SWP_FLAGS := 0x0013 ; SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE
        ; 1. Restore opacity without corrupting UpdateLayeredWindow/color-key windows
        for a in plan.restoreAlpha {
            if (a.wasModified)
                this._RestoreEntryAlpha(a)
        }

        ; 2. Remove temporary HWND_TOPMOST from non-topmost windows
        for h in plan.removeTopMost {
            if (DllCall("user32\IsWindow", "ptr", h, "int"))
                DllCall("user32\SetWindowPos", "ptr", h, "ptr", -2, "int", 0, "int", 0, "int", 0, "int", 0, "uint", SWP_FLAGS) ; HWND_NOTOPMOST
        }

        ; 3. Restore original relative Z-order for non-selected windows
        SWP_RESTORE_FLAGS := SWP_FLAGS | 0x0200 ; SWP_NOOWNERZORDER
        lastValidAnchor := 0
        for p in plan.restorePlacements {
            if (!DllCall("user32\IsWindow", "ptr", p.hwnd, "int"))
                continue
            insertAfter := p.insertAfter
            if (insertAfter != 0) {
                anchorValid := false
                try {
                    if (DllCall("user32\IsWindow", "ptr", insertAfter, "int") && DllCall("user32\IsWindowVisible", "ptr", insertAfter, "int") && !(WinGetExStyle("ahk_id " insertAfter) & 0x8))
                        anchorValid := true
                }
                if (!anchorValid)
                    insertAfter := lastValidAnchor
            }
            DllCall("user32\SetWindowPos", "ptr", p.hwnd, "ptr", insertAfter, "int", 0, "int", 0, "int", 0, "int", 0, "uint", SWP_RESTORE_FLAGS)
            try {
                if (!(WinGetExStyle("ahk_id " p.hwnd) & 0x8))
                    lastValidAnchor := p.hwnd
            }
        }

        ; 4. Raise and activate the selected window
        if (plan.activateHwnd && DllCall("user32\IsWindow", "ptr", plan.activateHwnd, "int")) {
            DllCall("user32\SetWindowPos", "ptr", plan.activateHwnd, "ptr", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", SWP_FLAGS)
            Win32API.ForceActivateWindow(plan.activateHwnd)
            CrossWorkspaceAltTab.RecordActiveWindow(plan.activateHwnd)
        } else if (cancelled && prevFg && DllCall("user32\IsWindow", "ptr", prevFg, "int") && DllCall("user32\IsWindowVisible", "ptr", prevFg, "int")) {
            Win32API.ForceActivateWindow(prevFg)
        }

        PocketManager.ApplyLayerHierarchy()
    }

    ; ------------------------------------------------------------------
    ; Legacy click-based Peeker (kept for general.peeker.mode == "legacy")
    ; ------------------------------------------------------------------

    /**
     * If there is a maximized window on the current workspace, executes the legacy LayerPeeker algorithm.
     * Otherwise, brings forward the window on the layer below the current one under the cursor (or cycles).
     */
    static OnClick() {
        global wsWindows, currentWorkspaces, Rules

        monIdx := GetCurrentTargetMonitor()
        curWs  := currentWorkspaces[monIdx]

        ; Check if there is any maximized window on the current workspace of this monitor
        hasMaximized := false
        for hwnd in WinGetList() {
            if !hwnd || !WinExist("ahk_id " hwnd) || !DllCall("user32\IsWindowVisible", "ptr", hwnd) || IsWindowCloaked(hwnd)
                continue

            if this.IsTopLayerElement(hwnd)
                continue

            wClass := StrLower(WinGetClass("ahk_id " hwnd))
            if (Rules.systemClasses.Has(wClass) || wClass = "progman" || wClass = "workerw" || wClass = "shell_traywnd" || wClass = "shell_secondarytraywnd")
                continue

            if !IsMainWindow(hwnd)
                continue

            if wsWindows.Has(hwnd) {
                info := wsWindows[hwnd]
                if (info.mon != monIdx || info.ws != curWs || info.isOffscreen)
                    continue
            } else {
                if (GetWindowMonitor(hwnd) != monIdx)
                    continue
            }

            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x01000000) || (WinGetMinMax("ahk_id " hwnd) == 1) {
                hasMaximized := true
                break
            }
        }

        if (hasMaximized) {
            this.OnClickLegacy()
            return
        }

        CoordMode("Mouse", "Screen")
        MouseGetPos(&mX, &mY)

        ; Collect eligible floating windows under cursor and across current workspace in top-to-bottom Z-order
        windowsUnderCursor := []
        allEligibleWindows := []
        for hwnd in WinGetList() {
            if !this.IsEligibleFloating(hwnd, monIdx, curWs)
                continue

            allEligibleWindows.Push(hwnd)

            try {
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
                if (mX >= wx && mX < (wx + ww) && mY >= wy && mY < (wy + wh)) {
                    windowsUnderCursor.Push(hwnd)
                }
            }
        }

        targetHwnd := 0

        if (windowsUnderCursor.Length >= 2) {
            isContinuation := false
            if ((A_TickCount - this.lastPeekTime < 2000)
                && (Abs(mX - this.lastX) < 15 && Abs(mY - this.lastY) < 15)
                && (this.cycleHwnds.Length >= 2)
                && this.cycleMode == "cursor") {
                allValid := true
                for h in this.cycleHwnds {
                    if !WinExist("ahk_id " h) {
                        allValid := false
                        break
                    }
                    try {
                        WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " h)
                        if (mX < wx || mX >= (wx + ww) || mY < wy || mY >= (wy + wh)) {
                            allValid := false
                            break
                        }
                    } catch {
                        allValid := false
                        break
                    }
                }
                if (allValid)
                    isContinuation := true
            }

            if (isContinuation) {
                this.cycleIndex++
                if (this.cycleIndex > this.cycleHwnds.Length)
                    this.cycleIndex := 1
                targetHwnd := this.cycleHwnds[this.cycleIndex]
            } else {
                this.cycleMode := "cursor"
                this.cycleHwnds := windowsUnderCursor
                this.cycleIndex := 2
                targetHwnd := windowsUnderCursor[2]
            }
        } else if (allEligibleWindows.Length >= 2) {
            isContinuation := false
            if ((A_TickCount - this.lastPeekTime < 2000)
                && (this.cycleHwnds.Length >= 2)
                && this.cycleMode == "workspace") {
                allValid := true
                for h in this.cycleHwnds {
                    if !WinExist("ahk_id " h) {
                        allValid := false
                        break
                    }
                }
                if (allValid)
                    isContinuation := true
            }

            if (isContinuation) {
                this.cycleIndex++
                if (this.cycleIndex > this.cycleHwnds.Length)
                    this.cycleIndex := 1
                targetHwnd := this.cycleHwnds[this.cycleIndex]
            } else {
                topHwnd := (windowsUnderCursor.Length > 0) ? windowsUnderCursor[1] : allEligibleWindows[1]
                ordered := []
                for h in allEligibleWindows {
                    if (h != topHwnd)
                        ordered.Push(h)
                }
                ordered.Push(topHwnd)

                this.cycleMode := "workspace"
                this.cycleHwnds := ordered
                this.cycleIndex := 1
                targetHwnd := ordered[1]
            }
        } else {
            this.Reset()
            return
        }

        if (targetHwnd && WinExist("ahk_id " targetHwnd)) {
            this.lastPeekTime := A_TickCount
            this.lastX := mX
            this.lastY := mY

            if (WinGetExStyle("ahk_id " targetHwnd) & 0x8)
                WinSetAlwaysOnTop(false, "ahk_id " targetHwnd)

            DllCall("user32\SetWindowPos", "ptr", targetHwnd, "ptr", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
            ForceActivateWindow(targetHwnd)
            CrossWorkspaceAltTab.RecordActiveWindow(targetHwnd)
            PocketManager.ApplyLayerHierarchy()
        }
    }

    /**
     * Legacy implementation executed when a maximized window exists on the workspace.
     */
    static OnClickLegacy() {
        global wsWindows, currentWorkspaces, Rules

        CoordMode("Mouse", "Screen")
        MouseGetPos(&mX, &mY)

        monIdx := GetCurrentTargetMonitor()
        curWs  := currentWorkspaces[monIdx]

        fgHwnd := DllCall("GetForegroundWindow", "ptr")
        if (fgHwnd) {
            fgRoot := DllCall("GetAncestor", "ptr", fgHwnd, "uint", 2, "ptr")
            fgHwnd := fgRoot ? fgRoot : fgHwnd
        }

        windowsUnderCursor := []
        candidateFloating := []

        for hwnd in WinGetList() {
            if !WinExist("ahk_id " hwnd) || !DllCall("IsWindowVisible", "ptr", hwnd) || IsWindowCloaked(hwnd)
                continue

            wClass := StrLower(WinGetClass("ahk_id " hwnd))
            if (Rules.systemClasses.Has(wClass) || wClass = "progman" || wClass = "workerw" || wClass = "shell_traywnd")
                continue

            if (WinGetTitle("ahk_id " hwnd) == "")
                continue

            if !IsMainWindow(hwnd)
                continue

            if wsWindows.Has(hwnd) {
                info := wsWindows[hwnd]
                if (info.mon != monIdx || info.ws != curWs || info.isOffscreen)
                    continue
            } else {
                if (GetWindowMonitor(hwnd) != monIdx)
                    continue
            }

            if this.IsPinnedWindow(hwnd)
                continue

            isFloat := this.IsFloatingWindow(hwnd)
            if (isFloat)
                candidateFloating.Push(hwnd)

            try {
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
                if (mX >= wx && mX < (wx + ww) && mY >= wy && mY < (wy + wh)) {
                    windowsUnderCursor.Push({ hwnd: hwnd, isFloat: isFloat })
                }
            }
        }

        fgIsPinned := (fgHwnd && this.IsPinnedWindow(fgHwnd))

        ; Send foreground floating window to HWND_BOTTOM so underlying windows emerge
        fgIsFloating := (fgHwnd && this.IsFloatingWindow(fgHwnd) && !fgIsPinned)
        if (fgIsFloating) {
            this.SendToBottom(fgHwnd)
        }

        targetHwnd := 0

        if (windowsUnderCursor.Length > 0) {
            fgIdx := 0
            for idx, item in windowsUnderCursor {
                if (item.hwnd == fgHwnd) {
                    fgIdx := idx
                    break
                }
            }

            if (fgIsFloating) {
                if (fgIdx > 0 && fgIdx < windowsUnderCursor.Length) {
                    targetHwnd := windowsUnderCursor[fgIdx + 1].hwnd
                } else if (fgIdx == 0 && windowsUnderCursor[1].hwnd != fgHwnd) {
                    targetHwnd := windowsUnderCursor[1].hwnd
                } else if (windowsUnderCursor.Length > 1) {
                    targetHwnd := (windowsUnderCursor[1].hwnd != fgHwnd) ? windowsUnderCursor[1].hwnd : windowsUnderCursor[2].hwnd
                }
            } else {
                for item in windowsUnderCursor {
                    if (item.isFloat && item.hwnd != fgHwnd) {
                        targetHwnd := item.hwnd
                        break
                    }
                }
            }
        }

        ; Fallback: Cycle through all floating windows on the workspace
        if (!targetHwnd && candidateFloating.Length > 0) {
            fgIdx := 0
            for idx, h in candidateFloating {
                if (h == fgHwnd) {
                    fgIdx := idx
                    break
                }
            }
            if (fgIdx > 0 && fgIdx < candidateFloating.Length)
                targetHwnd := candidateFloating[fgIdx + 1]
            else
                targetHwnd := candidateFloating[1]
        }

        if (targetHwnd && WinExist("ahk_id " targetHwnd) && targetHwnd != fgHwnd) {
            ForceActivateWindow(targetHwnd)
            PocketManager.ApplyLayerHierarchy()
        } else if (!targetHwnd && fgIsFloating) {
            SafeDesktopFocus()
        }
    }

    /**
     * Sends the window to the bottom of the Z-order stack (HWND_BOTTOM = 1).
     * @param hwnd Target window handle.
     */
    static SendToBottom(hwnd) {
        try {
            if !hwnd || !WinExist("ahk_id " hwnd)
                return

            if (WinGetExStyle("ahk_id " hwnd) & 0x8)
                WinSetAlwaysOnTop(false, "ahk_id " hwnd)

            ; HWND_BOTTOM = 1, SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE = 0x0013
            DllCall("SetWindowPos", "ptr", hwnd, "ptr", 1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013)
        }
    }

    static IsFloatingWindow(hwnd) {
        global Rules
        try {
            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x20000000) || (style & 0x01000000) ; WS_MINIMIZE || WS_MAXIMIZE
                return false

            procName := StrLower(WinGetProcessName("ahk_id " hwnd))
            if Rules.ignoreProcesses.Has(procName)
                return false

            winClass := StrLower(WinGetClass("ahk_id " hwnd))
            if Rules.systemClasses.Has(winClass)
                return false

            if (WinGetTitle("ahk_id " hwnd) == "")
                return false

            if !IsMainWindow(hwnd)
                return false

            monIdx := GetWindowMonitor(hwnd)
            mL := 0, mT := 0, mR := 0, mB := 0
            if MonitorGet(monIdx, &mL, &mT, &mR, &mB) {
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
                if (wx <= mL && wy <= mT && (wx + ww) >= mR && (wy + wh) >= mB)
                    return false
            }

            return true
        } catch {
            return false
        }
    }

    static IsTopLayerElement(hwnd) {
        global osdGlobalGui
        try {
            if !hwnd || !WinExist("ahk_id " hwnd)
                return false

            if PocketManager.IsInPocket(hwnd) || PocketManager.IsBorderHwnd(hwnd) || PinnedBorderManager.IsBorderHwnd(hwnd)
                return true

            if this.IsPinnedWindow(hwnd)
                return true

            if (osdGlobalGui && hwnd == osdGlobalGui.Hwnd)
                return true

            if (CrossWorkspaceAltTab.guiObj && hwnd == CrossWorkspaceAltTab.guiObj.Hwnd)
                return true

            if (OverviewController.IsOverviewHwnd(hwnd))
                return true

            return false
        } catch {
            return false
        }
    }

    static IsPinnedWindow(hwnd) {
        global desktopStates, wsWindows
        try {
            if !hwnd || !WinExist("ahk_id " hwnd)
                return false

            if PocketManager.IsInPocket(hwnd) || PocketManager.IsBorderHwnd(hwnd) || PinnedBorderManager.IsBorderHwnd(hwnd)
                return true

            if (WinGetExStyle("ahk_id " hwnd) & 0x8) ; WS_EX_TOPMOST
                return true

            if wsWindows.Has(hwnd) {
                info := wsWindows[hwnd]
                stateKey := info.mon "_" info.ws
                if (desktopStates.Has(stateKey) && desktopStates[stateKey] && IsEligibleFloatingWindow(hwnd))
                    return true
            }
            return false
        } catch {
            return false
        }
    }

    static IsEligibleFloating(hwnd, monIdx, curWs) {
        global wsWindows, Rules
        try {
            if !hwnd || !WinExist("ahk_id " hwnd) || !DllCall("user32\IsWindowVisible", "ptr", hwnd) || IsWindowCloaked(hwnd)
                return false

            style := WinGetStyle("ahk_id " hwnd)
            if (style & 0x21000000) ; WS_MINIMIZE (0x20000000) || WS_MAXIMIZE (0x01000000)
                return false

            if (WinGetMinMax("ahk_id " hwnd) != 0)
                return false

            if this.IsTopLayerElement(hwnd)
                return false

            winClass := StrLower(WinGetClass("ahk_id " hwnd))
            if (Rules.systemClasses.Has(winClass) || winClass = "progman" || winClass = "workerw" || winClass = "shell_traywnd" || winClass = "shell_secondarytraywnd")
                return false

            procName := StrLower(WinGetProcessName("ahk_id " hwnd))
            if Rules.ignoreProcesses.Has(procName)
                return false

            if (WinGetTitle("ahk_id " hwnd) == "")
                return false

            if !IsMainWindow(hwnd)
                return false

            wMon := GetWindowMonitor(hwnd)
            mL := 0, mT := 0, mR := 0, mB := 0
            if MonitorGet(wMon, &mL, &mT, &mR, &mB) {
                WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
                if (wx <= mL && wy <= mT && (wx + ww) >= mR && (wy + wh) >= mB)
                    return false
            }

            if wsWindows.Has(hwnd) {
                info := wsWindows[hwnd]
                if (info.mon != monIdx || info.ws != curWs || info.isOffscreen)
                    return false
            } else {
                if (wMon != monIdx)
                    return false
            }

            return true
        } catch {
            return false
        }
    }
}

#HotIf LayerPeeker.IsActive()
*LButton::LayerPeeker.OnPreviewClick(true)
*WheelUp::LayerPeeker.OnPreviewWheel(-1)
*WheelDown::LayerPeeker.OnPreviewWheel(1)
*Escape::LayerPeeker.Cancel()
#HotIf LayerPeeker.HasSwallowedLButton()
*LButton Up::LayerPeeker.OnPreviewLButtonUp()
#HotIf
