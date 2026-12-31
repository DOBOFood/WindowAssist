#Requires AutoHotkey v2.0

class ConfigManager {
    static SchemaVersion := 5
    static configPath := A_ScriptDir "\config.json"
    static configData := Map()

    ; Keyboard defaults introduced in schema 1; schema 2 rebound them so plain
    ; arrows move and Alt+arrows resize. Profiles that still hold the old
    ; defaults are migrated, customized bindings are left alone.
    static OldKeyboardBinds := Map(
        "window_move_left", ["NumLock + Alt + Left"],
        "window_move_right", ["NumLock + Alt + Right"],
        "window_move_up", ["NumLock + Alt + Up"],
        "window_move_down", ["NumLock + Alt + Down"],
        "window_resize_wider", ["NumLock + Alt + Shift + Right"],
        "window_resize_narrower", ["NumLock + Alt + Shift + Left"],
        "window_resize_taller", ["NumLock + Alt + Shift + Down"],
        "window_resize_shorter", ["NumLock + Alt + Shift + Up"]
    )
    static NewKeyboardBinds := Map(
        "window_move_left", ["NumLock + Left"],
        "window_move_right", ["NumLock + Right"],
        "window_move_up", ["NumLock + Up"],
        "window_move_down", ["NumLock + Down"],
        "window_resize_wider", ["NumLock + Alt + Right"],
        "window_resize_narrower", ["NumLock + Alt + Left"],
        "window_resize_taller", ["NumLock + Alt + Down"],
        "window_resize_shorter", ["NumLock + Alt + Up"]
    )

    static GetDefaultConfig() {
        return Map(
            "configVersion", this.SchemaVersion,
            "language", "en",
            "hotkeys", Map(
                "activeProfile", "default",
                "primaryModifiers", Map(
                    "default", "LAlt"
                ),
                "profiles", Map(
                    "default", Map(
                        "alt_tab", ["Alt + Tab"],
                        "layer_peeker", ["Alt + Ctrl"],
                        "legacy_peeker", ["LAlt + LButton"],
                        "move_window_prefix", ["LAlt + Shift"],
                        "open_settings", ["LAlt + I"],
                        "overview_toggle", ["LAlt + Space"],
                        "panic_key", ["LAlt + Insert"],
                        "pocket_cycle", ["LAlt + F"],
                        "pocket_summon", ["LAlt + V"],
                        "pocket_toggle_window", ["LAlt + C"],
                        "radial_menu", ["LAlt + MButton"],
                        "reload_script", ["LAlt + Ctrl + R"],
                        "window_close", ["LAlt + Q"],
                        "window_minimize", ["LAlt + A"],
                        "window_mouse_modifier", ["LAlt"],
                        "window_pin", ["LAlt + E"],
                        "window_move_left", ["LAlt + Left"],
                        "window_move_right", ["LAlt + Right"],
                        "window_move_up", ["LAlt + Up"],
                        "window_move_down", ["LAlt + Down"],
                        "window_resize_wider", ["LAlt + Ctrl + Right"],
                        "window_resize_narrower", ["LAlt + Ctrl + Left"],
                        "window_resize_taller", ["LAlt + Ctrl + Down"],
                        "window_resize_shorter", ["LAlt + Ctrl + Up"],
                        "workspace_move_1", ["LAlt + Shift + 1"],
                        "workspace_move_2", ["LAlt + Shift + 2"],
                        "workspace_move_3", ["LAlt + Shift + 3"],
                        "workspace_move_4", ["LAlt + Shift + 4"],
                        "workspace_move_5", ["LAlt + Shift + 5"],
                        "workspace_move_6", ["LAlt + Shift + 6"],
                        "workspace_move_7", ["LAlt + Shift + 7"],
                        "workspace_move_8", ["LAlt + Shift + 8"],
                        "workspace_move_9", ["LAlt + Shift + 9"],
                        "workspace_next", ["LAlt + X", "LAlt + WheelDown"],
                        "workspace_prev", ["LAlt + Z", "LAlt + WheelUp"],
                        "fullscreen_next", ["LAlt + G"],
                        "fullscreen_prev", ["LAlt + B"],
                        "workspace_switch_1", ["LAlt + 1"],
                        "workspace_switch_2", ["LAlt + 2"],
                        "workspace_switch_3", ["LAlt + 3"],
                        "workspace_switch_4", ["LAlt + 4"],
                        "workspace_switch_5", ["LAlt + 5"],
                        "workspace_switch_6", ["LAlt + 6"],
                        "workspace_switch_7", ["LAlt + 7"],
                        "workspace_switch_8", ["LAlt + 8"],
                        "workspace_switch_9", ["LAlt + 9"]
                    )
                )
            ),
            "general", Map(
                "osd", Map(
                    "fontSize", 13,
                    "position", "bottom_center",
                    "posYPercent", 82,
                    "hideDelayMs", 400
                ),
                "windowMover", Map(
                    "safeZone", 8,
                    "keyboardStep", 20,
                    "snapEnabled", true
                ),
                "autostart", Map(
                    "enabled", false
                ),
                "titleBar", Map(
                    "autoHide", true,
                    "darkTheme", true,
                    "triggerHeightMaximized", 10,
                    "triggerHeightFloating", 10,
                    "visibleHeight", 40
                ),
                "taskbar", Map(
                    "hideTaskList", false
                ),
                "altTab", Map(
                    "enabled", true,
                    "showWorkspaceBadge", true
                ),
                "pocket", Map(
                    "enabled", true
                ),
                "wheelSwitch", Map(
                    "deferUntilRelease", true,
                    "showStripHud", true,
                    "skipEmpty", false
                ),
                "peeker", Map(
                    "mode", "new",
                    "hoverAutoSelect", false,
                    "activateByModifierClick", false
                ),
                "fullscreenSwitch", Map(
                    "enabled", true,
                    "includeMaximized", false
                ),
                "radialMenu", Map(
                    "deadzonePx", 28,
                    "radiusPx", 132,
                    "maxWorkspaces", 8
                )
            ),
            "appearance", Map(
                "settingsTheme", "auto",
                "animationsEnabled", true,
                "animationDurationMs", 200,
                "colors", Map(
                    "workspaceBorderHover", "#0078D7",
                    "pocketTheme", "#FFDB58",
                    "windowDragPulse", "#0078D7",
                    "windowDragPulseWidth", 3,
                    "pocketWindowBorder", "#FFDB58",
                    "pocketBorderWidth", 2,
                    "snapPreview", "#0078D7"
                ),
                "overview", Map(
                    "design", "default",
                    "cornerRadius", 12,
                    "backgroundColor", "#000000",
                    "backgroundOpacity", 50,
                    "containerWidthPercent", 70,
                    "workspaceCardMinWidth", 240,
                    "appCardSize", 76,
                    "verticalPosition", 50,
                    "layoutByMonitor", Map()
                ),
                "osd", Map(
                    "backgroundColor", "#1A1A1A",
                    "backgroundOpacity", 100,
                    "textColor", "#FFFFFF",
                    "borderColor", "#3D3D3D",
                    "borderWidth", 1,
                    "borderTransparent", false,
                    "cornerRadius", 10
                ),
                "radialMenu", Map(
                    "backgroundColor", "#1A1A1A",
                    "backgroundOpacity", 94,
                    "fillOpacity", 100,
                    "textColor", "#FFFFFF",
                    "borderColor", "#3D3D3D",
                    "accentColor", "#0078D7"
                ),
                "pinnedBorder", Map(
                    "enabled", true,
                    "color", "#0078D7",
                    "width", 2,
                    "opacity", 90
                )
            ),
            "workspaces", Map(
                "maxWorkspacesPerMonitor", [8, 4, 4, 4]
            ),
            "rules", Map(
                "groupedProcesses", ["prismlauncher.exe"],
                "ignoreProcesses", [],
                "appAssignments", []
            )
        )
    }

    static Load() {
        defaultConfig := this.GetDefaultConfig()

        if FileExist(this.configPath) {
            try {
                raw := FileRead(this.configPath, "UTF-8")
                loaded := JSON.Load(raw)
                if (loaded is Map && loaded.Count > 0) {
                    loaded := this._NormalizeParsedJSON(loaded)
                    this._RepairArrayFields(loaded)
                    if (!loaded.Has("hotkeys") || !(loaded["hotkeys"] is Map) || !loaded["hotkeys"].Has("profiles")) {
                        loaded["hotkeys"] := defaultConfig["hotkeys"]
                    }
                    this._NormalizeActiveProfile(loaded)
                    migrated := this.Migrate(loaded)
                    this.configData := this._MergeMaps(defaultConfig, loaded)
                    this._RepairArrayFields(this.configData)
                    this._NormalizeActiveProfile(this.configData)
                    if (this.configData.Has("general") && (this.configData["general"] is Map)
                        && this.configData["general"].Has("fullscreenSwitch") && (this.configData["general"]["fullscreenSwitch"] is Map)
                        && this.configData["general"]["fullscreenSwitch"].Has("showOsd")) {
                        this.configData["general"]["fullscreenSwitch"].Delete("showOsd")
                    }
                    ; Rewrite the file once so the migrated layout is what the user
                    ; (and future migrations) actually see.
                    if (migrated)
                        this.Save()
                } else {
                    if (Trim(raw) != "" && IsSet(ErrorLogger))
                        ErrorLogger.Record("ConfigManager.Load: empty or invalid JSON in " this.configPath)
                    this.configData := defaultConfig
                }
            } catch as err {
                if (IsSet(ErrorLogger))
                    ErrorLogger.Record("ConfigManager.Load failed: " err.Message)
                this.configData := defaultConfig
            }
        } else {
            this.configData := defaultConfig
            this.Save()
        }

        this.ApplyToRuntime()
    }

    /**
     * Brings a config loaded from disk up to the current schema.
     * Returns true when the config was changed and should be saved back.
     *
     * Version 1 removes the duplicated top-level titleBar/altTab sections.
     */
    static Migrate(config) {
        changed := false
        version := 0
        if (config.Has("configVersion")) {
            try version := Integer(config["configVersion"])
        }

        this._NormalizeActiveProfile(config)

        if (version < 1) {
            ; The UI always wrote general.titleBar and runtime preferred it, so
            ; legacy values only fill the gaps (visibleHeight lived there).
            if this._AbsorbLegacySection(config, "titleBar", "general", "titleBar", false)
                changed := true
            ; Alt+Tab was read from the top-level section only, so it wins.
            if this._AbsorbLegacySection(config, "altTab", "general", "altTab", true)
                changed := true
        }

        if (version < 2 && this._RebindKeyboardDefaults(config))
            changed := true

        if (version < 3 && this._MigrateSnapSetting(config))
            changed := true

        if (version < 4 && this._MigrateRadialMenuDefault(config))
            changed := true

        if (version < 5 || version > this.SchemaVersion) {
            if (this._MigratePeekerV5(config))
                changed := true
            if (this._MigrateRadialAppearanceSnapshot(config))
                changed := true
        }

        if (!config.Has("configVersion") || version != this.SchemaVersion) {
            config["configVersion"] := this.SchemaVersion
            changed := true
        }

        return changed
    }

    static _NormalizeActiveProfile(config) {
        if (config is Map && config.Has("hotkeys") && config["hotkeys"] is Map && config["hotkeys"].Has("activeProfile"))
            config["hotkeys"]["activeProfile"] := String(config["hotkeys"]["activeProfile"])
    }

    static _ClampInt(val, minVal, maxVal, fallback) {
        try {
            if IsObject(val)
                return fallback
            if (val is String) {
                trimmed := Trim(val)
                if (trimmed == "" || !IsNumber(trimmed))
                    return fallback
                n := Round(Number(trimmed))
            } else if IsNumber(val) {
                n := Round(Number(val))
            } else {
                return fallback
            }
        } catch {
            return fallback
        }
        return Min(maxVal, Max(minVal, n))
    }

    static NormalizeOverviewLayout(raw, fallback := 0) {
        srcMap := (raw is Map) ? raw : Map()
        fb := (fallback is Map) ? fallback : Map()
        defW := this._ClampInt(fb.Has("containerWidthPercent") ? fb["containerWidthPercent"] : "", 35, 96, 70)
        defWs := this._ClampInt(fb.Has("workspaceCardMinWidth") ? fb["workspaceCardMinWidth"] : "", 120, 480, 240)
        defApp := this._ClampInt(fb.Has("appCardSize") ? fb["appCardSize"] : "", 44, 160, 76)
        defPos := this._ClampInt(fb.Has("verticalPosition") ? fb["verticalPosition"] : "", 0, 100, 50)
        return Map(
            "containerWidthPercent", this._ClampInt(srcMap.Has("containerWidthPercent") ? srcMap["containerWidthPercent"] : "", 35, 96, defW),
            "workspaceCardMinWidth", this._ClampInt(srcMap.Has("workspaceCardMinWidth") ? srcMap["workspaceCardMinWidth"] : "", 120, 480, defWs),
            "appCardSize", this._ClampInt(srcMap.Has("appCardSize") ? srcMap["appCardSize"] : "", 44, 160, defApp),
            "verticalPosition", this._ClampInt(srcMap.Has("verticalPosition") ? srcMap["verticalPosition"] : "", 0, 100, defPos)
        )
    }

    static _CloneOverviewBase(overviewCfg := 0) {
        rawOv := (overviewCfg is Map) ? overviewCfg : this.Get("appearance.overview", Map())
        ov := (rawOv is Map) ? rawOv.Clone() : Map()
        if (!ov.Has("design"))
            ov["design"] := "default"
        if (!ov.Has("cornerRadius"))
            ov["cornerRadius"] := 12
        if (!ov.Has("backgroundColor"))
            ov["backgroundColor"] := "#000000"
        if (!ov.Has("backgroundOpacity"))
            ov["backgroundOpacity"] := 50
        baseLayout := this.NormalizeOverviewLayout(ov)
        for lk, lv in baseLayout
            ov[lk] := lv
        byMon := Map()
        if (ov.Has("layoutByMonitor") && ov["layoutByMonitor"] is Map) {
            for mk, mv in ov["layoutByMonitor"] {
                if (mv is Map)
                    byMon[String(mk)] := mv.Clone()
            }
        }
        ov["layoutByMonitor"] := byMon
        return ov
    }

    static GetOverviewLayoutForMonitor(monIdx, overviewCfg := 0) {
        rawOv := (overviewCfg is Map) ? overviewCfg : this.Get("appearance.overview", Map())
        ov := (rawOv is Map) ? rawOv : Map()
        baseLayout := this.NormalizeOverviewLayout(ov)
        if (!ov.Has("layoutByMonitor") || !(ov["layoutByMonitor"] is Map))
            return baseLayout
        byMon := ov["layoutByMonitor"]
        monKey := String(Integer(monIdx))
        if (byMon.Has(monKey) && byMon[monKey] is Map)
            return this.NormalizeOverviewLayout(byMon[monKey], baseLayout)
        numKey := Integer(monIdx)
        if (byMon.Has(numKey) && byMon[numKey] is Map)
            return this.NormalizeOverviewLayout(byMon[numKey], baseLayout)
        return baseLayout
    }

    static SetOverviewLayoutForMonitor(monIdx, layoutMap) {
        safeMon := Max(1, Integer(monIdx))
        ov := this._CloneOverviewBase()
        baseLayout := this.NormalizeOverviewLayout(ov)
        monKey := String(safeMon)
        existing := ov["layoutByMonitor"].Has(monKey) && (ov["layoutByMonitor"][monKey] is Map)
            ? this.NormalizeOverviewLayout(ov["layoutByMonitor"][monKey], baseLayout)
            : baseLayout
        ov["layoutByMonitor"][monKey] := this.NormalizeOverviewLayout(layoutMap, existing)
        this.Set("appearance.overview", ov)
    }

    static SetOverviewLayoutsByMonitor(draftsMap) {
        if !(draftsMap is Map) || draftsMap.Count == 0
            return
        ov := this._CloneOverviewBase()
        baseLayout := this.NormalizeOverviewLayout(ov)
        for mk, mv in draftsMap {
            if !IsNumber(mk) || !(mv is Map)
                continue
            safeMon := Max(1, Integer(mk))
            ov["layoutByMonitor"][String(safeMon)] := this.NormalizeOverviewLayout(mv, baseLayout)
        }
        this.Set("appearance.overview", ov)
    }

    static _NormalizeHex(hex, fallback := "#1A1A1A") {
        s := Trim(String(hex))
        if (SubStr(s, 1, 1) == "#")
            s := SubStr(s, 2)
        if !RegExMatch(s, "^[0-9A-Fa-f]{6}$")
            return fallback
        return "#" StrUpper(s)
    }

    static _DedupeLAltAltShortcut(sc) {
        s := Trim(String(sc))
        if (s == "")
            return String(sc)
        parts := StrSplit(s, "+")
        tokens := []
        hasLAlt := false
        hasAlt := false
        for part in parts {
            t := Trim(part)
            if (t == "")
                continue
            low := StrLower(t)
            if (low == "lalt")
                hasLAlt := true
            else if (low == "alt")
                hasAlt := true
            tokens.Push(t)
        }
        if !(hasLAlt && hasAlt)
            return String(sc)
        deduped := []
        for t in tokens {
            if (StrLower(t) == "alt")
                continue
            deduped.Push(t)
        }
        out := ""
        for idx, t in deduped
            out .= (idx > 1 ? " + " : "") t
        return out
    }

    static _MigratePeekerV5(config) {
        changed := false

        if (!config.Has("general") || !(config["general"] is Map)) {
            config["general"] := Map()
            changed := true
        }
        gen := config["general"]
        if (!gen.Has("peeker") || !(gen["peeker"] is Map)) {
            gen["peeker"] := Map()
            changed := true
        }
        peeker := gen["peeker"]
        mode := peeker.Has("mode") ? StrLower(Trim(String(peeker["mode"]))) : ""
        if (mode != "new" && mode != "legacy") {
            peeker["mode"] := "new"
            changed := true
        } else if (peeker["mode"] !== mode) {
            peeker["mode"] := mode
            changed := true
        }

        if (!config.Has("hotkeys") || !(config["hotkeys"] is Map))
            return changed
        hotkeys := config["hotkeys"]
        if (!hotkeys.Has("profiles") || !(hotkeys["profiles"] is Map))
            return changed

        for _, pMap in hotkeys["profiles"] {
            if !(pMap is Map)
                continue

            if (pMap.Has("__PRIMARY_MODIFIER__")) {
                pMap.Delete("__PRIMARY_MODIFIER__")
                changed := true
            }

            if (!pMap.Has("layer_peeker")) {
                pMap["layer_peeker"] := ["Alt + Ctrl"]
                changed := true
            }

            if (!pMap.Has("legacy_peeker")) {
                legacyBinds := []
                if (pMap.Has("window_mouse_modifier")) {
                    wmm := pMap["window_mouse_modifier"]
                    if (wmm is Array) {
                        for m in wmm {
                            mTrim := Trim(String(m))
                            if (mTrim != "")
                                legacyBinds.Push(mTrim " + LButton")
                        }
                    } else if (wmm is Map) {
                        for _, m in wmm {
                            mTrim := Trim(String(m))
                            if (mTrim != "")
                                legacyBinds.Push(mTrim " + LButton")
                        }
                    } else {
                        mTrim := Trim(String(wmm))
                        if (mTrim != "")
                            legacyBinds.Push(mTrim " + LButton")
                    }
                }
                if (legacyBinds.Length == 0)
                    legacyBinds := ["LAlt + LButton"]
                pMap["legacy_peeker"] := legacyBinds
                changed := true
            }

            for actionKey, bindVal in pMap {
                if (bindVal is Array) {
                    for idx, sc in bindVal {
                        cleaned := this._DedupeLAltAltShortcut(sc)
                        if (cleaned != String(sc)) {
                            bindVal[idx] := cleaned
                            changed := true
                        }
                    }
                } else if (bindVal is String) {
                    cleaned := this._DedupeLAltAltShortcut(bindVal)
                    if (cleaned != bindVal) {
                        pMap[actionKey] := cleaned
                        changed := true
                    }
                }
            }
        }

        return changed
    }

    static _MigrateRadialAppearanceSnapshot(config) {
        changed := false
        if (!config.Has("appearance") || !(config["appearance"] is Map)) {
            config["appearance"] := Map()
            changed := true
        }
        appCfg := config["appearance"]

        if (!appCfg.Has("radialMenu") || !(appCfg["radialMenu"] is Map)) {
            osd := (appCfg.Has("osd") && appCfg["osd"] is Map) ? appCfg["osd"] : Map()
            colors := (appCfg.Has("colors") && appCfg["colors"] is Map) ? appCfg["colors"] : Map()

            bgColor := osd.Has("backgroundColor") ? this._NormalizeHex(osd["backgroundColor"], "#1A1A1A") : "#1A1A1A"
            textColor := osd.Has("textColor") ? this._NormalizeHex(osd["textColor"], "#FFFFFF") : "#FFFFFF"
            borderColor := osd.Has("borderColor") ? this._NormalizeHex(osd["borderColor"], "#3D3D3D") : "#3D3D3D"
            accentColor := colors.Has("workspaceBorderHover") ? this._NormalizeHex(colors["workspaceBorderHover"], "#0078D7") : "#0078D7"
            bgOpacity := osd.Has("backgroundOpacity") ? this._ClampInt(osd["backgroundOpacity"], 67, 94, 94) : 94

            appCfg["radialMenu"] := Map(
                "backgroundColor", bgColor,
                "backgroundOpacity", bgOpacity,
                "textColor", textColor,
                "borderColor", borderColor,
                "accentColor", accentColor
            )
            changed := true
        } else {
            radialMap := appCfg["radialMenu"]
            if (radialMap.Has("design")) {
                radialMap.Delete("design")
                changed := true
            }
        }

        return changed
    }

    static _MigrateRadialMenuDefault(config) {
        if (!config.Has("hotkeys") || !(config["hotkeys"] is Map))
            return false
        hotkeys := config["hotkeys"]
        if (!hotkeys.Has("profiles") || !(hotkeys["profiles"] is Map))
            return false

        primaryMods := (hotkeys.Has("primaryModifiers") && hotkeys["primaryModifiers"] is Map)
            ? hotkeys["primaryModifiers"]
            : Map()

        changed := false
        for profileName, profile in hotkeys["profiles"] {
            if !(profile is Map)
                continue
            pm := (primaryMods.Has(profileName) && Trim(String(primaryMods[profileName])) != "")
                ? Trim(String(primaryMods[profileName]))
                : "NumLock"
            oldPocket := [pm " + MButton"]
            newPocket := [pm " + V"]
            if (profile.Has("pocket_summon") && this._SameList(profile["pocket_summon"], oldPocket)) {
                profile["pocket_summon"] := newPocket
                changed := true
            }
            if (!profile.Has("radial_menu")) {
                profile["radial_menu"] := [pm " + MButton"]
                changed := true
            }
        }
        return changed
    }

    static _MigrateSnapSetting(config) {
        if (!config.Has("general") || !(config["general"] is Map))
            return false
        gen := config["general"]
        if (!gen.Has("windowMover") || !(gen["windowMover"] is Map))
            return false
        wm := gen["windowMover"]
        changed := false
        if wm.Has("snapMode") {
            if !wm.Has("snapEnabled")
                wm["snapEnabled"] := true
            wm.Delete("snapMode")
            changed := true
        }
        return changed
    }

    static _RebindKeyboardDefaults(config) {
        if (!config.Has("hotkeys") || !(config["hotkeys"] is Map))
            return false
        hotkeys := config["hotkeys"]
        if (!hotkeys.Has("profiles") || !(hotkeys["profiles"] is Map))
            return false

        changed := false
        for profileName, profile in hotkeys["profiles"] {
            if !(profile is Map)
                continue
            for actionKey, oldValue in this.OldKeyboardBinds {
                if !profile.Has(actionKey) || !this._SameList(profile[actionKey], oldValue)
                    continue
                profile[actionKey] := this._CloneList(this.NewKeyboardBinds[actionKey])
                changed := true
            }
        }
        return changed
    }

    static _SameList(a, b) {
        if !(a is Array) || !(b is Array) || a.Length != b.Length
            return false
        Loop a.Length {
            if (a[A_Index] != b[A_Index])
                return false
        }
        return true
    }

    static _CloneList(list) {
        copy := []
        for value in list
            copy.Push(value)
        return copy
    }

    static _AbsorbLegacySection(config, legacyKey, parentKey, targetKey, override) {
        if (!config.Has(legacyKey) || !(config[legacyKey] is Map))
            return false

        legacy := config[legacyKey]
        if (!config.Has(parentKey) || !(config[parentKey] is Map))
            config[parentKey] := Map()

        parent := config[parentKey]
        if (!parent.Has(targetKey) || !(parent[targetKey] is Map))
            parent[targetKey] := Map()

        target := parent[targetKey]
        for key, value in legacy {
            if (override || !target.Has(key))
                target[key] := value
        }

        config.Delete(legacyKey)
        return true
    }

    static Save(newConfigMap := "", changedKey := "") {
        if (newConfigMap is Map)
            this.configData := newConfigMap

        try {
            this.configData := this._NormalizeParsedJSON(this.configData)
            this._RepairArrayFields(this.configData)
            jsonStr := JSON.Dump(this.configData, "  ")
            ; Write next to the target first: a crash must not leave the user
            ; with a half-written config, especially during schema migrations.
            tempPath := this.configPath ".tmp"
            if FileExist(tempPath)
                FileDelete(tempPath)
            FileAppend(jsonStr, tempPath, "UTF-8-RAW")
            FileMove(tempPath, this.configPath, true)
            this.ApplyToRuntime(changedKey)
            return true
        } catch {
            return false
        }
    }

    static ExportToFile(path) {
        try {
            if FileExist(path)
                FileDelete(path)
            FileAppend(JSON.Dump(this.configData, "  "), path, "UTF-8-RAW")
            return true
        } catch {
            return false
        }
    }

    /**
     * Validates imported JSON, migrates it and fills in missing defaults.
     * Throws when the payload is not a config object.
     */
    static PrepareImported(data) {
        if !(data is Map)
            throw ValueError("Config must be a JSON object")

        data := this._NormalizeParsedJSON(data)
        this._RepairArrayFields(data)
        this.Migrate(data)

        defaultCfg := this.GetDefaultConfig()
        if (!data.Has("hotkeys") || !(data["hotkeys"] is Map))
            data["hotkeys"] := defaultCfg["hotkeys"]
        merged := this._MergeMaps(defaultCfg, data)
        this._RepairArrayFields(merged)
        this._NormalizeActiveProfile(merged)
        return merged
    }

    static Get(keyPath, defaultVal := "") {
        keys := StrSplit(keyPath, ".")
        curr := this.configData
        for k in keys {
            if (curr is Map && curr.Has(k))
                curr := curr[k]
            else
                return defaultVal
        }
        return curr
    }

    static Set(keyPath, val) {
        if (keyPath == "hotkeys.activeProfile")
            val := String(val)
        keys := StrSplit(keyPath, ".")
        curr := this.configData
        lastIdx := keys.Length
        for i, k in keys {
            if (i == lastIdx) {
                curr[k] := val
            } else {
                if (!curr.Has(k) || !(curr[k] is Map))
                    curr[k] := Map()
                curr := curr[k]
            }
        }
        this.Save("", keyPath)
    }

    static ApplyToRuntime(changedKey := "") {
        global Rules, maxWorkspacesPerMon, triggerHeightMaximized, triggerHeightFloating, titleBarVisibleHeight, titleBarInfo

        if this.configData.Has("workspaces") && this.configData["workspaces"].Has("maxWorkspacesPerMonitor") {
            maxList := this.configData["workspaces"]["maxWorkspacesPerMonitor"]
            if (maxList is Array)
                maxWorkspacesPerMon := maxList
        }

        if this.configData.Has("general") && this.configData["general"].Has("titleBar") {
            tb := this.configData["general"]["titleBar"]
            if tb.Has("triggerHeightMaximized")
                triggerHeightMaximized := tb["triggerHeightMaximized"]
            if tb.Has("triggerHeightFloating")
                triggerHeightFloating := tb["triggerHeightFloating"]
            if tb.Has("visibleHeight")
                titleBarVisibleHeight := tb["visibleHeight"]
            
            if tb.Has("autoHide") && !tb["autoHide"] {
                for hwnd, info in titleBarInfo {
                    if (info.hidden && WinExist("ahk_id " hwnd))
                        ShowTitleBar(hwnd, info)
                }
            }
            if tb.Has("darkTheme") {
                isDark := tb["darkTheme"]
                for hwnd, info in titleBarInfo {
                    if WinExist("ahk_id " hwnd) && info.eligible {
                        info.themedActive := -1
                        ApplyTitleBarTheme(hwnd, WinActive("ahk_id " hwnd))
                    }
                }
            }
        }

        if this.configData.Has("general") && this.configData["general"].Has("taskbar") {
            tbSettings := this.configData["general"]["taskbar"]
            if tbSettings.Has("hideTaskList") {
                this.ApplyTaskbarVisibility(tbSettings["hideTaskList"])
            }
        }

        if this.configData.Has("appearance") {
            appConf := this.configData["appearance"]
            if appConf.Has("colors") && (appConf["colors"] is Map) {
                cols := appConf["colors"]
                if cols.Has("pocketWindowBorder") {
                    PocketManager.borderColor := StrReplace(cols["pocketWindowBorder"], "#", "")
                }
                if cols.Has("pocketBorderWidth") {
                    PocketManager.borderWidth := Integer(cols["pocketBorderWidth"])
                }
            }
        }

        if this.configData.Has("rules") {
            r := this.configData["rules"]
            if r.Has("groupedProcesses") && (r["groupedProcesses"] is Array) {
                Rules.groupedProcesses := Map()
                for p in r["groupedProcesses"]
                    Rules.groupedProcesses[StrLower(p)] := true
            }
            if r.Has("ignoreProcesses") && (r["ignoreProcesses"] is Array) {
                Rules.ignoreProcesses := Map()
                for p in r["ignoreProcesses"]
                    Rules.ignoreProcesses[StrLower(p)] := true
            }
            if r.Has("appAssignments") && (r["appAssignments"] is Array) {
                Rules.appAssignments := AppRules.SanitizeList(r["appAssignments"])
            } else {
                Rules.appAssignments := []
            }
        }

        if (!PocketManager.IsEnabled())
            PocketManager.DisableRuntime()
        if (IsSet(PinnedBorderManager))
            PinnedBorderManager.ApplyConfig(changedKey)
    }

    static ApplyTaskbarVisibility(hideTaskList) {
        try {
            if WinExist("ahk_class Shell_TrayWnd") {
                if (hideTaskList)
                    ControlHide("MSTaskListWClass1", "ahk_class Shell_TrayWnd")
                else
                    ControlShow("MSTaskListWClass1", "ahk_class Shell_TrayWnd")
            }
            for sHwnd in WinGetList("ahk_class Shell_SecondaryTrayWnd") {
                if (hideTaskList)
                    ControlHide("MSTaskListWClass1", "ahk_id " sHwnd)
                else
                    ControlShow("MSTaskListWClass1", "ahk_id " sHwnd)
            }
        }
    }

    static _NormalizeParsedJSON(node) {
        if (node is Array) {
            newArr := []
            for item in node
                newArr.Push(this._NormalizeParsedJSON(item))
            return newArr
        }
        if !(node is Map)
            return node

        isIndexedList := (node.Count > 0)
        Loop node.Count {
            if !node.Has(String(A_Index - 1)) {
                isIndexedList := false
                break
            }
        }

        if (isIndexedList) {
            arr := []
            Loop node.Count {
                val := node[String(A_Index - 1)]
                arr.Push(this._NormalizeParsedJSON(val))
            }
            return arr
        }

        normalizedMap := Map()
        for k, v in node
            normalizedMap[k] := this._NormalizeParsedJSON(v)
        return normalizedMap
    }

    static _RepairArrayFields(config) {
        if !(config is Map)
            return
        ; Earlier JSON.Load builds persisted empty JSON arrays as {} because
        ; IE's htmlfile lacks Function.prototype.name. Repair known array keys
        ; in memory so legacy configs recover without silently overwriting disk.
        if (config.Has("hotkeys") && (config["hotkeys"] is Map)
            && config["hotkeys"].Has("profiles") && (config["hotkeys"]["profiles"] is Map)) {
            for _, pMap in config["hotkeys"]["profiles"] {
                if !(pMap is Map)
                    continue
                for actKey, actVal in pMap {
                    if (actVal is Map) && actVal.Count == 0
                        pMap[actKey] := []
                }
            }
        }
        if (config.Has("rules") && (config["rules"] is Map)) {
            r := config["rules"]
            for rk in ["groupedProcesses", "ignoreProcesses", "appAssignments"] {
                if (r.Has(rk) && (r[rk] is Map) && r[rk].Count == 0)
                    r[rk] := []
            }
        }
        if (config.Has("workspaces") && (config["workspaces"] is Map)) {
            wsCfg := config["workspaces"]
            if (wsCfg.Has("maxWorkspacesPerMonitor") && (wsCfg["maxWorkspacesPerMonitor"] is Map) && wsCfg["maxWorkspacesPerMonitor"].Count == 0)
                wsCfg["maxWorkspacesPerMonitor"] := [8, 4, 4, 4]
        }
    }

    static _MergeMaps(target, source) {
        merged := Map()
        for k, v in target
            merged[k] := v
        for k, v in source {
            if (merged.Has(k) && (merged[k] is Map) && (v is Map))
                merged[k] := this._MergeMaps(merged[k], v)
            else
                merged[k] := v
        }
        return merged
    }
}
