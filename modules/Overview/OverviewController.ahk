#Requires AutoHotkey v2.0

class OverviewController {
    static isOpen := false
    static overlayGui := 0
    static webInstance := 0
    static currentMon := 1
    static instances := Map() ; monIdx -> { mon, gui, hwnd, web, bounds }

    static ResolveTargetMonitor(requestedMon, monCount) {
        safeCount := Max(1, Integer(monCount))
        return Min(safeCount, Max(1, Integer(requestedMon)))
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

    static _GetOrCreateInstance(monIdx, bounds) {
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
        ovGui.Show("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)

        inst := {
            mon: monIdx,
            gui: ovGui,
            hwnd: ovGui.Hwnd,
            web: 0,
            bounds: { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h }
        }

        ovGui.OnEvent("Size", (guiObj, minMax, newW, newH) => (inst.web ? WebViewManager.Resize(inst.web, newW, newH) : 0))

        htmlFile := A_ScriptDir "\web\overview.html"
        webInst := WebViewManager.Create(
            ovGui.Hwnd,
            htmlFile,
            (data) => this.OnIPCMessage(data, monIdx)
        )

        if (!webInst) {
            try ovGui.Destroy()
            return 0
        }

        inst.web := webInst
        this.instances[monIdx] := inst
        return inst
    }

    static _HideInstance(inst) {
        if (!inst || !inst.hwnd)
            return
        try {
            HotIfWinActive("ahk_id " inst.hwnd)
            Hotkey("Escape", "Off")
            HotIfWinActive()
        }
        try inst.gui.Hide()
    }

    static _ShowMonitor(monIdx) {
        safeMon := this.ResolveTargetMonitor(monIdx, MonitorGetCount())
        bounds := this._GetMonitorBounds(safeMon)

        ; Hide any other visible monitor instance so only one Overview is shown at a time
        for m, other in this.instances {
            if (m != safeMon)
                this._HideInstance(other)
        }

        hadCached := this.instances.Has(safeMon)
        inst := this._GetOrCreateInstance(safeMon, bounds)
        if (!inst) {
            this.isOpen := false
            this.overlayGui := 0
            this.webInstance := 0
            return false
        }

        this.currentMon := safeMon
        this.overlayGui := inst.gui
        this.webInstance := inst.web
        this.isOpen := true

        if (hadCached) {
            if (this.NeedsBoundsUpdate(inst.bounds, bounds)) {
                inst.gui.Show("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
                WebViewManager.Resize(inst.web, bounds.w, bounds.h)
                inst.bounds := { x: bounds.x, y: bounds.y, w: bounds.w, h: bounds.h }
            } else {
                inst.gui.Show("x" bounds.x " y" bounds.y " w" bounds.w " h" bounds.h)
            }
        }

        DllCall("user32\SetForegroundWindow", "ptr", inst.hwnd)

        HotIfWinActive("ahk_id " inst.hwnd)
        Hotkey("Escape", (*) => OverviewController.Close(), "On")
        HotIfWinActive()

        ; Hide physical pocket borders so they do not show above or interfere with Overview
        for h in PocketManager.pocketWindows {
            if PocketManager.borderGuis.Has(h) {
                try PocketManager.borderGuis[h].Hide()
            }
        }

        this.PushStateToWeb(safeMon)
        return true
    }

    static Toggle() {
        if (this.isOpen)
            this.Close()
        else
            this.Open()
    }

    static Open() {
        if (this.isOpen)
            return

        if (LayerPeeker.IsActive())
            LayerPeeker.Cancel()
        RadialMenu.Cancel()
        WheelSwitcher.Cancel()

        monIdx := GetCurrentTargetMonitor()
        this._ShowMonitor(monIdx)
    }

    static EnsureTopmost() {
        if (this.isOpen && this.overlayGui) {
            DllCall("user32\SetWindowPos", "ptr", this.overlayGui.Hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0013) ; SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE
        }
    }

    static Close() {
        if (!this.isOpen)
            return
        this.isOpen := false
        for _, inst in this.instances {
            this._HideInstance(inst)
        }
        if (this.overlayGui && !this.IsOverviewHwnd(this.overlayGui.Hwnd)) {
            try this.overlayGui.Hide()
        }

        for h in PocketManager.pocketWindows {
            PocketManager.UpdateBorder(h)
        }
    }

    static Shutdown() {
        this.Close()
        for _, inst in this.instances {
            if (inst && inst.hwnd) {
                try WebViewManager.Destroy(inst.hwnd)
                try inst.gui.Destroy()
            }
        }
        this.instances := Map()
        this.overlayGui := 0
        this.webInstance := 0
    }

    static MoveToMonitor(monIdx) {
        if (!this.isOpen)
            return
        safeMon := this.ResolveTargetMonitor(monIdx, MonitorGetCount())
        if (safeMon == this.currentMon && this.instances.Has(safeMon)) {
            inst := this.instances[safeMon]
            DllCall("user32\SetForegroundWindow", "ptr", inst.hwnd)
            this.PushStateToWeb(safeMon)
            return
        }
        this._ShowMonitor(safeMon)
    }

    static PushStateToWeb(monIdx := 0) {
        global maxWorkspacesPerMon, currentWorkspaces, wsWindows
        if (!monIdx)
            monIdx := this.currentMon ? this.currentMon : GetCurrentTargetMonitor()

        inst := this.instances.Has(monIdx) ? this.instances[monIdx] : 0
        targetWeb := (inst && inst.web) ? inst.web : (monIdx == this.currentMon ? this.webInstance : 0)
        if (!targetWeb)
            return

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
        appOverview := ConfigManager.Get("appearance.overview", Map("design", "default", "cornerRadius", 12, "backgroundColor", "#000000", "backgroundOpacity", 50))
        appLang := ConfigManager.Get("language", "en")

        payload := Map(
            "action", "INIT_STATE",
            "monitorIndex", monIdx,
            "currentWs", curWs,
            "workspaces", workspacesArr,
            "pocketApps", pocketApps,
            "pocketEnabled", PocketManager.IsEnabled() ? 1 : 0,
            "animationsEnabled", animEnabled ? 1 : 0,
            "animDuration", animDuration,
            "colors", appColors,
            "overview", appOverview,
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
            this.PushStateToWeb(monIdx)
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
            hwndsToAdd := []
            if data.Has("hwnds") {
                val := data["hwnds"]
                if (val is Array) {
                    for h in val
                        hwndsToAdd.Push(Integer(h))
                } else if (val is Map) {
                    for k, v in val
                        hwndsToAdd.Push(Integer(v))
                } else if (val is String) {
                    for part in StrSplit(val, [",", ";", " "]) {
                        trimmed := Trim(part)
                        if (trimmed != "")
                            hwndsToAdd.Push(Integer(trimmed))
                    }
                } else if IsNumber(val) {
                    hwndsToAdd.Push(Integer(val))
                }
            } else if data.Has("hwnd") {
                hwndsToAdd.Push(Integer(data["hwnd"]))
            }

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
            hwndsToMove := []

            if data.Has("hwnds") {
                val := data["hwnds"]
                if (val is Array) {
                    for h in val
                        hwndsToMove.Push(Integer(h))
                } else if (val is Map) {
                    for k, v in val
                        hwndsToMove.Push(Integer(v))
                } else if (val is String) {
                    for part in StrSplit(val, [",", ";", " "]) {
                        trimmed := Trim(part)
                        if (trimmed != "")
                            hwndsToMove.Push(Integer(trimmed))
                    }
                } else if IsNumber(val) {
                    hwndsToMove.Push(Integer(val))
                }
            } else if data.Has("hwnd") {
                hwndsToMove.Push(Integer(data["hwnd"]))
            }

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
