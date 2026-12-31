#Requires AutoHotkey v2.0

class OverviewController {
    static isOpen := false
    static overlayGui := 0
    static webInstance := 0
    static currentMon := 1
    static instances := Map() ; monIdx -> { mon, gui, hwnd, web, bounds, visible, ready }
    static creatingMonitors := Map() ; monIdx -> true while WebView2 controller creation is in flight
    static pendingShowMon := 0
    static pendingHandoffMon := 0
    static _lifecycleEpoch := 0
    static _closeGen := 0
    static _openingCount := 0
    static _pendingShowTimerFn := 0
    static _pendingShowRetries := 0
    static dragSession := {
        active: false,
        dragId: 0,
        sourceMon: 0,
        hoverMon: 0,
        hwnds: [],
        sourceZone: "",
        title: "",
        icon: "",
        count: 0,
        lastCx: -999999,
        lastCy: -999999,
        waitingDrop: false,
        dropTick: 0
    }
    static nextDragId := 0
    static stateDirtyDuringDrag := false
    static _dragPollFn := 0
    static layoutEditMode := false
    static layoutEditReturnToSettings := false
    static layoutEditInitialPushPending := false
    static layoutEditSessionId := 0
    static layoutEditDrafts := Map()
    static _warmTimerFn := 0

    static GetMonitorsInfo() {
        monitors := []
        monCount := MonitorGetCount()
        primaryMon := 1
        try primaryMon := MonitorGetPrimary()
        Loop monCount {
            idx := A_Index
            mL := 0, mT := 0, mR := 0, mB := 0
            MonitorGet(idx, &mL, &mT, &mR, &mB)
            w := mR - mL
            h := mB - mT
            monitors.Push(Map(
                "index", idx,
                "width", w,
                "height", h,
                "isPrimary", (idx == primaryMon),
                "isPortrait", (h > w)
            ))
        }
        return monitors
    }

    static ResolveTargetMonitor(requestedMon, monCount) {
        safeCount := Max(1, Integer(monCount))
        return Min(safeCount, Max(1, Integer(requestedMon)))
    }

    static NormalizePointToBounds(x, y, bounds) {
        if !(bounds is Object)
            return { nx: 0.0, ny: 0.0 }
        w := bounds.HasOwnProp("w") ? bounds.w : 0
        h := bounds.HasOwnProp("h") ? bounds.h : 0
        bx := bounds.HasOwnProp("x") ? bounds.x : 0
        by := bounds.HasOwnProp("y") ? bounds.y : 0
        nx := (w > 0) ? ((x - bx) / w) : 0.0
        ny := (h > 0) ? ((y - by) / h) : 0.0
        nx := Min(1.0, Max(0.0, nx))
        ny := Min(1.0, Max(0.0, ny))
        return { nx: Round(nx, 6), ny: Round(ny, 6) }
    }

    static IsOverviewHwnd(hwnd) {
        if (!hwnd)
            return false
        if (this.overlayGui && this.overlayGui.Hwnd == hwnd)
            return true
        for _, inst in this.instances {
            if (inst && inst.hwnd == hwnd)
                return true
        }
        return false
    }

    static NeedsBoundsUpdate(cachedBounds, newBounds) {
        if !(cachedBounds is Object)
            return true
        return (cachedBounds.x != newBounds.x || cachedBounds.y != newBounds.y || cachedBounds.w != newBounds.w || cachedBounds.h != newBounds.h)
    }

    static _GetMonitorBounds(monIdx) {
        mL := 0, mT := 0, mR := 0, mB := 0
        if !MonitorGet(monIdx, &mL, &mT, &mR, &mB)
            MonitorGet(1, &mL, &mT, &mR, &mB)
        return { x: mL, y: mT, w: mR - mL, h: mB - mT }
    }

    static _GetMonitorAtPoint(x, y) => TryGetMonitorAtPoint(x, y)

    static _IsDragButtonDown() => GetKeyState("LButton", "P")

    static _ReadCursorPos(&cx, &cy) {
        pt := Buffer(8, 0)
        cx := 0
        cy := 0
        if DllCall("user32\GetCursorPos", "ptr", pt, "int") {
            cx := NumGet(pt, 0, "int")
            cy := NumGet(pt, 4, "int")
            return true
        }
        return false
    }

    static _ParseHwndList(data) {
        result := []
        if !(data is Map)
            return result
        if data.Has("hwnds") {
            val := data["hwnds"]
            if (val is Array) {
                for h in val {
                    if IsNumber(h)
                        result.Push(Integer(h))
                }
            } else if (val is Map) {
                for _, v in val {
                    if IsNumber(v)
                        result.Push(Integer(v))
                }
            } else if (val is String) {
                for part in StrSplit(val, [",", ";", " "]) {
                    trimmed := Trim(part)
                    if (trimmed != "" && IsNumber(trimmed))
                        result.Push(Integer(trimmed))
                }
            } else if IsNumber(val) {
                result.Push(Integer(val))
            }
        } else if (data.Has("hwnd") && IsNumber(data["hwnd"])) {
            result.Push(Integer(data["hwnd"]))
        }
        return result
    }

    static _RestoreBorders() {
        for h in PocketManager.pocketWindows {
            PocketManager.UpdateBorder(h)
        }
        PinnedBorderManager.OnOverviewChanged(false)
    }

    static _HideBorders() {
        for h in PocketManager.pocketWindows {
            if PocketManager.borderGuis.Has(h) {
                try PocketManager.borderGuis[h].Hide()
            }
        }
        PinnedBorderManager.OnOverviewChanged(true)
    }

    static _FlushPendingShow() {
        monIdx := this.pendingShowMon
        if (!monIdx)
            return
        if (this.creatingMonitors.Has(monIdx) || WebViewManager.IsCreating()) {
            this._pendingShowRetries += 1
            if (this._pendingShowRetries <= 25) {
                if (!this._pendingShowTimerFn)
                    this._pendingShowTimerFn := ObjBindMethod(this, "_FlushPendingShow")
                SetTimer(this._pendingShowTimerFn, -120)
            } else {
                this.pendingShowMon := 0
                this._pendingShowRetries := 0
            }
            return
        }
        this.pendingShowMon := 0
        this._pendingShowRetries := 0
        this._ShowMonitor(monIdx)
    }

    static _QueuePendingShow(monIdx, delayMs := -120) {
        this.pendingShowMon := monIdx
        if (!this._pendingShowTimerFn)
            this._pendingShowTimerFn := ObjBindMethod(this, "_FlushPendingShow")
        SetTimer(this._pendingShowTimerFn, delayMs)
    }

    static _GetOrCreateInstance(monIdx, bounds, showNow := true) {
        if (this.instances.Has(monIdx)) {
            existing := this.instances[monIdx]
            if (existing && existing.hwnd && existing.web && DllCall("user32\IsWindow", "ptr", existing.hwnd, "int"))
                return existing
            if (existing && existing.hwnd) {
                try WebViewManager.Destroy(existing.hwnd)
                try existing.gui.Destroy()
            }
            this.instances.Delete(monIdx)
        }

        ; Guard against re-entrant creation (e.g. _WarmOtherMonitors timer and _ShowMonitor
        ; overlapping while WebViewManager.Create pumps messages inside Promise.await).
        if (this.creatingMonitors.Has(monIdx)) {
            ErrorLogger.Record("OverviewController._GetOrCreateInstance skipped duplicate in-flight mon=" monIdx)
            return 0
        }
        if (WebViewManager.IsCreating()) {
            this._pendingShowRetries := 0
            this._QueuePendingShow(monIdx, -120)
            ErrorLogger.Record("OverviewController._GetOrCreateInstance deferred while WebViewManager creating mon=" monIdx)
            return 0
        }

        startEpoch := this._lifecycleEpoch
        this.creatingMonitors[monIdx] := true
        ovGui := 0
        webInst := 0
        createdInst := 0
        try {
            ovGui := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale")
            ovGui.BackColor := "000000"

            ; Extend DWM frame into client area to enable WebView2 background transparency
            try {
                ovHwnd := ovGui.Hwnd
                margins := Buffer(16, 0)
                NumPut('int', -1, 'int', -1, 'int', -1, 'int', -1, margins)
                DllCall('dwmapi\DwmExtendFrameIntoClientArea', 'ptr', ovHwnd, 'ptr', margins)
            }

            ; Position the HWND on the target monitor at its exact pixel bounds BEFORE
            ; creating WebView2 so the controller initializes directly at that monitor's DPI.
            showOpts := showNow
                ? ("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
                : ("NoActivate Hide x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
            ovGui.Show(showOpts)

            inst := {
                mon: monIdx,
                gui: ovGui,
                hwnd: ovGui.Hwnd,
                web: 0,
                bounds: { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h },
                visible: !!showNow,
                ready: false
            }

            ovGui.OnEvent("Size", (guiObj, minMax, newW, newH) => (inst.web ? WebViewManager.Resize(inst.web, newW, newH) : 0))

            htmlFile := A_ScriptDir "\web\overview.html"
            webInst := WebViewManager.Create(
                ovGui.Hwnd,
                htmlFile,
                (data) => this.OnIPCMessage(data, monIdx),
                false,
                true
            )

            if (!webInst) {
                ErrorLogger.Record("OverviewController._GetOrCreateInstance failed mon=" monIdx " hwnd=" ovGui.Hwnd)
                try WebViewManager.Destroy(ovGui.Hwnd)
                try ovGui.Destroy()
                ovGui := 0
                return 0
            }

            ; If Shutdown() ran while WebViewManager.Create was awaiting, discard the new instance
            ; instead of caching it after teardown.
            if (startEpoch != this._lifecycleEpoch) {
                ErrorLogger.Record("OverviewController._GetOrCreateInstance discarded stale instance after Shutdown mon=" monIdx)
                try WebViewManager.Destroy(ovGui.Hwnd)
                try ovGui.Destroy()
                ovGui := 0
                return 0
            }

            inst.web := webInst
            this.instances[monIdx] := inst
            createdInst := inst
            ovGui := 0
            return inst
        } catch as err {
            ErrorLogger.Record("OverviewController._GetOrCreateInstance exception mon=" monIdx ": " err.Message)
            if (ovGui) {
                try WebViewManager.Destroy(ovGui.Hwnd)
                try ovGui.Destroy()
            }
            if (this.instances.Has(monIdx))
                this.instances.Delete(monIdx)
            return 0
        } finally {
            if (this.creatingMonitors.Has(monIdx))
                this.creatingMonitors.Delete(monIdx)
            if (createdInst && startEpoch == this._lifecycleEpoch && this.pendingShowMon == monIdx) {
                if (!this._pendingShowTimerFn)
                    this._pendingShowTimerFn := ObjBindMethod(this, "_FlushPendingShow")
                SetTimer(this._pendingShowTimerFn, -1)
            } else if (!createdInst) {
                if (this.pendingShowMon == monIdx && !WebViewManager.IsCreating())
                    this.pendingShowMon := 0
                if (this.pendingHandoffMon == monIdx) {
                    this.pendingHandoffMon := 0
                    ; If warming failed while a drag handoff was deferred on this monitor,
                    ; record hoverMon so subsequent _DragPollTick runs do not retry immediately.
                    if (this.dragSession.active && startEpoch == this._lifecycleEpoch) {
                        cx := 0, cy := 0
                        this._ReadCursorPos(&cx, &cy)
                        if (this._GetMonitorAtPoint(cx, cy) == monIdx)
                            this.dragSession.hoverMon := monIdx
                    }
                }
            }
        }
    }

    static _WarmInstance(monIdx) {
        safeMon := this.ResolveTargetMonitor(monIdx, MonitorGetCount())
        bounds := this._GetMonitorBounds(safeMon)
        return this._GetOrCreateInstance(safeMon, bounds, false)
    }

    static _WarmOtherMonitors() {
        if (!this.isOpen || this.dragSession.active)
            return
        if (WebViewManager.IsCreating()) {
            this._ScheduleWarmOtherMonitors(200)
            return
        }
        monCount := MonitorGetCount()
        if (monCount <= 1)
            return
        Loop monCount {
            if (A_Index == this.currentMon)
                continue
            if (!this.instances.Has(A_Index) && !this.creatingMonitors.Has(A_Index)) {
                this._WarmInstance(A_Index)
                if (WebViewManager.IsCreating()) {
                    this._ScheduleWarmOtherMonitors(200)
                    return
                }
            }
        }
    }

    static _ScheduleWarmOtherMonitors(delayMs := 80) {
        if (MonitorGetCount() <= 1)
            return
        if (!this._warmTimerFn)
            this._warmTimerFn := ObjBindMethod(this, "_WarmOtherMonitors")
        SetTimer(this._warmTimerFn, -Abs(delayMs))
    }

    static _HideInstance(inst) {
        if (!inst || !inst.hwnd)
            return
        try {
            HotIfWinActive("ahk_id " inst.hwnd)
            try Hotkey("Escape", "Off")
        } catch {
        } finally {
            try HotIfWinActive()
        }
        try inst.gui.Hide()
        inst.visible := false
    }

    static _ActivateOverviewMonitor(monIdx) {
        if (!this.instances.Has(monIdx))
            return false
        targetInst := this.instances[monIdx]
        if (!targetInst || !targetInst.hwnd || !DllCall("user32\IsWindow", "ptr", targetInst.hwnd, "int"))
            return false

        for m, other in this.instances {
            if (m != monIdx)
                this._HideInstance(other)
        }

        this.currentMon := monIdx
        this.overlayGui := targetInst.gui
        this.webInstance := targetInst.web
        targetInst.visible := true

        try DllCall("user32\SetForegroundWindow", "ptr", targetInst.hwnd)
        try {
            HotIfWinActive("ahk_id " targetInst.hwnd)
            try Hotkey("Escape", (*) => (OverviewController.layoutEditMode ? OverviewController.CancelLayoutEditor() : OverviewController.Close()), "On")
        } catch {
        } finally {
            try HotIfWinActive()
        }
        this.EnsureTopmost()
        return true
    }

    static _ShowMonitor(monIdx) {
        safeMon := this.ResolveTargetMonitor(monIdx, MonitorGetCount())
        bounds := this._GetMonitorBounds(safeMon)

        if (this.creatingMonitors.Has(safeMon)) {
            ; Remember the show request so _GetOrCreateInstance's completion displays this monitor
            ; instead of silently dropping the user's request during background warming.
            this.pendingShowMon := safeMon
            ErrorLogger.Record("OverviewController._ShowMonitor queued pendingShowMon=" safeMon)
            return true
        }
        if (WebViewManager.IsCreating() && !this.instances.Has(safeMon)) {
            this._pendingShowRetries := 0
            this._QueuePendingShow(safeMon, -120)
            ErrorLogger.Record("OverviewController._ShowMonitor queued pendingShowMon=" safeMon " (WebViewManager creating)")
            return true
        }

        ; A fresh explicit show request supersedes any previously queued monitor.
        this.pendingShowMon := 0

        startEpoch := this._lifecycleEpoch
        startCloseGen := this._closeGen
        hadCached := this.instances.Has(safeMon)
        this._openingCount += 1
        inst := 0
        try {
            inst := this._GetOrCreateInstance(safeMon, bounds, false)
        } finally {
            this._openingCount := Max(0, this._openingCount - 1)
        }

        if (!inst) {
            if (this.pendingShowMon == safeMon)
                return true
            if (!this.creatingMonitors.Has(safeMon)) {
                hasVisibleOther := false
                for _, other in this.instances {
                    if (other && other.HasOwnProp("visible") && other.visible && other.hwnd && DllCall("user32\IsWindow", "ptr", other.hwnd, "int")) {
                        hasVisibleOther := true
                        break
                    }
                }
                if (!hasVisibleOther) {
                    this.isOpen := false
                    this.overlayGui := 0
                    this.webInstance := 0
                    this._RestoreBorders()
                }
            }
            return false
        }

        ; If Close() or Shutdown() fired while WebView2 was being created (including during
        ; the very first Open() before isOpen became true), keep the instance hidden.
        if (startEpoch != this._lifecycleEpoch || startCloseGen != this._closeGen) {
            this._HideInstance(inst)
            return false
        }

        ; Hide any other visible monitor instance only after the target instance is ready.
        for m, other in this.instances {
            if (m != safeMon)
                this._HideInstance(other)
        }

        this.currentMon := safeMon
        this.overlayGui := inst.gui
        this.webInstance := inst.web
        this.isOpen := true

        if (hadCached && this.NeedsBoundsUpdate(inst.bounds, bounds)) {
            inst.gui.Show("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
            WebViewManager.Resize(inst.web, bounds.w, bounds.h)
            inst.bounds := { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h }
        } else {
            inst.gui.Show("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
        }
        inst.visible := true

        DllCall("user32\SetForegroundWindow", "ptr", inst.hwnd)

        try {
            HotIfWinActive("ahk_id " inst.hwnd)
            Hotkey("Escape", (*) => (OverviewController.layoutEditMode ? OverviewController.CancelLayoutEditor() : OverviewController.Close()), "On")
        } finally {
            HotIfWinActive()
        }

        ; Hide physical pocket and pinned borders so they do not show above or interfere with Overview
        this._HideBorders()

        this.PushStateToWeb(safeMon)
        this._ScheduleWarmOtherMonitors()
        return true
    }

    static _ShowForHandoff(targetMon) {
        safeMon := this.ResolveTargetMonitor(targetMon, MonitorGetCount())
        bounds := this._GetMonitorBounds(safeMon)

        if (this.creatingMonitors.Has(safeMon) || (WebViewManager.IsCreating() && !this.instances.Has(safeMon))) {
            if (this.pendingHandoffMon != safeMon)
                ErrorLogger.Record("OverviewController._ShowForHandoff deferred while creating mon=" safeMon)
            this.pendingHandoffMon := safeMon
            return false
        }

        inst := this._GetOrCreateInstance(safeMon, bounds, false)
        if (!inst) {
            if (!this.creatingMonitors.Has(safeMon) && this.pendingHandoffMon == safeMon)
                this.pendingHandoffMon := 0
            return false
        }

        if (this.pendingHandoffMon == safeMon)
            this.pendingHandoffMon := 0

        if (!this.dragSession.active || !this.isOpen) {
            this._HideInstance(inst)
            return false
        }

        if (this.NeedsBoundsUpdate(inst.bounds, bounds)) {
            inst.gui.Show("NoActivate x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
            WebViewManager.Resize(inst.web, bounds.w, bounds.h)
            inst.bounds := { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h }
        } else {
            inst.gui.Show("NoActivate x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
        }
        inst.visible := true
        this.EnsureTopmost()

        if (inst.HasOwnProp("ready") && inst.ready) {
            this.PushStateToWeb(safeMon, true)
            this._SendDragSync(safeMon)
        }
        return true
    }

    static _StopDragTimer() {
        if (this._dragPollFn) {
            try SetTimer(this._dragPollFn, 0)
        }
    }

    static _SendDragSync(monIdx, cx := "", cy := "") {
        if (!this.dragSession.active || !this.instances.Has(monIdx))
            return
        inst := this.instances[monIdx]
        if (!inst || !inst.web || !(inst.HasOwnProp("ready") && inst.ready))
            return
        if (cx == "" || cy == "")
            this._ReadCursorPos(&cx, &cy)
        norm := this.NormalizePointToBounds(cx, cy, inst.bounds)
        WebViewManager.Send(inst.web, Map(
            "type", "DRAG_SYNC",
            "dragId", this.dragSession.dragId,
            "active", true,
            "hwnds", this.dragSession.hwnds,
            "sourceMon", this.dragSession.sourceMon,
            "sourceZone", this.dragSession.sourceZone,
            "title", this.dragSession.title,
            "icon", this.dragSession.icon,
            "count", this.dragSession.count,
            "nx", norm.nx,
            "ny", norm.ny
        ))
    }

    static _SendDragClear(monIdx, dragId := 0) {
        if (!this.instances.Has(monIdx))
            return
        inst := this.instances[monIdx]
        if (!inst || !inst.web)
            return
        idToSend := dragId ? dragId : this.dragSession.dragId
        WebViewManager.Send(inst.web, Map(
            "type", "DRAG_CLEAR",
            "dragId", idToSend
        ))
    }

    static _FinishDragWithoutRestore() {
        this._StopDragTimer()
        dragId := this.dragSession.dragId
        this.dragSession.active := false
        this.dragSession.waitingDrop := false
        this.pendingHandoffMon := 0
        this.stateDirtyDuringDrag := false
        for m, inst in this.instances {
            if (inst && inst.HasOwnProp("visible") && inst.visible && inst.web)
                this._SendDragClear(m, dragId)
        }
    }

    static _CancelWindowDrag() {
        this._StopDragTimer()
        dragId := this.dragSession.dragId
        srcMon := this.dragSession.sourceMon
        wasDirty := this.stateDirtyDuringDrag
        this.dragSession.active := false
        this.dragSession.waitingDrop := false
        this.pendingHandoffMon := 0
        this.stateDirtyDuringDrag := false

        for m, inst in this.instances {
            if (inst && inst.HasOwnProp("visible") && inst.visible && inst.web)
                this._SendDragClear(m, dragId)
            if (srcMon > 0 && m != srcMon)
                this._HideInstance(inst)
        }

        if (this.isOpen && srcMon > 0 && this.instances.Has(srcMon)) {
            this._ActivateOverviewMonitor(srcMon)
            if (wasDirty)
                this.PushStateToWeb(srcMon, true)
        }
    }

    static _DragPollTick() {
        if (!this.dragSession.active) {
            this._StopDragTimer()
            return
        }

        if GetKeyState("Escape", "P") {
            this._CancelWindowDrag()
            return
        }

        if !this._IsDragButtonDown() {
            if (!this.dragSession.waitingDrop) {
                this.dragSession.waitingDrop := true
                this.dragSession.dropTick := A_TickCount
                dropMon := this.dragSession.hoverMon
                if (this.instances.Has(dropMon) && this.instances[dropMon].HasOwnProp("ready") && this.instances[dropMon].ready && this.instances[dropMon].web) {
                    cx := 0, cy := 0
                    this._ReadCursorPos(&cx, &cy)
                    norm := this.NormalizePointToBounds(cx, cy, this.instances[dropMon].bounds)
                    WebViewManager.Send(this.instances[dropMon].web, Map(
                        "type", "DRAG_DROP",
                        "dragId", this.dragSession.dragId,
                        "nx", norm.nx,
                        "ny", norm.ny
                    ))
                } else {
                    this._CancelWindowDrag()
                }
            } else if ((A_TickCount - this.dragSession.dropTick) > 450) {
                this._CancelWindowDrag()
            }
            return
        }

        cx := 0, cy := 0
        this._ReadCursorPos(&cx, &cy)
        m := this._GetMonitorAtPoint(cx, cy)
        if (m > 0 && m != this.dragSession.hoverMon) {
            if (this.creatingMonitors.Has(m) || (WebViewManager.IsCreating() && !this.instances.Has(m))) {
                this._ShowForHandoff(m)
                return
            }

            oldHoverMon := this.dragSession.hoverMon
            this._SendDragClear(oldHoverMon)
            if (oldHoverMon != this.dragSession.sourceMon && this.instances.Has(oldHoverMon))
                this._HideInstance(this.instances[oldHoverMon])

            this.dragSession.lastCx := cx
            this.dragSession.lastCy := cy

            if (m != this.dragSession.sourceMon) {
                if (this._ShowForHandoff(m)) {
                    this.dragSession.hoverMon := m
                } else if (this.pendingHandoffMon != m) {
                    ; Failed (not deferred): record hoverMon so we do not retry an 8s timeout every tick.
                    this.dragSession.hoverMon := m
                }
            } else {
                this.pendingHandoffMon := 0
                this.dragSession.hoverMon := m
                this._SendDragSync(this.dragSession.sourceMon, cx, cy)
            }
            return
        }

        if (cx != this.dragSession.lastCx || cy != this.dragSession.lastCy) {
            this.dragSession.lastCx := cx
            this.dragSession.lastCy := cy
            hoverMon := this.dragSession.hoverMon
            if (this.instances.Has(hoverMon) && this.instances[hoverMon].HasOwnProp("ready") && this.instances[hoverMon].ready)
                this._SendDragSync(hoverMon, cx, cy)
        }
    }

    static Toggle() {
        if (this.layoutEditMode) {
            this.CancelLayoutEditor()
            return
        }
        if (this.isOpen || this._openingCount > 0)
            this.Close()
        else
            this.Open()
    }

    static Open() {
        if (this.isOpen || this._openingCount > 0)
            return

        if (LayerPeeker.IsActive())
            LayerPeeker.Cancel()
        RadialMenu.Cancel()
        WheelSwitcher.Cancel()

        monIdx := GetCurrentTargetMonitor()
        this._ShowMonitor(monIdx)
    }

    static OpenLayoutEditor(mon := 0, keepDrafts := false) {
        if (LayerPeeker.IsActive())
            LayerPeeker.Cancel()
        RadialMenu.Cancel()
        WheelSwitcher.Cancel()
        if (this.dragSession.active)
            this._FinishDragWithoutRestore()

        if (!keepDrafts)
            this.layoutEditDrafts := Map()

        this.layoutEditMode := true
        this.layoutEditReturnToSettings := true
        this.layoutEditInitialPushPending := true
        this.layoutEditSessionId += 1

        targetMon := (mon > 0) ? mon : (this.currentMon ? this.currentMon : GetCurrentTargetMonitor())
        if (!this._ShowMonitor(targetMon)) {
            this.layoutEditMode := false
            this.layoutEditReturnToSettings := false
            this.layoutEditInitialPushPending := false
            if (!keepDrafts)
                this.layoutEditDrafts := Map()
            return false
        }
        return true
    }

    static CancelLayoutEditor() {
        shouldReturn := this.layoutEditReturnToSettings
        this.layoutEditMode := false
        this.layoutEditReturnToSettings := false
        this.layoutEditInitialPushPending := false
        this.layoutEditDrafts := Map()
        this.Close()
        if (shouldReturn)
            SetTimer(() => OpenSettingsWindow(), -50)
    }

    static EnsureTopmost() {
        if (!this.isOpen)
            return
        for _, inst in this.instances {
            if (inst && inst.HasOwnProp("visible") && inst.visible && inst.hwnd && DllCall("user32\IsWindow", "ptr", inst.hwnd, "int")) {
                DllCall("user32\SetWindowPos", "ptr", inst.hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013) ; SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
            }
        }
    }

    static Close() {
        this._closeGen += 1
        this.layoutEditMode := false
        this.layoutEditReturnToSettings := false
        this.layoutEditInitialPushPending := false
        this.layoutEditDrafts := Map()
        this.pendingShowMon := 0
        this._pendingShowRetries := 0
        this.pendingHandoffMon := 0
        if (this._pendingShowTimerFn) {
            try SetTimer(this._pendingShowTimerFn, 0)
        }
        if (this.dragSession.active)
            this._FinishDragWithoutRestore()
        if (!this.isOpen)
            return
        this.isOpen := false
        for _, inst in this.instances {
            this._HideInstance(inst)
        }
        if (this.overlayGui && !this.IsOverviewHwnd(this.overlayGui.Hwnd)) {
            try this.overlayGui.Hide()
        }

        this._RestoreBorders()
    }

    static Shutdown() {
        this._lifecycleEpoch += 1
        this.pendingShowMon := 0
        this.pendingHandoffMon := 0
        if (this._pendingShowTimerFn) {
            try SetTimer(this._pendingShowTimerFn, 0)
        }
        if (this._warmTimerFn) {
            try SetTimer(this._warmTimerFn, 0)
        }
        this.Close()
        for _, inst in this.instances {
            if (inst && inst.hwnd) {
                try WebViewManager.Destroy(inst.hwnd)
                try inst.gui.Destroy()
            }
        }
        this.instances := Map()
        this.creatingMonitors := Map()
        this.layoutEditDrafts := Map()
        this.pendingShowMon := 0
        this._pendingShowRetries := 0
        this.pendingHandoffMon := 0
        this.overlayGui := 0
        this.webInstance := 0
    }

    static MoveToMonitor(monIdx) {
        if (!this.isOpen)
            return
        if (this.dragSession.active)
            this._FinishDragWithoutRestore()
        safeMon := this.ResolveTargetMonitor(monIdx, MonitorGetCount())
        if (safeMon == this.currentMon && this.instances.Has(safeMon)) {
            inst := this.instances[safeMon]
            DllCall("user32\SetForegroundWindow", "ptr", inst.hwnd)
            this.PushStateToWeb(safeMon)
            return
        }
        this._ShowMonitor(safeMon)
    }

    static PushStateToWeb(monIdx := 0, force := false) {
        global maxWorkspacesPerMon, currentWorkspaces, wsWindows
        if (this.dragSession.active && !force) {
            this.stateDirtyDuringDrag := true
            return
        }
        if (this.layoutEditMode && !force && !this.layoutEditInitialPushPending) {
            return
        }
        if (!monIdx)
            monIdx := this.currentMon ? this.currentMon : GetCurrentTargetMonitor()

        inst := this.instances.Has(monIdx) ? this.instances[monIdx] : 0
        targetWeb := (inst && inst.web) ? inst.web : (monIdx == this.currentMon ? this.webInstance : 0)
        if (!targetWeb)
            return

        if (this.layoutEditMode && this.layoutEditInitialPushPending && inst && inst.HasOwnProp("ready") && inst.ready)
            this.layoutEditInitialPushPending := false

        curWs := currentWorkspaces.Has(monIdx) ? currentWorkspaces[monIdx] : 1
        totalWs := maxWorkspacesPerMon.Has(monIdx) ? maxWorkspacesPerMon[monIdx] : 8

        workspacesArr := []
        Loop totalWs {
            wsNum := A_Index
            appCards := []

            for hwnd in WorkspaceOrder.GetOrderedHwnds(monIdx, wsNum, wsWindows) {
                info := wsWindows[hwnd]
                title := WinGetTitle("ahk_id " hwnd)
                if (title == "")
                    title := WinGetProcessName("ahk_id " hwnd)

                iconB64 := ""
                try iconB64 := CaptureEngine.GetWindowIconBase64(hwnd)

                isFloating := (info.HasProp("isFloating") && info.isFloating)

                appCards.Push(Map(
                    "hwnd", hwnd,
                    "title", title,
                    "icon", iconB64,
                    "hasPreview", false,
                    "isFloating", isFloating
                ))
            }

            workspacesArr.Push(Map(
                "id", wsNum,
                "name", "Desktop " wsNum,
                "apps", appCards
            ))
        }

        pocketApps := PocketManager.GetOverviewData()

        animEnabled := !!ConfigManager.Get("appearance.animationsEnabled", true)
        animDuration := ConfigManager.Get("appearance.animationDurationMs", 200)
        appColors := ConfigManager.Get("appearance.colors", Map())
        rawOverview := ConfigManager.Get("appearance.overview", Map())
        appOverview := (rawOverview is Map) ? rawOverview.Clone() : Map()
        if (appOverview.Has("layoutByMonitor"))
            appOverview.Delete("layoutByMonitor")
        if (!appOverview.Has("design"))
            appOverview["design"] := "default"
        if (!appOverview.Has("cornerRadius"))
            appOverview["cornerRadius"] := 12
        if (!appOverview.Has("backgroundColor"))
            appOverview["backgroundColor"] := "#000000"
        if (!appOverview.Has("backgroundOpacity"))
            appOverview["backgroundOpacity"] := 50
        baseLayout := ConfigManager.GetOverviewLayoutForMonitor(monIdx, rawOverview)
        if (this.layoutEditMode && this.layoutEditDrafts.Has(monIdx))
            normLayout := ConfigManager.NormalizeOverviewLayout(this.layoutEditDrafts[monIdx], baseLayout)
        else
            normLayout := baseLayout
        for lk, lv in normLayout
            appOverview[lk] := lv
        appLang := ConfigManager.Get("language", "en")

        payload := Map(
            "action", "INIT_STATE",
            "monitorIndex", monIdx,
            "monitors", this.GetMonitorsInfo(),
            "currentWs", curWs,
            "workspaces", workspacesArr,
            "pocketApps", pocketApps,
            "pocketEnabled", PocketManager.IsEnabled() ? 1 : 0,
            "animationsEnabled", animEnabled ? 1 : 0,
            "animDuration", animDuration,
            "colors", appColors,
            "overview", appOverview,
            "layoutEditMode", this.layoutEditMode ? 1 : 0,
            "layoutEditSessionId", this.layoutEditMode ? this.layoutEditSessionId : 0,
            "language", appLang
        )
        WebViewManager.Send(targetWeb, payload)
    }

    static OnIPCMessage(data, sourceMon := 0) {
        global currentWorkspaces, maxWorkspacesPerMon, wsWindows
        if !(data is Map) || !data.Has("action")
            return

        action := data["action"]
        monIdx := (sourceMon > 0) ? sourceMon : (this.currentMon ? this.currentMon : GetCurrentTargetMonitor())
        inst := this.instances.Has(monIdx) ? this.instances[monIdx] : 0
        targetWeb := (inst && inst.web) ? inst.web : this.webInstance

        if (action == "DOM_READY") {
            if (inst)
                inst.ready := true
            if (this.dragSession.active && this.dragSession.hoverMon == monIdx) {
                this.PushStateToWeb(monIdx, true)
                this._SendDragSync(monIdx)
            } else if (this.layoutEditMode) {
                this.layoutEditInitialPushPending := false
                this.PushStateToWeb(monIdx, true)
            } else {
                this.PushStateToWeb(monIdx)
            }
            return
        }

        if (this.layoutEditMode) {
            if (action == "SWITCH_LAYOUT_MONITOR") {
                targetMon := (data.Has("monitor") && IsNumber(data["monitor"])) ? Integer(data["monitor"]) : 0
                safeTarget := this.ResolveTargetMonitor(targetMon, MonitorGetCount())
                baseLayout := ConfigManager.GetOverviewLayoutForMonitor(monIdx)
                draftRaw := (data.Has("draft") && data["draft"] is Map) ? data["draft"] : data
                this.layoutEditDrafts[monIdx] := ConfigManager.NormalizeOverviewLayout(draftRaw, baseLayout)
                if (safeTarget != monIdx) {
                    SetTimer(() => this.OpenLayoutEditor(safeTarget, true), -10)
                }
            } else if (action == "SAVE_OVERVIEW_LAYOUT") {
                baseLayout := ConfigManager.GetOverviewLayoutForMonitor(monIdx)
                draftRaw := (data.Has("draft") && data["draft"] is Map) ? data["draft"] : data
                this.layoutEditDrafts[monIdx] := ConfigManager.NormalizeOverviewLayout(draftRaw, baseLayout)
                ConfigManager.SetOverviewLayoutsByMonitor(this.layoutEditDrafts)
                this.CancelLayoutEditor()
            } else if (action == "CANCEL_OVERVIEW_LAYOUT" || action == "CLOSE_OVERVIEW") {
                this.CancelLayoutEditor()
            }
            return
        }

        if (action == "SET_OVERVIEW_WIDTH") {
            if (data.Has("containerWidthPercent")) {
                existingLayout := ConfigManager.GetOverviewLayoutForMonitor(monIdx)
                normWidth := ConfigManager.NormalizeOverviewLayout(Map("containerWidthPercent", data["containerWidthPercent"]), existingLayout)
                existingLayout["containerWidthPercent"] := normWidth["containerWidthPercent"]
                ConfigManager.SetOverviewLayoutForMonitor(monIdx, existingLayout)
            }
        }
        else if (action == "WINDOW_DRAG_START") {
            if (!this.isOpen)
                return
            hwnds := this._ParseHwndList(data)
            if (hwnds.Length == 0)
                return
            if (this.dragSession.active)
                this._CancelWindowDrag()

            this.nextDragId += 1
            this.stateDirtyDuringDrag := false
            srcZone := data.Has("sourceZone") ? String(data["sourceZone"]) : "workspace"
            dTitle := data.Has("title") ? String(data["title"]) : ""
            dIcon := data.Has("icon") ? String(data["icon"]) : ""
            dCount := (data.Has("count") && IsNumber(data["count"])) ? Integer(data["count"]) : hwnds.Length

            cx := 0, cy := 0
            this._ReadCursorPos(&cx, &cy)

            this.dragSession := {
                active: true,
                dragId: this.nextDragId,
                sourceMon: monIdx,
                hoverMon: monIdx,
                hwnds: hwnds,
                sourceZone: srcZone,
                title: dTitle,
                icon: dIcon,
                count: dCount,
                lastCx: cx,
                lastCy: cy,
                waitingDrop: false,
                dropTick: 0
            }

            if (!this._dragPollFn)
                this._dragPollFn := ObjBindMethod(this, "_DragPollTick")
            SetTimer(this._dragPollFn, 16)

            this._SendDragSync(monIdx, cx, cy)
        }
        else if (action == "WINDOW_DRAG_DROP") {
            msgDragId := (data.Has("dragId") && IsNumber(data["dragId"])) ? Integer(data["dragId"]) : 0
            if (!this.dragSession.active || msgDragId != this.dragSession.dragId)
                return

            this._StopDragTimer()
            srcMon := this.dragSession.sourceMon
            hwnds := this.dragSession.hwnds
            dragId := this.dragSession.dragId
            this.dragSession.active := false
            this.dragSession.waitingDrop := false
            this.stateDirtyDuringDrag := false

            this._SendDragClear(srcMon, dragId)
            if (monIdx != srcMon)
                this._SendDragClear(monIdx, dragId)

            zone := data.Has("zone") ? String(data["zone"]) : "none"
            targetWs := (data.Has("targetWs") && IsNumber(data["targetWs"])) ? Integer(data["targetWs"]) : 0
            beforeHwnd := (data.Has("beforeHwnd") && IsNumber(data["beforeHwnd"])) ? Integer(data["beforeHwnd"]) : 0

            if (zone == "workspace" && targetWs >= 1) {
                RehomeWindowsToDesktop(hwnds, monIdx, targetWs, beforeHwnd)
                if (monIdx != srcMon)
                    this._ActivateOverviewMonitor(monIdx)
                else
                    this.EnsureTopmost()
                this.PushStateToWeb(monIdx, true)
            } else if (zone == "pocket") {
                if (PocketManager.IsEnabled()) {
                    for h in hwnds
                        PocketManager.AddWindow(h)
                }
                if (monIdx != srcMon)
                    this._ActivateOverviewMonitor(monIdx)
                else
                    this.EnsureTopmost()
                this.PushStateToWeb(this.currentMon, true)
            } else {
                for m, other in this.instances {
                    if (m != srcMon)
                        this._HideInstance(other)
                }
                this._ActivateOverviewMonitor(srcMon)
                this.PushStateToWeb(srcMon, true)
            }
        }
        else if (action == "GET_PREVIEW") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd) {
                previewB64 := ""
                try previewB64 := CaptureEngine.CaptureWindowBase64(hwnd)
                if (previewB64 != "" && targetWeb) {
                    WebViewManager.Send(targetWeb, Map(
                        "action", "PREVIEW_RESULT",
                        "hwnd", hwnd,
                        "preview", previewB64
                    ))
                }
            }
        }
        else if (action == "SWITCH_WORKSPACE") {
            targetWs := Integer(data["targetWs"])
            SwitchWorkspace(monIdx, targetWs, 0, true)
        }
        else if (action == "SWITCH_TO_WINDOW") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd) {
                if PocketManager.IsInPocket(hwnd) {
                    this.Close()
                    PocketManager.ActivatePocketWindow(hwnd)
                } else if wsWindows.Has(hwnd) {
                    info := wsWindows[hwnd]
                    SwitchWorkspace(info.mon, info.ws, hwnd, true)
                } else {
                    ActivateAndCloseOverview(hwnd)
                }
            } else {
                this.Close()
            }
        }
        else if (action == "REMOVE_FROM_POCKET") {
            if (!PocketManager.IsEnabled())
                return
            hwnd := Integer(data["hwnd"])
            PocketManager.RemoveWindow(hwnd)
        }
        else if (action == "ADD_TO_POCKET") {
            if (!PocketManager.IsEnabled())
                return
            hwndsToAdd := this._ParseHwndList(data)
            for hwnd in hwndsToAdd {
                PocketManager.AddWindow(hwnd)
            }
            ; Asynchronously dispatch state to prevent UI deadlock inside IPC callback
            SetTimer(() => this.PushStateToWeb(monIdx), -50)
        }
        else if (action == "CLOSE_WINDOW_AHK") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd) {
                PocketManager.RemoveWindow(hwnd)
                PostMessage(0x0010, 0, 0,, "ahk_id " hwnd) ; WM_CLOSE
            }
            SetTimer(() => this.PushStateToWeb(monIdx), -100)
        }
        else if (action == "MAXIMIZE_WINDOW_AHK") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd) {
                this.Close()
                if (WinGetMinMax("ahk_id " hwnd) == 1)
                    DllCall("ShowWindowAsync", "ptr", hwnd, "int", 9) ; SW_RESTORE
                else
                    DllCall("ShowWindowAsync", "ptr", hwnd, "int", 3) ; SW_MAXIMIZE
                ForceActivateWindow(hwnd)
            }
        }
        else if (action == "MINIMIZE_WINDOW_AHK") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd)
                DllCall("ShowWindowAsync", "ptr", hwnd, "int", 6) ; SW_MINIMIZE
            SetTimer(() => this.PushStateToWeb(monIdx), -100)
        }
        else if (action == "RESET_WINDOW_POS_AHK") {
            hwnd := Integer(data["hwnd"])
            if WinExist("ahk_id " hwnd) {
                this.CenterWindow(hwnd)
                this.PushStateToWeb(monIdx)
            }
        }
        else if (action == "ADD_WORKSPACE") {
            maxWs := maxWorkspacesPerMon.Has(monIdx) ? maxWorkspacesPerMon[monIdx] : 8
            if (maxWs < 9) {
                maxWorkspacesPerMon[monIdx] := maxWs + 1
                ConfigManager.Set("workspaces.maxWorkspacesPerMonitor", maxWorkspacesPerMon)
                this.PushStateToWeb(monIdx)
            }
        }
        else if (action == "DELETE_WORKSPACE") {
            wsToDelete := Integer(data["targetWs"])
            maxWs := maxWorkspacesPerMon.Has(monIdx) ? maxWorkspacesPerMon[monIdx] : 8

            if (maxWs <= 1)
                return

            fallbackWs := (wsToDelete > 1) ? wsToDelete - 1 : 1

            for hwnd, info in wsWindows {
                if (info.mon == monIdx) {
                    if (info.ws == wsToDelete) {
                        info.ws := fallbackWs
                        SaveWindowProps(hwnd, info)
                    } else if (info.ws > wsToDelete) {
                        info.ws -= 1
                        SaveWindowProps(hwnd, info)
                    }
                }
            }

            WorkspaceOrder.ShiftAfterDelete(monIdx, wsToDelete, maxWs)
            maxWorkspacesPerMon[monIdx] := maxWs - 1
            ConfigManager.Set("workspaces.maxWorkspacesPerMonitor", maxWorkspacesPerMon)
            
            if (currentWorkspaces[monIdx] >= wsToDelete && currentWorkspaces[monIdx] > 1)
                currentWorkspaces[monIdx] -= 1

            SetTimer(SaveState, -200)
            this.PushStateToWeb(monIdx)
        }
        else if (action == "SWAP_WORKSPACES") {
            fromWs := data.Has("fromWs") ? Integer(data["fromWs"]) : 0
            toWs := data.Has("toWs") ? Integer(data["toWs"]) : 0
            if (SwapWorkspaces(monIdx, fromWs, toWs))
                SetTimer(() => this.PushStateToWeb(monIdx), -30)
        }
        else if (action == "OPEN_SETTINGS") {
            this.Close()
            SetTimer(() => OpenSettingsWindow(), -50)
        }
        else if (action == "CLOSE_OVERVIEW") {
            this.Close()
        }
        else if (action == "MOVE_WINDOW") {
            targetWs := Integer(data["targetWs"])
            beforeHwnd := data.Has("beforeHwnd") ? Integer(data["beforeHwnd"]) : 0
            hwndsToMove := this._ParseHwndList(data)

            monToUpdate := 0
            for hwnd in hwndsToMove {
                if wsWindows.Has(hwnd) {
                    info := wsWindows[hwnd]
                    info.ws := targetWs
                    SaveWindowProps(hwnd, info)
                    
                    curWs := currentWorkspaces[info.mon]
                    if (curWs == targetWs) {
                        if (info.isOffscreen) {
                            SetWindowVisibility(hwnd, true)
                            info.isOffscreen := false
                        }
                    } else {
                        if (!info.isOffscreen) {
                            SetWindowVisibility(hwnd, false)
                            info.isOffscreen := true
                        }
                    }
                    monToUpdate := info.mon
                }
            }

            if (monToUpdate) {
                WorkspaceOrder.ReorderMove(monToUpdate, targetWs, hwndsToMove, beforeHwnd)
                SetTimer(SaveState, -200)
                SetTimer(() => this.PushStateToWeb(monToUpdate), -50)
            }
        }
    }

    static CenterWindow(hwnd) {
        global wsWindows
        if (!hwnd || !WinExist("ahk_id " hwnd))
            return

        wMon := GetWindowMonitor(hwnd)
        mL := 0, mT := 0, mR := 0, mB := 0
        MonitorGetWorkArea(wMon, &mL, &mT, &mR, &mB)
        monW := mR - mL, monH := mB - mT

        targetW := Round(monW * 0.7)
        targetH := Round(monH * 0.7)
        targetX := mL + Round((monW - targetW) / 2)
        targetY := mT + Round((monH - targetH) / 2)

        try {
            DllCall("ShowWindowAsync", "ptr", hwnd, "int", 9) ; SW_RESTORE
            DllCall("user32\SetWindowPos", "ptr", hwnd, "ptr", 0, "int", targetX, "int", targetY, "int", targetW, "int", targetH, "uint", 0x4000) ; SWP_ASYNCWINDOWPOS
        }

        if wsWindows.Has(hwnd) {
            info := wsWindows[hwnd]
            info.x := targetX
            info.y := targetY
            info.w := targetW
            info.h := targetH
            info.isMax := false
            SaveWindowProps(hwnd, info)
        }
    }
}
