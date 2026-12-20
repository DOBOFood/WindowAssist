#Requires AutoHotkey v2.0

class WheelSwitcher {
    static active := false
    static monIdx := 1
    static originWs := 1
    static selectedWs := 1
    static maxWs := 6
    static slots := []
    static iconCache := Map() ; hwnd -> GpBitmap
    static stripGui := 0
    static watchTimer := 0
    static hideTimer := 0

    static ComputeNextWorkspace(currentWs, delta, maxWs, occupiedMap, skipEmpty) {
        maxWs := Max(1, Integer(maxWs))
        currentWs := Min(maxWs, Max(1, Integer(currentWs)))
        step := (delta >= 0) ? 1 : -1

        if (!skipEmpty)
            return Min(maxWs, Max(1, currentWs + step))

        cand := currentWs + step
        while (cand >= 1 && cand <= maxWs) {
            if (occupiedMap.Has(cand) && occupiedMap[cand])
                return cand
            cand += step
        }
        return currentWs
    }

    static ComputeStripMetrics(wsCount, style, dpi, maxMonitorW := 0) {
        n := Max(1, Integer(wsCount))
        scale := dpi / 96.0
        bw := style.borderTransparent ? 0.0 : (style.borderWidth * scale)
        cellW := Max(28, Round(62 * scale))
        cellH := Max(28, Round(58 * scale))
        gap := Max(2, Round(6 * scale))
        padX := Max(4, Round(10 * scale))
        padY := Max(4, Round(8 * scale))
        iconSize := Max(14, Round(26 * scale))

        totalW := Ceil(padX * 2.0 + bw * 2.0 + n * cellW + (n - 1) * gap)
        if (maxMonitorW > 0) {
            limitW := Floor(maxMonitorW * 0.94)
            if (totalW > limitW && limitW > 40) {
                r := (limitW - bw * 2.0) / Max(1.0, totalW - bw * 2.0)
                cellW := Max(20, Floor(cellW * r))
                gap := Max(2, Floor(gap * r))
                padX := Max(3, Floor(padX * r))
                iconSize := Max(12, Floor(iconSize * r))
                totalW := Ceil(padX * 2.0 + bw * 2.0 + n * cellW + (n - 1) * gap)
                if (totalW > limitW) {
                    cellW := Max(16, Floor((limitW - bw * 2.0 - padX * 2.0 - (n - 1) * gap) / n))
                    iconSize := Min(iconSize, Max(10, cellW - 8))
                    totalW := Ceil(padX * 2.0 + bw * 2.0 + n * cellW + (n - 1) * gap)
                }
            }
        }
        totalH := Ceil(padY * 2.0 + bw * 2.0 + cellH)
        return {
            w: totalW,
            h: totalH,
            cellW: cellW,
            cellH: cellH,
            gap: gap,
            padX: padX,
            padY: padY,
            iconSize: iconSize,
            bw: bw,
            scale: scale
        }
    }

    static Step(delta) {
        global maxWorkspacesPerMon, currentWorkspaces

        monIdx := GetCurrentTargetMonitor()
        maxWs := maxWorkspacesPerMon.Has(monIdx) ? maxWorkspacesPerMon[monIdx] : 6
        occupied := this._BuildOccupiedMap(monIdx)
        skipEmpty := !!ConfigManager.Get("general.wheelSwitch.skipEmpty", false)

        if (OverviewController.isOpen) {
            nextWs := this.ComputeNextWorkspace(currentWorkspaces[monIdx], delta, maxWs, occupied, skipEmpty)
            if (nextWs != currentWorkspaces[monIdx])
                SwitchWorkspace(monIdx, nextWs, 0, false, false)
            return
        }

        defer := !!ConfigManager.Get("general.wheelSwitch.deferUntilRelease", true)
        showStrip := !!ConfigManager.Get("general.wheelSwitch.showStripHud", true)

        if (!defer || !HotkeyManager.IsPrimaryModifierDown()) {
            nextWs := this.ComputeNextWorkspace(currentWorkspaces[monIdx], delta, maxWs, occupied, skipEmpty)
            if (nextWs != currentWorkspaces[monIdx])
                SwitchWorkspace(monIdx, nextWs, 0, false, showStrip)
            if (showStrip) {
                this._ClearIconCache()
                this.monIdx := monIdx
                this.maxWs := maxWs
                this.originWs := nextWs
                this.selectedWs := nextWs
                this._BuildSlots(monIdx, maxWs)
                this._RenderStrip()
                delay := OsdRenderer.ClampInt(ConfigManager.Get("general.osd.hideDelayMs", 400), 100, 3000, 400)
                this._ScheduleHide(delay)
            }
            return
        }

        if (this.hideTimer) {
            SetTimer(this.hideTimer, 0)
            this.hideTimer := 0
        }

        if (!this.active || this.monIdx != monIdx) {
            this._ClearIconCache()
            this.active := true
            this.monIdx := monIdx
            this.maxWs := maxWs
            this.originWs := currentWorkspaces[monIdx]
            this.selectedWs := this.originWs
            this._BuildSlots(monIdx, maxWs)
        }

        this.selectedWs := this.ComputeNextWorkspace(this.selectedWs, delta, this.maxWs, occupied, skipEmpty)
        if (showStrip)
            this._RenderStrip()
        else
            ShowOSD(this.selectedWs)

        if (!this.watchTimer)
            this.watchTimer := ObjBindMethod(this, "_WatchRelease")
        SetTimer(this.watchTimer, 30)
    }

    static CommitIfPending() {
        if (!this.active)
            return

        if (this.watchTimer)
            SetTimer(this.watchTimer, 0)
        this.active := false

        mon := this.monIdx
        target := this.selectedWs
        orig := this.originWs
        showStrip := !!ConfigManager.Get("general.wheelSwitch.showStripHud", true)

        if (target != orig) {
            SwitchWorkspace(mon, target, 0, false, showStrip)
            if (showStrip) {
                this.originWs := target
                this._RenderStrip()
                delay := Min(250, OsdRenderer.ClampInt(ConfigManager.Get("general.osd.hideDelayMs", 400), 100, 3000, 400))
                this._ScheduleHide(delay)
            } else {
                this._HideStripAndClearCache()
            }
        } else {
            this._HideStripAndClearCache()
        }
    }

    static Cancel() {
        if (this.watchTimer)
            SetTimer(this.watchTimer, 0)
        if (this.hideTimer) {
            SetTimer(this.hideTimer, 0)
            this.hideTimer := 0
        }
        this.active := false
        this._HideStripAndClearCache()
    }

    static Shutdown() {
        this.Cancel()
        if (this.stripGui) {
            try this.stripGui.Destroy()
            this.stripGui := 0
        }
    }

    static _WatchRelease() {
        if (!this.active) {
            if (this.watchTimer)
                SetTimer(this.watchTimer, 0)
            return
        }
        if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P")) {
            this.Cancel()
            return
        }
        if (!HotkeyManager.IsPrimaryModifierDown()) {
            this.CommitIfPending()
        }
    }

    static _ScheduleHide(delayMs) {
        if (this.hideTimer)
            SetTimer(this.hideTimer, 0)
        this.hideTimer := () => this._HideStripAndClearCache()
        SetTimer(this.hideTimer, -delayMs)
    }

    static _HideStripAndClearCache() {
        if (this.hideTimer) {
            SetTimer(this.hideTimer, 0)
            this.hideTimer := 0
        }
        if (this.stripGui) {
            try this.stripGui.Hide()
        }
        this._ClearIconCache()
    }

    static _ClearIconCache() {
        for _, pBmp in this.iconCache {
            if (pBmp)
                try DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        this.iconCache := Map()
        this.slots := []
    }

    static _BuildOccupiedMap(monIdx) {
        global wsWindows
        occupied := Map()
        for hwnd, info in wsWindows {
            if (info.mon == monIdx && info.ws >= 1 && !PocketManager.IsInPocket(hwnd) && WinExist("ahk_id " hwnd))
                occupied[info.ws] := true
        }
        return occupied
    }

    static _BuildSlots(monIdx, maxWs) {
        global wsWindows
        this.slots := []
        Loop maxWs {
            wsNum := A_Index
            hwnds := WorkspaceOrder.GetOrderedHwnds(monIdx, wsNum, wsWindows)
            mainHwnd := hwnds.Length ? hwnds[1] : 0
            if (mainHwnd && !this.iconCache.Has(mainHwnd)) {
                pBmp := CaptureEngine.CreateIconGpBitmap(mainHwnd)
                if (pBmp)
                    this.iconCache[mainHwnd] := pBmp
            }
            this.slots.Push({ ws: wsNum, hwnds: hwnds, mainHwnd: mainHwnd })
        }
    }

    static _RenderStrip() {
        if (!OsdRenderer.EnsureGdiPlus())
            return false

        if (!this.stripGui || !DllCall("user32\IsWindow", "ptr", this.stripGui.Hwnd, "int")) {
            this.stripGui := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x80000 +E0x20 +E0x08000000")
            this.stripGui.Show("Hide")
        }

        left := 0, top := 0, right := 0, bottom := 0
        if !MonitorGetWorkArea(this.monIdx, &left, &top, &right, &bottom)
            MonitorGetWorkArea(1, &left, &top, &right, &bottom)
        mW := right - left
        mH := bottom - top

        style := OsdRenderer.ResolveStyle()
        dpi := OsdRenderer.GetMonitorDpi(left, top, right, bottom)
        m := this.ComputeStripMetrics(this.maxWs, style, dpi, mW)
        w := m.w, h := m.h, scale := m.scale, bw := m.bw

        posMode := ConfigManager.Get("general.osd.position", "bottom_center")
        posYPercent := OsdRenderer.ClampInt(ConfigManager.Get("general.osd.posYPercent", 82), 0, 100, 82)
        x := Round(left + (mW - w) / 2)
        switch posMode {
            case "top_center": y := Round(top + mH * 0.1)
            case "center": y := Round(top + (mH - h) / 2)
            case "custom": y := Round(top + (mH - h) * (posYPercent / 100))
            default: y := Round(top + (mH - h) * 0.82)
        }

        pBitmap := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", w, "int", h, "int", 0, "int", 0xE200B, "ptr", 0, "ptr*", &pBitmap)
        if (!pBitmap)
            return false

        pGraphics := 0
        DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", pBitmap, "ptr*", &pGraphics)
        if (!pGraphics) {
            DllCall("gdiplus\GdipDisposeImage", "ptr", pBitmap)
            return false
        }

        DllCall("gdiplus\GdipSetSmoothingMode", "ptr", pGraphics, "int", 4)
        DllCall("gdiplus\GdipSetTextRenderingHint", "ptr", pGraphics, "int", 4)
        DllCall("gdiplus\GdipSetPixelOffsetMode", "ptr", pGraphics, "int", 4)
        DllCall("gdiplus\GdipSetInterpolationMode", "ptr", pGraphics, "int", 7)
        DllCall("gdiplus\GdipGraphicsClear", "ptr", pGraphics, "uint", 0x00000000)

        inset := (bw > 0) ? (bw / 2.0) : 0.5
        rw := Max(1.0, w - inset * 2.0)
        rh := Max(1.0, h - inset * 2.0)
        outerR := Min(style.cornerRadius * scale, Min(w, h) / 2.0)
        radius := (style.cornerRadius <= 0) ? 0.0 : Max(0.0, outerR - inset)

        pPath := OsdRenderer.CreateRoundedRectPath(inset, inset, rw, rh, radius)
        if (pPath) {
            if (style.bgAlpha > 0) {
                pBg := 0
                DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.bgColor, style.bgAlpha), "ptr*", &pBg)
                if (pBg) {
                    DllCall("gdiplus\GdipFillPath", "ptr", pGraphics, "ptr", pBg, "ptr", pPath)
                    DllCall("gdiplus\GdipDeleteBrush", "ptr", pBg)
                }
            }
            if (!style.borderTransparent && bw > 0) {
                pPen := 0
                DllCall("gdiplus\GdipCreatePen1", "uint", OsdRenderer.HexToArgb(style.borderColor, 255), "float", bw, "int", 2, "ptr*", &pPen)
                if (pPen) {
                    DllCall("gdiplus\GdipDrawPath", "ptr", pGraphics, "ptr", pPen, "ptr", pPath)
                    DllCall("gdiplus\GdipDeletePen", "ptr", pPen)
                }
            }
            DllCall("gdiplus\GdipDeletePath", "ptr", pPath)
        }

        accentHex := OsdRenderer.NormalizeHex(ConfigManager.Get("appearance.colors.workspaceBorderHover", "#0078D7"), "#0078D7")
        cellR := (style.cornerRadius <= 0) ? 0.0 : Min(8.0 * scale, style.cornerRadius * scale)

        OsdRenderer.CreateFontResources(Max(9.0, 10.5 * scale), &pFam, &pSmallFont, &pCenterFmt)
        pBigFont := 0
        if (pFam)
            DllCall("gdiplus\GdipCreateFont", "ptr", pFam, "float", Max(12.0, 16.0 * scale), "int", 1, "int", 2, "ptr*", &pBigFont)
        pLeftFmt := 0
        DllCall("gdiplus\GdipCreateStringFormat", "int", 0, "ushort", 0, "ptr*", &pLeftFmt)
        if (pLeftFmt) {
            DllCall("gdiplus\GdipSetStringFormatAlign", "ptr", pLeftFmt, "int", 0)
            DllCall("gdiplus\GdipSetStringFormatLineAlign", "ptr", pLeftFmt, "int", 0)
        }

        pFgBrush := 0
        DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.textColor, 245), "ptr*", &pFgBrush)
        pDimBrush := 0
        DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.textColor, 115), "ptr*", &pDimBrush)

        startX := bw + m.padX
        startY := bw + m.padY

        for idx, slot in this.slots {
            cx := startX + (idx - 1) * (m.cellW + m.gap)
            cy := startY
            isSelected := (slot.ws == this.selectedWs)
            isOrigin := (slot.ws == this.originWs)
            hasApps := (slot.hwnds.Length > 0)

            cPath := OsdRenderer.CreateRoundedRectPath(cx, cy, m.cellW, m.cellH, cellR)
            if (cPath) {
                fillArgb := isSelected
                    ? OsdRenderer.HexToArgb(accentHex, 95)
                    : (hasApps ? 0x20FFFFFF : 0x0CFFFFFF)
                pCellBg := 0
                DllCall("gdiplus\GdipCreateSolidFill", "uint", fillArgb, "ptr*", &pCellBg)
                if (pCellBg) {
                    DllCall("gdiplus\GdipFillPath", "ptr", pGraphics, "ptr", pCellBg, "ptr", cPath)
                    DllCall("gdiplus\GdipDeleteBrush", "ptr", pCellBg)
                }

                if (isSelected) {
                    pSelPen := 0
                    DllCall("gdiplus\GdipCreatePen1", "uint", OsdRenderer.HexToArgb(accentHex, 255), "float", Max(1.5, 2.0 * scale), "int", 2, "ptr*", &pSelPen)
                    if (pSelPen) {
                        DllCall("gdiplus\GdipDrawPath", "ptr", pGraphics, "ptr", pSelPen, "ptr", cPath)
                        DllCall("gdiplus\GdipDeletePen", "ptr", pSelPen)
                    }
                }
                DllCall("gdiplus\GdipDeletePath", "ptr", cPath)
            }

            if (isOrigin && !isSelected) {
                pOrgBrush := 0
                DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(accentHex, 180), "ptr*", &pOrgBrush)
                if (pOrgBrush) {
                    DllCall("gdiplus\GdipFillRectangle", "ptr", pGraphics, "ptr", pOrgBrush, "float", cx + 6 * scale, "float", cy + m.cellH - 3 * scale, "float", m.cellW - 12 * scale, "float", 2.5 * scale)
                    DllCall("gdiplus\GdipDeleteBrush", "ptr", pOrgBrush)
                }
            }

            if (slot.mainHwnd && this.iconCache.Has(slot.mainHwnd)) {
                ; Top-left workspace number
                if (pSmallFont && pLeftFmt && pFgBrush) {
                    nRect := Buffer(16, 0)
                    NumPut("float", cx + 4 * scale, "float", cy + 2 * scale, "float", m.cellW - 8 * scale, "float", 16 * scale, nRect)
                    DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", String(slot.ws), "int", -1, "ptr", pSmallFont, "ptr", nRect, "ptr", pLeftFmt, "ptr", isSelected ? pFgBrush : pDimBrush)
                }

                ix := Round(cx + (m.cellW - m.iconSize) / 2.0)
                iy := Round(cy + (m.cellH - m.iconSize) / 2.0 + 3 * scale)
                DllCall("gdiplus\GdipDrawImageRectI", "ptr", pGraphics, "ptr", this.iconCache[slot.mainHwnd], "int", ix, "int", iy, "int", m.iconSize, "int", m.iconSize)

                if (slot.hwnds.Length > 1 && pSmallFont && pCenterFmt && pFgBrush) {
                    extra := "+" (slot.hwnds.Length - 1)
                    bRect := Buffer(16, 0)
                    NumPut("float", cx + m.cellW - 22 * scale, "float", cy + m.cellH - 16 * scale, "float", 20 * scale, "float", 14 * scale, bRect)
                    DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", extra, "int", -1, "ptr", pSmallFont, "ptr", bRect, "ptr", pCenterFmt, "ptr", pFgBrush)
                }
            } else {
                fontUse := pBigFont ? pBigFont : pSmallFont
                brushUse := (isSelected && pFgBrush) ? pFgBrush : pDimBrush
                if (fontUse && pCenterFmt && brushUse) {
                    cRect := Buffer(16, 0)
                    NumPut("float", cx, "float", cy, "float", Float(m.cellW), "float", Float(m.cellH), cRect)
                    DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", String(slot.ws), "int", -1, "ptr", fontUse, "ptr", cRect, "ptr", pCenterFmt, "ptr", brushUse)
                }
            }
        }

        if (pFgBrush)
            DllCall("gdiplus\GdipDeleteBrush", "ptr", pFgBrush)
        if (pDimBrush)
            DllCall("gdiplus\GdipDeleteBrush", "ptr", pDimBrush)
        if (pLeftFmt)
            DllCall("gdiplus\GdipDeleteStringFormat", "ptr", pLeftFmt)
        if (pBigFont)
            DllCall("gdiplus\GdipDeleteFont", "ptr", pBigFont)
        OsdRenderer.FreeFontResources(pFam, pSmallFont, pCenterFmt)

        hBitmap := 0
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "ptr", pBitmap, "ptr*", &hBitmap, "uint", 0x00000000)
        if (hBitmap) {
            hdcScreen := DllCall("user32\GetDC", "ptr", 0, "ptr")
            hdcMem := DllCall("gdi32\CreateCompatibleDC", "ptr", hdcScreen, "ptr")
            oldBmp := DllCall("gdi32\SelectObject", "ptr", hdcMem, "ptr", hBitmap, "ptr")

            ptDst := Buffer(8, 0)
            NumPut("int", x, "int", y, ptDst)
            sz := Buffer(8, 0)
            NumPut("int", w, "int", h, sz)
            ptSrc := Buffer(8, 0)
            blend := Buffer(4, 0)
            NumPut("uchar", 0, "uchar", 0, "uchar", 255, "uchar", 1, blend)

            DllCall("user32\UpdateLayeredWindow", "ptr", this.stripGui.Hwnd, "ptr", hdcScreen, "ptr", ptDst, "ptr", sz, "ptr", hdcMem, "ptr", ptSrc, "uint", 0, "ptr", blend, "uint", 2)

            DllCall("gdi32\SelectObject", "ptr", hdcMem, "ptr", oldBmp)
            DllCall("gdi32\DeleteDC", "ptr", hdcMem)
            DllCall("user32\ReleaseDC", "ptr", 0, "ptr", hdcScreen)
            DllCall("gdi32\DeleteObject", "ptr", hBitmap)
            DllCall("user32\SetWindowPos", "ptr", this.stripGui.Hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0053)
        }

        DllCall("gdiplus\GdipDeleteGraphics", "ptr", pGraphics)
        DllCall("gdiplus\GdipDisposeImage", "ptr", pBitmap)
        return (hBitmap != 0)
    }
}
