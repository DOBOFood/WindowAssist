#Requires AutoHotkey v2.0

class AppRules {
    static _ClampInt(val, minVal, maxVal, fallback) {
        try {
            n := Integer(val)
        } catch {
            return fallback
        }
        return Min(maxVal, Max(minVal, n))
    }

    static SanitizeList(rawList) {
        clean := []
        if !(rawList is Array)
            return clean

        for item in rawList {
            if !(item is Map)
                continue
            proc := item.Has("process") ? StrLower(Trim(String(item["process"]))) : ""
            if (proc == "")
                continue
            titleFilter := item.Has("titleContains") ? Trim(String(item["titleContains"])) : ""
            clsFilter := item.Has("class") ? Trim(String(item["class"])) : ""
            mon := item.Has("mon") ? this._ClampInt(item["mon"], 1, 4, 1) : 1
            ws := item.Has("ws") ? this._ClampInt(item["ws"], 1, 9, 1) : 1
            enabled := item.Has("enabled") ? ((item["enabled"] == 0 || item["enabled"] == false || item["enabled"] == "0") ? 0 : 1) : 1

            clean.Push(Map(
                "process", proc,
                "titleContains", titleFilter,
                "class", clsFilter,
                "mon", mon,
                "ws", ws,
                "enabled", enabled
            ))
        }
        return clean
    }

    static Match(rulesList, procName, winClass := "", winTitle := "") {
        if !(rulesList is Array) || rulesList.Length == 0
            return 0

        procLow := StrLower(Trim(String(procName)))
        if (procLow == "")
            return 0
        clsLow := StrLower(Trim(String(winClass)))
        titleStr := String(winTitle)

        for rule in rulesList {
            if !(rule is Map)
                continue
            if (rule.Has("enabled") && (rule["enabled"] == 0 || rule["enabled"] == false))
                continue

            rProc := rule.Has("process") ? StrLower(Trim(String(rule["process"]))) : ""
            if (rProc == "" || rProc != procLow)
                continue

            rClass := rule.Has("class") ? StrLower(Trim(String(rule["class"]))) : ""
            if (rClass != "" && rClass != clsLow)
                continue

            rTitle := rule.Has("titleContains") ? Trim(String(rule["titleContains"])) : ""
            if (rTitle != "" && !InStr(titleStr, rTitle, false))
                continue

            return rule
        }
        return 0
    }

    static ResolveTarget(rule, monCount, maxWsPerMon) {
        safeMonCount := Max(1, Integer(monCount))
        rawMon := (rule is Map && rule.Has("mon")) ? this._ClampInt(rule["mon"], 1, 9, 1) : 1
        targetMon := Min(safeMonCount, Max(1, rawMon))

        maxWs := 6
        if (maxWsPerMon is Array && maxWsPerMon.Has(targetMon))
            maxWs := Max(1, Integer(maxWsPerMon[targetMon]))

        rawWs := (rule is Map && rule.Has("ws")) ? this._ClampInt(rule["ws"], 1, 9, 1) : 1
        targetWs := Min(maxWs, Max(1, rawWs))

        return { mon: targetMon, ws: targetWs }
    }

    static RemapRectToMonitor(x, y, w, h, srcArea, dstArea, isMax := false) {
        dstW := Max(100, dstArea.r - dstArea.l)
        dstH := Max(100, dstArea.b - dstArea.t)

        if (isMax) {
            return { x: dstArea.l, y: dstArea.t, w: dstW, h: dstH }
        }

        srcW := Max(1, srcArea.r - srcArea.l)
        srcH := Max(1, srcArea.b - srcArea.t)
        newW := Min(dstW, Max(100, w))
        newH := Min(dstH, Max(80, h))

        relX := (x - srcArea.l) / srcW
        relY := (y - srcArea.t) / srcH
        newX := Round(dstArea.l + relX * dstW)
        newY := Round(dstArea.t + relY * dstH)

        newX := Min(dstArea.r - newW, Max(dstArea.l, newX))
        newY := Min(dstArea.b - newH, Max(dstArea.t, newY))
        return { x: newX, y: newY, w: newW, h: newH }
    }

    static GetMonitorWorkAreaRect(mon) {
        l := 0, t := 0, r := 0, b := 0
        if !MonitorGetWorkArea(mon, &l, &t, &r, &b)
            MonitorGetWorkArea(1, &l, &t, &r, &b)
        return { l: l, t: t, r: r, b: b }
    }
}
