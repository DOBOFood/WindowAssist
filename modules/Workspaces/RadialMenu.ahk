#Requires AutoHotkey v2.0

class RadialMenu {
    static active := false
    static monIdx := 1
    static originWs := 1
    static wsCount := 0
    static hoveredWs := 0
    static centerX := 0
    static centerY := 0
    static outerRadius := 132
    static innerRadius := 38
    static deadzoneScaled := 28
    static scale := 1.0
    static triggerKey := "MButton"
    static requirePrimaryMod := false
    static sectors := []
    static iconCache := Map() ; hwnd -> GpBitmap
    static radialGui := 0
    static tickTimer := 0

    static Atan2(y, x) {
        static pi := 3.141592653589793
        if (x > 0)
            return ATan(y / x)
        if (x < 0)
            return ATan(y / x) + (y >= 0 ? pi : -pi)
        if (y > 0)
            return pi / 2.0
        if (y < 0)
            return -pi / 2.0
        return 0.0
    }

    static HitTest(dx, dy, wsCount, deadzonePx) {
        if (wsCount < 1)
            return 0
        n := Min(9, Integer(wsCount))
        if (n < 1)
            return 0
        if ((dx * dx + dy * dy) < (deadzonePx * deadzonePx))
            return 0

        deg := Mod(this.Atan2(dx, -dy) * 180.0 / 3.141592653589793 + 360.0, 360.0)
        step := 360.0 / n
        idx := Floor(Mod(deg + step / 2.0, 360.0) / step) + 1
        return Min(n, Max(1, idx))
    }

    static ClampCenterToMonitor(cx, cy, outerRadius, mL, mT, mR, mB, pad := 8) {
        margin := outerRadius + pad
        minX := mL + margin
        maxX := mR - margin
        minY := mT + margin
        maxY := mB - margin

        x := (minX > maxX) ? Round((mL + mR) / 2.0) : Min(maxX, Max(minX, cx))
        y := (minY > maxY) ? Round((mT + mB) / 2.0) : Min(maxY, Max(minY, cy))
        return { x: x, y: y, clamped: (x != cx || y != cy) }
    }

    static ExtractTriggerKey(hotkeyStr) {
        s := Trim(String(hotkeyStr))
        if (s == "")
            return "MButton"
        if (ampPos := InStr(s, "&"))
            s := Trim(SubStr(s, ampPos + 1))
        s := RegExReplace(s, "\s+Up$", "")
        s := RegExReplace(s, "^[~*$!^+#<>]+", "")
        s := Trim(s)
        return (s != "") ? s : "MButton"
    }

    static Open(hotkeyStr := "") {
        global maxWorkspacesPerMon, currentWorkspaces, wsWindows
        if (this.active)
            return

        WheelSwitcher.Cancel()
        if (OverviewController.isOpen)
            OverviewController.Close()

        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)

        monIdx := 1
        monCount := MonitorGetCount()
        Loop monCount {
            ml := 0, mt := 0, mr := 0, mb := 0
            MonitorGet(A_Index, &ml, &mt, &mr, &mb)
            if (mx >= ml && mx < mr && my >= mt && my < mb) {
                monIdx := A_Index
                break
            }
        }

        mL := 0, mT := 0, mR := 0, mB := 0
        if !MonitorGetWorkArea(monIdx, &mL, &mT, &mR, &mB)
            MonitorGetWorkArea(1, &mL, &mT, &mR, &mB)

        dpi := OsdRenderer.GetMonitorDpi(mL, mT, mR, mB)
        scale := dpi / 96.0
        radiusCfg := OsdRenderer.ClampInt(ConfigManager.Get("general.radialMenu.radiusPx", 132), 90, 220, 132)
        deadzoneCfg := OsdRenderer.ClampInt(ConfigManager.Get("general.radialMenu.deadzonePx", 28), 16, 64, 28)

        maxDim := Min(mR - mL, mB - mT)
        outerR := Min(Round(radiusCfg * scale), Max(60, Floor(maxDim / 2.0 - 16 * scale)))
        deadzoneS := Min(Round(deadzoneCfg * scale), Max(14, Floor(outerR * 0.45)))
        innerR := Max(deadzoneS + Round(4 * scale), Round(outerR * 0.30))

        pos := this.ClampCenterToMonitor(mx, my, outerR, mL, mT, mR, mB, Round(12 * scale))
        if (pos.clamped)
            DllCall("user32\SetCursorPos", "int", pos.x, "int", pos.y)

        maxWs := maxWorkspacesPerMon.Has(monIdx) ? maxWorkspacesPerMon[monIdx] : 6
        radialMax := OsdRenderer.ClampInt(ConfigManager.Get("general.radialMenu.maxWorkspaces", 8), 1, 9, 8)
        wsCount := Min(radialMax, Max(1, Integer(maxWs)))

        this._ClearIconCache()
        this.monIdx := monIdx
        this.originWs := currentWorkspaces.Has(monIdx) ? currentWorkspaces[monIdx] : 1
        this.wsCount := wsCount
        this.hoveredWs := 0
        this.centerX := pos.x
        this.centerY := pos.y
        this.outerRadius := outerR
        this.innerRadius := innerR
        this.deadzoneScaled := deadzoneS
        this.scale := scale
        this.triggerKey := this.ExtractTriggerKey(hotkeyStr)
        this.requirePrimaryMod := HotkeyManager.IsPrimaryModifierDown()

        this._BuildSectors(monIdx, wsCount)
        this.active := true
        this._Render()

        if (!this.tickTimer)
            this.tickTimer := ObjBindMethod(this, "Tick")
        SetTimer(this.tickTimer, 16)
    }

    static Tick() {
        if (!this.active) {
            if (this.tickTimer)
                SetTimer(this.tickTimer, 0)
            return
        }

        if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P")) {
            this.Cancel()
            return
        }

        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        newHover := this.HitTest(mx - this.centerX, my - this.centerY, this.wsCount, this.deadzoneScaled)
        if (newHover != this.hoveredWs) {
            this.hoveredWs := newHover
            this._Render()
        }

        triggerUp := false
        try triggerUp := !GetKeyState(this.triggerKey, "P")
        catch
            triggerUp := true
        modUp := this.requirePrimaryMod && !HotkeyManager.IsPrimaryModifierDown()

        if (triggerUp || modUp)
            this.Commit()
    }

    static Commit() {
        global currentWorkspaces
        if (!this.active)
            return

        if (this.tickTimer)
            SetTimer(this.tickTimer, 0)
        this.active := false

        target := this.hoveredWs
        mon := this.monIdx
        this._HideAndClear()

        if (target > 0 && currentWorkspaces.Has(mon) && target != currentWorkspaces[mon]) {
            carried := GetActiveDraggedWindow()
            SwitchWorkspace(mon, target, 0, false, false, carried)
        }
    }

    static Cancel() {
        if (this.tickTimer)
            SetTimer(this.tickTimer, 0)
        this.active := false
        this._HideAndClear()
    }

    static Shutdown() {
        this.Cancel()
        if (this.radialGui) {
            try this.radialGui.Destroy()
            this.radialGui := 0
        }
    }

    static _HideAndClear() {
        if (this.radialGui) {
            try this.radialGui.Hide()
        }
        this._ClearIconCache()
    }

    static _ClearIconCache() {
        for _, pBmp in this.iconCache {
            if (pBmp)
                try DllCall("gdiplus\GdipDisposeImage", "ptr", pBmp)
        }
        this.iconCache := Map()
        this.sectors := []
    }

    static _BuildSectors(monIdx, wsCount) {
        global wsWindows
        this.sectors := []
        Loop wsCount {
            wsNum := A_Index
            hwnds := WorkspaceOrder.GetOrderedHwnds(monIdx, wsNum, wsWindows)
            mainHwnd := hwnds.Length ? hwnds[1] : 0
            subHwnds := []
            mainTitle := ""

            if (mainHwnd) {
                try mainTitle := WinGetTitle("ahk_id " mainHwnd)
                if (mainTitle == "")
                    try mainTitle := WinGetProcessName("ahk_id " mainHwnd)
                if (StrLen(mainTitle) > 12)
                    mainTitle := SubStr(mainTitle, 1, 11) "…"
                if (!this.iconCache.Has(mainHwnd)) {
                    pBmp := CaptureEngine.CreateIconGpBitmap(mainHwnd)
                    if (pBmp)
                        this.iconCache[mainHwnd] := pBmp
                }
            }

            maxSub := Min(hwnds.Length, 4)
            i := 2
            while (i <= maxSub) {
                sh := hwnds[i]
                subHwnds.Push(sh)
                if (!this.iconCache.Has(sh)) {
                    pSub := CaptureEngine.CreateIconGpBitmap(sh)
                    if (pSub)
                        this.iconCache[sh] := pSub
                }
                i++
            }

            this.sectors.Push({
                ws: wsNum,
                hwnds: hwnds,
                mainHwnd: mainHwnd,
                subHwnds: subHwnds,
                mainTitle: mainTitle
            })
        }
    }

    static _Render() {
        if (!OsdRenderer.EnsureGdiPlus())
            return false

        if (!this.radialGui || !DllCall("user32\IsWindow", "ptr", this.radialGui.Hwnd, "int")) {
            this.radialGui := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale +E0x80000 +E0x20 +E0x08000000")
            this.radialGui.Show("Hide")
        }

        scale := this.scale
        outerR := this.outerRadius
        innerR := this.innerRadius
        pad := Round(8 * scale)
        size := (outerR + pad) * 2
        cx := size / 2.0
        cy := size / 2.0
        dstX := Round(this.centerX - size / 2.0)
        dstY := Round(this.centerY - size / 2.0)

        style := OsdRenderer.ResolveRadialStyle()
        fillFactor := style.fillFactor
        n := this.wsCount
        sweep := 360.0 / n
        gapDeg := (n > 1) ? 2.4 : 0.0

        pBitmap := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", size, "int", size, "int", 0, "int", 0xE200B, "ptr", 0, "ptr*", &pBitmap)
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

        OsdRenderer.CreateFontResources(Max(9.0, 10.5 * scale), &pFam, &pSmallFont, &pCenterFmt)
        pBigFont := 0
        if (pFam)
            DllCall("gdiplus\GdipCreateFont", "ptr", pFam, "float", Max(14.0, 19.0 * scale), "int", 1, "int", 2, "ptr*", &pBigFont)
        pFgBrush := 0
        DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.textColor, 255), "ptr*", &pFgBrush)
        pDimBrush := 0
        DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.textColor, 135), "ptr*", &pDimBrush)

        pi := 3.141592653589793

        for sector in this.sectors {
            wsNum := sector.ws
            isHovered := (wsNum == this.hoveredWs)
            isOrigin := (wsNum == this.originWs)

            startDeg := -90.0 + (wsNum - 1) * sweep - sweep / 2.0 + gapDeg / 2.0
            arcSweep := sweep - gapDeg

            pPath := 0
            DllCall("gdiplus\GdipCreatePath", "int", 0, "ptr*", &pPath) ; FillModeAlternate
            if (pPath) {
                if (n == 1) {
                    DllCall("gdiplus\GdipAddPathEllipse", "ptr", pPath, "float", cx - outerR, "float", cy - outerR, "float", outerR * 2.0, "float", outerR * 2.0)
                    DllCall("gdiplus\GdipAddPathEllipse", "ptr", pPath, "float", cx - innerR, "float", cy - innerR, "float", innerR * 2.0, "float", innerR * 2.0)
                } else {
                    DllCall("gdiplus\GdipAddPathArc", "ptr", pPath, "float", cx - outerR, "float", cy - outerR, "float", outerR * 2.0, "float", outerR * 2.0, "float", startDeg, "float", arcSweep)
                    DllCall("gdiplus\GdipAddPathArc", "ptr", pPath, "float", cx - innerR, "float", cy - innerR, "float", innerR * 2.0, "float", innerR * 2.0, "float", startDeg + arcSweep, "float", -arcSweep)
                    DllCall("gdiplus\GdipClosePathFigure", "ptr", pPath)
                }

                fillAlpha := Round(255 * fillFactor)
                if (fillAlpha > 0) {
                    fillArgb := isHovered
                        ? OsdRenderer.HexToArgb(style.accentColor, fillAlpha)
                        : OsdRenderer.HexToArgb(style.bgColor, fillAlpha)
                    pFill := 0
                    DllCall("gdiplus\GdipCreateSolidFill", "uint", fillArgb, "ptr*", &pFill)
                    if (pFill) {
                        DllCall("gdiplus\GdipFillPath", "ptr", pGraphics, "ptr", pFill, "ptr", pPath)
                        DllCall("gdiplus\GdipDeleteBrush", "ptr", pFill)
                    }
                }

                borderArgb := isHovered
                    ? OsdRenderer.HexToArgb(style.accentColor, 255)
                    : (isOrigin ? OsdRenderer.HexToArgb(style.accentColor, 255) : OsdRenderer.HexToArgb(style.borderColor, 255))
                borderW := isHovered ? Max(2.0, 2.5 * scale) : (isOrigin ? Max(1.5, 1.8 * scale) : Max(1.0, 1.0 * scale))
                pPen := 0
                DllCall("gdiplus\GdipCreatePen1", "uint", borderArgb, "float", borderW, "int", 2, "ptr*", &pPen)
                if (pPen) {
                    DllCall("gdiplus\GdipDrawPath", "ptr", pGraphics, "ptr", pPen, "ptr", pPath)
                    DllCall("gdiplus\GdipDeletePen", "ptr", pPen)
                }
                DllCall("gdiplus\GdipDeletePath", "ptr", pPath)
            }

            centerRad := ((wsNum - 1) * sweep - 90.0) * pi / 180.0
            midR := innerR + (outerR - innerR) * 0.52
            sx := cx + Cos(centerRad) * midR
            sy := cy + Sin(centerRad) * midR

            if (sector.mainHwnd && this.iconCache.Has(sector.mainHwnd)) {
                iconSize := Max(18, Round(30 * scale))
                subCount := sector.subHwnds.Length
                iconY := (subCount > 0) ? Round(sy - iconSize / 2.0 - 7 * scale) : Round(sy - iconSize / 2.0 - 2 * scale)
                iconX := Round(sx - iconSize / 2.0)
                DllCall("gdiplus\GdipDrawImageRectI", "ptr", pGraphics, "ptr", this.iconCache[sector.mainHwnd], "int", iconX, "int", iconY, "int", iconSize, "int", iconSize)

                ; Small workspace number badge at top-right of main icon
                if (pSmallFont && pCenterFmt && pFgBrush) {
                    bSize := 14 * scale
                    bx := iconX + iconSize - bSize * 0.55
                    by := iconY - bSize * 0.25
                    badgeAlpha := Round(255 * fillFactor)
                    if (badgeAlpha > 0) {
                        pBadgeBg := 0
                        DllCall("gdiplus\GdipCreateSolidFill", "uint", isHovered ? OsdRenderer.HexToArgb("#000000", badgeAlpha) : OsdRenderer.HexToArgb(style.bgColor, badgeAlpha), "ptr*", &pBadgeBg)
                        if (pBadgeBg) {
                            DllCall("gdiplus\GdipFillEllipse", "ptr", pGraphics, "ptr", pBadgeBg, "float", bx, "float", by, "float", bSize, "float", bSize)
                            DllCall("gdiplus\GdipDeleteBrush", "ptr", pBadgeBg)
                        }
                    }
                    bRect := Buffer(16, 0)
                    NumPut("float", bx, "float", by, "float", bSize, "float", bSize, bRect)
                    DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", String(wsNum), "int", -1, "ptr", pSmallFont, "ptr", bRect, "ptr", pCenterFmt, "ptr", pFgBrush)
                }

                ; Up to 3 mini icons beneath main icon
                if (subCount > 0) {
                    miniSize := Max(10, Round(13 * scale))
                    miniGap := Round(3 * scale)
                    totalMiniW := subCount * miniSize + (subCount - 1) * miniGap
                    mxStart := Round(sx - totalMiniW / 2.0)
                    myPos := Round(iconY + iconSize + 3 * scale)
                    for idx, sh in sector.subHwnds {
                        if (this.iconCache.Has(sh))
                            DllCall("gdiplus\GdipDrawImageRectI", "ptr", pGraphics, "ptr", this.iconCache[sh], "int", mxStart + (idx - 1) * (miniSize + miniGap), "int", myPos, "int", miniSize, "int", miniSize)
                    }
                }
            } else {
                fontUse := pBigFont ? pBigFont : pSmallFont
                brushUse := (isHovered && pFgBrush) ? pFgBrush : pDimBrush
                if (fontUse && pCenterFmt && brushUse) {
                    eRect := Buffer(16, 0)
                    NumPut("float", sx - 20 * scale, "float", sy - 16 * scale, "float", 40 * scale, "float", 32 * scale, eRect)
                    DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", String(wsNum), "int", -1, "ptr", fontUse, "ptr", eRect, "ptr", pCenterFmt, "ptr", brushUse)
                }
            }
        }

        ; Center hub circle
        hubR := Max(12.0, innerR - 4.0 * scale)
        hubAlpha := Round(255 * fillFactor)
        if (hubAlpha > 0) {
            pHubBg := 0
            DllCall("gdiplus\GdipCreateSolidFill", "uint", OsdRenderer.HexToArgb(style.bgColor, hubAlpha), "ptr*", &pHubBg)
            if (pHubBg) {
                DllCall("gdiplus\GdipFillEllipse", "ptr", pGraphics, "ptr", pHubBg, "float", cx - hubR, "float", cy - hubR, "float", hubR * 2.0, "float", hubR * 2.0)
                DllCall("gdiplus\GdipDeleteBrush", "ptr", pHubBg)
            }
        }
        pHubPen := 0
        DllCall("gdiplus\GdipCreatePen1", "uint", this.hoveredWs > 0 ? OsdRenderer.HexToArgb(style.accentColor, 255) : OsdRenderer.HexToArgb(style.borderColor, 255), "float", Max(1.0, 1.5 * scale), "int", 2, "ptr*", &pHubPen)
        if (pHubPen) {
            DllCall("gdiplus\GdipDrawEllipse", "ptr", pGraphics, "ptr", pHubPen, "float", cx - hubR, "float", cy - hubR, "float", hubR * 2.0, "float", hubR * 2.0)
            DllCall("gdiplus\GdipDeletePen", "ptr", pHubPen)
        }

        centerText := (this.hoveredWs > 0) ? String(this.hoveredWs) : "×"
        hubFont := (this.hoveredWs > 0 && pBigFont) ? pBigFont : pSmallFont
        hubBrush := (this.hoveredWs > 0) ? pFgBrush : pDimBrush
        if (hubFont && pCenterFmt && hubBrush) {
            hRect := Buffer(16, 0)
            NumPut("float", cx - hubR, "float", cy - hubR, "float", hubR * 2.0, "float", hubR * 2.0, hRect)
            DllCall("gdiplus\GdipDrawString", "ptr", pGraphics, "wstr", centerText, "int", -1, "ptr", hubFont, "ptr", hRect, "ptr", pCenterFmt, "ptr", hubBrush)
        }

        if (pFgBrush)
            DllCall("gdiplus\GdipDeleteBrush", "ptr", pFgBrush)
        if (pDimBrush)
            DllCall("gdiplus\GdipDeleteBrush", "ptr", pDimBrush)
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
            NumPut("int", dstX, "int", dstY, ptDst)
            sz := Buffer(8, 0)
            NumPut("int", size, "int", size, sz)
            ptSrc := Buffer(8, 0)
            masterAlpha := OsdRenderer.ClampInt(style.bgAlpha, 0, 255, 255)
            blend := Buffer(4, 0)
            NumPut("uint", (1 << 24) | (masterAlpha << 16), blend)

            DllCall("user32\UpdateLayeredWindow", "ptr", this.radialGui.Hwnd, "ptr", hdcScreen, "ptr", ptDst, "ptr", sz, "ptr", hdcMem, "ptr", ptSrc, "uint", 0, "ptr", blend, "uint", 2)

            DllCall("gdi32\SelectObject", "ptr", hdcMem, "ptr", oldBmp)
            DllCall("gdi32\DeleteDC", "ptr", hdcMem)
            DllCall("user32\ReleaseDC", "ptr", 0, "ptr", hdcScreen)
            DllCall("gdi32\DeleteObject", "ptr", hBitmap)
            DllCall("user32\SetWindowPos", "ptr", this.radialGui.Hwnd, "ptr", -1, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x0053)
        }

        DllCall("gdiplus\GdipDeleteGraphics", "ptr", pGraphics)
        DllCall("gdiplus\GdipDisposeImage", "ptr", pBitmap)
        return (hBitmap != 0)
    }
}
