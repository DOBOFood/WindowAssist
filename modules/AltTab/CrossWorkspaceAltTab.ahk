#Requires AutoHotkey v2.0

class CrossWorkspaceAltTab {
    static isShowing := false
    static guiObj := 0
    static entries := []
    static selectedIndex := 1
    static historyPerMon := Map() ; Key: mon (int), Val: Array of hwnd (MRU order: [newest, ..., oldest])
    static pendingByMon := Map()  ; Key: mon (int), Val: {ws: int, hwnd: int}
    static activeIcons := []
    static targetMon := 1
    static guiBounds := {x: 0, y: 0, w: 0, h: 0}
    static watchTimer := 0

    static MarkPendingSwitch(mon, ws, preferredHwnd := 0) {
        this.pendingByMon[mon] := { ws: ws, hwnd: preferredHwnd }
    }

    static HasPendingSwitch(mon := 0) {
        if (mon > 0)
            return this.pendingByMon.Has(mon)
        return this.pendingByMon.Count > 0
    }

    static _ResolveLiveWindow(mon, ws, preferredHwnd := 0) {
        global wsWindows
        if (preferredHwnd && WinExist("ahk_id " preferredHwnd)) {
            rootPref := GetRootManagedWindow(preferredHwnd)
            if (rootPref && wsWindows.Has(rootPref) && !PocketManager.IsInPocket(rootPref)) {
                info := wsWindows[rootPref]
                if (info.mon == mon && info.ws == ws && !info.isOffscreen)
                    return rootPref
            }
        }
        fg := 0
        try fg := WinGetID("A")
        if (fg) {
            rootFg := GetRootManagedWindow(fg)
            if (rootFg && wsWindows.Has(rootFg) && !PocketManager.IsInPocket(rootFg)) {
                info := wsWindows[rootFg]
                if (info.mon == mon && info.ws == ws && !info.isOffscreen)
                    return rootFg
            }
        }
        topHwnd := FindTopWindowOnWorkspace(mon, ws)
        if (topHwnd) {
            rootTop := GetRootManagedWindow(topHwnd)
            if (rootTop && wsWindows.Has(rootTop) && !PocketManager.IsInPocket(rootTop))
                return rootTop
        }
        return 0
    }

    static CommitPendingSwitch(mon := 0, resolveHwndFn := "") {
        global currentWorkspaces
        if (this.pendingByMon.Count == 0)
            return

        mons := []
        if (mon > 0) {
            if (this.pendingByMon.Has(mon))
                mons.Push(mon)
        } else {
            for m, _ in this.pendingByMon
                mons.Push(m)
        }

        for m in mons {
            entry := this.pendingByMon[m]
            this.pendingByMon.Delete(m)

            if (!currentWorkspaces.Has(m) || currentWorkspaces[m] != entry.ws)
                continue

            hwnd := resolveHwndFn
                ? resolveHwndFn(m, entry.ws, entry.hwnd)
                : this._ResolveLiveWindow(m, entry.ws, entry.hwnd)
            if (hwnd)
                this.RecordActiveWindow(hwnd)
        }
    }

    static FlushPendingIfModifierReleased(mon := 0, isModDown := "", resolveHwndFn := "") {
        down := (isModDown == "") ? HotkeyManager.IsPrimaryModifierDown() : !!isModDown
        if (!down && this.HasPendingSwitch(mon))
            this.CommitPendingSwitch(mon, resolveHwndFn)
    }

    static Init() {
        Hotkey("!Tab", ObjBindMethod(this, "OnAltTab"), "On")
        Hotkey("!+Tab", ObjBindMethod(this, "OnAltShiftTab"), "On")
    }

    static RecordActiveWindow(hwnd) {
        global wsWindows
        if (!hwnd || !wsWindows.Has(hwnd))
            return
        ; Do not track scratchpad/pocket windows in the Alt+Tab MRU stack
        if (PocketManager.IsInPocket(hwnd))
            return
        info := wsWindows[hwnd]
        if (info.isOffscreen)
            return

        mon := info.mon
        if (!this.historyPerMon.Has(mon))
            this.historyPerMon[mon] := []

        list := this.historyPerMon[mon]

        for idx, h in list {
            if (h == hwnd) {
                list.RemoveAt(idx)
                break
            }
        }
        list.InsertAt(1, hwnd)
    }

    static RemoveWindow(hwnd) {
        for mon, list in this.historyPerMon {
            for idx, h in list {
                if (h == hwnd) {
                    list.RemoveAt(idx)
                    break
                }
            }
        }
    }

    static OnAltTab(hotkeyName) {
        if !ConfigManager.Get("general.altTab.enabled", true) {
            Send("!{Tab}")
            return
        }
        this.Cycle(1)
    }

    static OnAltShiftTab(hotkeyName) {
        if !ConfigManager.Get("general.altTab.enabled", true) {
            Send("!+{Tab}")
            return
        }
        this.Cycle(-1)
    }

    static Cycle(direction := 1) {
        if (!this.isShowing) {
            this.BuildCandidateList()
            if (this.entries.Length == 0)
                return

            if (direction > 0)
                this.selectedIndex := (this.entries.Length > 1) ? 2 : 1
            else
                this.selectedIndex := this.entries.Length

            this.ShowGui()
            if (!this.watchTimer)
                this.watchTimer := ObjBindMethod(this, "WatchEvents")
            SetTimer(this.watchTimer, 15)
        } else {
            count := this.entries.Length
            this.selectedIndex += direction
            if (this.selectedIndex > count)
                this.selectedIndex := 1
            if (this.selectedIndex < 1)
                this.selectedIndex := count
            this.UpdateSelection()
        }
    }

    static StopWatchTimer() {
        if (this.watchTimer)
            SetTimer(this.watchTimer, 0)
    }

    static GetHIcon(hwnd, &ownsIcon := false) {
        ownsIcon := false
        if (!hwnd || !DllCall("IsWindow", "Ptr", hwnd, "Int"))
            return 0

        hIcon := 0
        ; Query WM_GETICON (ICON_BIG) with timeout (SMTO_ABORTIFHUNG = 0x0002, 10ms)
        DllCall("SendMessageTimeout", "Ptr", hwnd, "UInt", 0x007F, "Ptr", 1, "Ptr", 0, "UInt", 0x0002, "UInt", 10, "Ptr*", &hIcon)
        ; Query WM_GETICON (ICON_SMALL2) fallback
        if (!hIcon)
            DllCall("SendMessageTimeout", "Ptr", hwnd, "UInt", 0x007F, "Ptr", 2, "Ptr", 0, "UInt", 0x0002, "UInt", 10, "Ptr*", &hIcon)
        ; Fallback to class icon (GCLP_HICON = -14)
        if (!hIcon)
            hIcon := DllCall("GetClassLongPtr", "Ptr", hwnd, "Int", -14, "Ptr")
        ; Fallback to primary icon embedded in the executable binary
        if (!hIcon) {
            try {
                exePath := WinGetProcessPath("ahk_id " hwnd)
                hIconBuf := Buffer(A_PtrSize, 0)
                if (DllCall("shell32\ExtractIconExW", "WStr", exePath, "Int", 0, "Ptr", hIconBuf, "Ptr", 0, "UInt", 1) > 0) {
                    hIcon := NumGet(hIconBuf, 0, "Ptr")
                    if (hIcon)
                        ownsIcon := true
                }
            }
        }
        return hIcon
    }

    static BuildCandidateList() {
        global wsWindows, currentWorkspaces
        this.entries := []

        curMon := GetCurrentTargetMonitor()
        this.targetMon := curMon
        this.FlushPendingIfModifierReleased(curMon)

        fgHwnd := 0
        try fgHwnd := WinGetID("A")
        if (fgHwnd && wsWindows.Has(fgHwnd) && !wsWindows[fgHwnd].isOffscreen && !PocketManager.IsInPocket(fgHwnd)) {
            this.RecordActiveWindow(fgHwnd)
        }

        seenHwnds := Map()
        seenWs := Map()

        ; Populate windows from current monitor MRU history
        if (this.historyPerMon.Has(curMon)) {
            cleanList := []
            for hwnd in this.historyPerMon[curMon] {
                if (hwnd && WinExist("ahk_id " hwnd) && wsWindows.Has(hwnd)) {
                    if (PocketManager.IsInPocket(hwnd))
                        continue

                    info := wsWindows[hwnd]
                    if (info.mon == curMon) {
                        cleanList.Push(hwnd)
                        if (!seenHwnds.Has(hwnd) && !seenWs.Has(info.ws)) {
                            seenHwnds[hwnd] := true
                            seenWs[info.ws] := true
                            title := WinGetTitle("ahk_id " hwnd)
                            if (title == "")
                                title := WinGetProcessName("ahk_id " hwnd)

                            ownsIcon := false
                            hIcon := this.GetHIcon(hwnd, &ownsIcon)
                            this.entries.Push({
                                hwnd: hwnd,
                                mon: info.mon,
                                ws: info.ws,
                                title: title,
                                hIcon: hIcon,
                                ownsIcon: ownsIcon
                            })
                        }
                    }
                }
            }
            this.historyPerMon[curMon] := cleanList
        }

        ; Populate remaining active windows on the monitor
        for hwnd, info in wsWindows {
            if (PocketManager.IsInPocket(hwnd))
                continue

            if (info.mon == curMon && !seenHwnds.Has(hwnd) && !seenWs.Has(info.ws) && WinExist("ahk_id " hwnd)) {
                seenHwnds[hwnd] := true
                seenWs[info.ws] := true
                title := WinGetTitle("ahk_id " hwnd)
                if (title == "")
                    title := WinGetProcessName("ahk_id " hwnd)

                ownsIcon := false
                hIcon := this.GetHIcon(hwnd, &ownsIcon)
                this.entries.Push({
                    hwnd: hwnd,
                    mon: info.mon,
                    ws: info.ws,
                    title: title,
                    hIcon: hIcon,
                    ownsIcon: ownsIcon
                })
            }
        }
    }

    static FormatTwoLineTitle(title, maxPerLine := 16) {
        title := Trim(title)
        if (StrLen(title) <= maxPerLine)
            return title

        line1 := Trim(SubStr(title, 1, maxPerLine))
        rem := Trim(SubStr(title, maxPerLine + 1))

        if (StrLen(rem) <= maxPerLine)
            return line1 . "`n" . rem
        else
            return line1 . "`n" . SubStr(rem, 1, maxPerLine - 2) . "..."
    }

    static ShowGui() {
        this.CleanupGui()

        this.guiObj := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale +E0x08000000")
        this.guiObj.BackColor := "1E1E1E"
        this.guiObj.SetFont("s9 cWhite", "Segoe UI Variable Text")

        this.itemControls := []
        itemW := 142, itemH := 126, gap := 12
        totalW := (itemW + gap) * this.entries.Length + gap
        totalH := itemH + gap * 2

        this.guiObj.MarginX := gap
        this.guiObj.MarginY := gap

        for idx, item in this.entries {
            xPos := gap + (idx - 1) * (itemW + gap)
            
            bgBox := this.guiObj.Add("Text", "x" xPos " y" gap " w" itemW " h" itemH " Background252525")
            wsBadge := this.guiObj.Add("Text", "x" (xPos + 6) " y" (gap + 6) " w46 h20 Center Background3A3A3A cWhite", "WS " item.ws)
            
            iconCtrl := 0
            if (item.hIcon) {
                try {
                    iconCtrl := this.guiObj.Add("Picture", "x" (xPos + (itemW - 32) // 2) " y" (gap + 30) " w32 h32 BackgroundTrans", "HICON:*" item.hIcon)
                    if (item.ownsIcon)
                        this.activeIcons.Push(item.hIcon)
                } catch {
                    iconCtrl := 0
                }
            }
            
            formattedTitle := this.FormatTwoLineTitle(item.title, 16)
            titleLabel := this.guiObj.Add("Text", "x" (xPos + 6) " y" (gap + 72) " w" (itemW - 12) " h42 Center BackgroundTrans cCCCCCC", formattedTitle)

            ; Highlight borders rendered after background to maintain correct Z-order
            tLine := this.guiObj.Add("Text", "x" xPos " y" gap " w" itemW " h2 BackgroundFFFFFF")
            bLine := this.guiObj.Add("Text", "x" xPos " y" (gap + itemH - 2) " w" itemW " h2 BackgroundFFFFFF")
            lLine := this.guiObj.Add("Text", "x" xPos " y" gap " w2 h" itemH " BackgroundFFFFFF")
            rLine := this.guiObj.Add("Text", "x" (xPos + itemW - 2) " y" gap " w2 h" itemH " BackgroundFFFFFF")

            borders := [tLine, bLine, lLine, rLine]
            for b in borders
                b.Visible := false

            clickHandler := ObjBindMethod(CrossWorkspaceAltTab, "SelectAndExecute", idx)
            bgBox.OnEvent("Click", clickHandler)
            wsBadge.OnEvent("Click", clickHandler)
            if (iconCtrl)
                iconCtrl.OnEvent("Click", clickHandler)
            titleLabel.OnEvent("Click", clickHandler)
            tLine.OnEvent("Click", clickHandler)
            bLine.OnEvent("Click", clickHandler)
            lLine.OnEvent("Click", clickHandler)
            rLine.OnEvent("Click", clickHandler)

            this.itemControls.Push({
                bg: bgBox,
                badge: wsBadge,
                label: titleLabel,
                icon: iconCtrl,
                borders: borders
            })
        }

        mL := 0, mT := 0, mR := 0, mB := 0
        MonitorGet(this.targetMon, &mL, &mT, &mR, &mB)
        monW := mR - mL, monH := mB - mT
        guiX := mL + (monW - totalW) // 2
        guiY := mT + (monH - totalH) // 2

        this.guiBounds := {x: guiX, y: guiY, w: totalW, h: totalH}

        this.guiObj.Show("x" guiX " y" guiY " w" totalW " h" totalH " NoActivate")
        this.isShowing := true
        this.UpdateSelection()
    }

    static UpdateSelection() {
        if (!this.guiObj)
            return
        for idx, ctrlGroup in this.itemControls {
            isSelected := (idx == this.selectedIndex)
            for b in ctrlGroup.borders {
                try b.Visible := isSelected
            }

            if (isSelected) {
                try ctrlGroup.bg.Opt("Background4A4A4A")
                try ctrlGroup.label.Opt("cWhite")
            } else {
                try ctrlGroup.bg.Opt("Background252525")
                try ctrlGroup.label.Opt("cCCCCCC")
            }
        }
    }

    static WatchEvents() {
        if (!this.isShowing) {
            this.StopWatchTimer()
            return
        }

        ; Releasing Alt commits window selection
        if !GetKeyState("Alt", "P") {
            this.StopWatchTimer()
            this.ExecuteSelection()
            return
        }

        ; Mouse click outside the HUD dismisses it
        if GetKeyState("LButton", "P") || GetKeyState("RButton", "P") {
            CoordMode("Mouse", "Screen")
            MouseGetPos(&mX, &mY)
            b := this.guiBounds
            if (mX < b.x || mX > b.x + b.w || mY < b.y || mY > b.y + b.h) {
                this.StopWatchTimer()
                this.CleanupGui()
                return
            }
        }
    }

    static SelectAndExecute(index, *) {
        if (this.isShowing) {
            this.selectedIndex := index
            this.StopWatchTimer()
            this.ExecuteSelection()
        }
    }

    static ExecuteSelection() {
        if (this.isShowing) {
            target := (this.entries.Length >= this.selectedIndex && this.selectedIndex > 0) ? this.entries[this.selectedIndex] : 0
            this.CleanupGui()

            if (target && target.hwnd && WinExist("ahk_id " target.hwnd)) {
                this.RecordActiveWindow(target.hwnd)
                SwitchWorkspace(target.mon, target.ws, target.hwnd)
            }
        }
    }

    static CleanupGui() {
        this.StopWatchTimer()
        this.isShowing := false
        if (this.guiObj) {
            try this.guiObj.Destroy()
            this.guiObj := 0
        }
        this.itemControls := []
        for hIcon in this.activeIcons {
            try DllCall("DestroyIcon", "Ptr", hIcon)
        }
        this.activeIcons := []
    }
}
