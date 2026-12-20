#Requires AutoHotkey v2.0
#Warn All, Off
#SingleInstance Force

OnError(OnTestError)
OnTestError(err, mode) {
    msg := "ERROR: " err.Message " at " err.File ":" err.Line "`n"
    try FileAppend(msg, "**")
    try FileDelete(A_ScriptDir "\last-run.txt")
    try FileAppend("FAIL - " msg, A_ScriptDir "\last-run.txt", "UTF-8-RAW")
    ExitApp(1)
}

; Minimal test runner for logic that does not need a GUI.
; Run:  AutoHotkey64.exe tests\run.ahk
; Exit: 0 = all passed, 1 = failures
;
; Only pure code is covered. Anything touching Win32, WebView2 or the registry
; stays untested here and is verified by hand.

#Include ..\Lib\JSON.ahk
#Include ..\core\Globals.ahk
#Include ..\core\App.ahk
#Include ..\core\ErrorLogger.ahk
#Include ..\core\Autostart.ahk
#Include ..\core\Theme.ahk
#Include ..\core\ConfigManager.ahk
#Include ..\core\CaptureEngine.ahk
#Include ..\modules\Workspaces\WindowMover.ahk
#Include ..\modules\Workspaces\WorkspaceManager.ahk
#Include ..\modules\Workspaces\PocketManager.ahk
#Include ..\modules\AltTab\CrossWorkspaceAltTab.ahk
#Include ..\modules\Workspaces\WheelSwitcher.ahk
#Include ..\modules\Workspaces\RadialMenu.ahk
#Include ..\modules\Workspaces\AppRules.ahk
#Include ..\modules\Overview\OverviewController.ahk
#Include ..\input\HotkeyManager.ahk

global gRun := 0
global gFail := 0
global gOut := ""

AssertEq(name, actual, expected) {
    global gRun, gFail, gOut
    gRun++
    if (actual == expected)
        return
    gFail++
    gOut .= "FAIL " name ": got " FormatValue(actual) ", expected " FormatValue(expected) "`n"
}

AssertTrue(name, condition) {
    AssertEq(name, condition ? 1 : 0, 1)
}

FormatValue(value) {
    if (value is Map)
        return "Map(" value.Count ")"
    if (value is Array)
        return "Array(" value.Length ")"
    return "[" Type(value) "] " String(value)
}

SetSafeZone(value) {
    ConfigManager.configData := Map("general", Map("windowMover", Map("safeZone", value)))
}

; ---------------------------------------------------------------- SafeZonePx

ConfigManager.configData := Map()
AssertEq("safe zone default", WindowMover.SafeZonePx(), 8)

SetSafeZone(15)
AssertEq("safe zone configured", WindowMover.SafeZonePx(), 15)

SetSafeZone(0)
AssertEq("safe zone clamps low", WindowMover.SafeZonePx(), 1)

SetSafeZone(1000)
AssertEq("safe zone clamps high", WindowMover.SafeZonePx(), 100)

SetSafeZone("abc")
AssertEq("safe zone falls back on garbage", WindowMover.SafeZonePx(), 8)

SetSafeZone(7.9)
AssertEq("safe zone truncates fractions", WindowMover.SafeZonePx(), 7)

SetKeyboardStep(value) {
    ConfigManager.configData := Map("general", Map("windowMover", Map("keyboardStep", value)))
}

ConfigManager.configData := Map()
AssertEq("keyboard step default", WindowMover.KeyboardStepPx(), 20)

SetKeyboardStep(35)
AssertEq("keyboard step configured", WindowMover.KeyboardStepPx(), 35)

SetKeyboardStep(0)
AssertEq("keyboard step clamps low", WindowMover.KeyboardStepPx(), 1)

SetKeyboardStep(1000)
AssertEq("keyboard step clamps high", WindowMover.KeyboardStepPx(), 200)

SetKeyboardStep("abc")
AssertEq("keyboard step falls back on garbage", WindowMover.KeyboardStepPx(), 20)

SetSnapEnabled(value) {
    ConfigManager.configData := Map("general", Map("windowMover", Map("snapEnabled", value)))
}

ConfigManager.configData := Map()
AssertTrue("snap enabled default is true", WindowMover.SnapEnabled())

SetSnapEnabled(false)
AssertTrue("snap enabled false", !WindowMover.SnapEnabled())

SetSnapEnabled(0)
AssertTrue("snap enabled 0", !WindowMover.SnapEnabled())

SetSnapEnabled(true)
AssertTrue("snap enabled true", WindowMover.SnapEnabled())

SetSnapEnabled("true")
AssertTrue("snap enabled string true", WindowMover.SnapEnabled())

SetSnapEnabled("false")
AssertTrue("snap enabled string false", !WindowMover.SnapEnabled())

SetSnapPreviewColor(value) {
    ConfigManager.configData := Map("appearance", Map("colors", Map("snapPreview", value)))
}

ConfigManager.configData := Map()
AssertEq("snap preview color default", SnapPreview.ColorHex(), "0078D7")

SetSnapPreviewColor("#ff5500")
AssertEq("snap preview color strips hash and uppercases", SnapPreview.ColorHex(), "FF5500")

SetSnapPreviewColor("12ab34")
AssertEq("snap preview color accepts bare hex", SnapPreview.ColorHex(), "12AB34")

SetSnapPreviewColor("not-a-color")
AssertEq("snap preview color falls back on invalid", SnapPreview.ColorHex(), "0078D7")

; ------------------------------------------------------------------ Get paths

ConfigManager.configData := Map("general", Map("windowMover", Map("safeZone", 12)))
AssertEq("Get nested value", ConfigManager.Get("general.windowMover.safeZone"), 12)
AssertEq("Get missing leaf uses default", ConfigManager.Get("general.windowMover.missing", "fallback"), "fallback")
AssertEq("Get missing branch uses default", ConfigManager.Get("general.nope.deeper", -1), -1)
AssertEq("Get through scalar uses default", ConfigManager.Get("general.windowMover.safeZone.deeper", -1), -1)

; ---------------------------------------------------------------- MergeMaps

base := Map(
    "scalar", 1,
    "nested", Map("keep", 1, "replace", 2),
    "list", [1, 2, 3]
)
override := Map(
    "scalar", 9,
    "nested", Map("replace", 5),
    "list", [7]
)
merged := ConfigManager._MergeMaps(base, override)

AssertEq("merge overrides scalar", merged["scalar"], 9)
AssertEq("merge keeps missing nested key", merged["nested"]["keep"], 1)
AssertEq("merge overrides nested key", merged["nested"]["replace"], 5)
AssertEq("merge replaces arrays", JSON.Dump(merged["list"]), "[7]")
AssertEq("merge does not mutate defaults", base["scalar"], 1)
AssertEq("merge does not mutate default nested", base["nested"]["replace"], 2)

; --------------------------------------------------------- NormalizeParsedJSON

list := ConfigManager._NormalizeParsedJSON(Map("0", "a", "1", "b"))
AssertTrue("indexed map becomes array", list is Array)
AssertEq("array content preserved", JSON.Dump(list), '["a", "b"]')

obj := ConfigManager._NormalizeParsedJSON(Map("key", Map("0", 1)))
AssertTrue("named map stays map", obj is Map)
AssertTrue("nested indexed map becomes array", obj["key"] is Array)

AssertEq("scalars pass through", ConfigManager._NormalizeParsedJSON(5), 5)

; ----------------------------------------------------------------- Migration

legacy := Map(
    "altTab", Map("enabled", 0),
    "general", Map(
        "altTab", Map("enabled", 1),
        "titleBar", Map("triggerHeightMaximized", 12)
    ),
    "titleBar", Map("triggerHeightMaximized", 10, "visibleHeight", 55)
)
AssertTrue("legacy config reports migration", ConfigManager.Migrate(legacy))
AssertTrue("top-level titleBar removed", !legacy.Has("titleBar"))
AssertTrue("top-level altTab removed", !legacy.Has("altTab"))
AssertEq("legacy altTab wins over general", legacy["general"]["altTab"]["enabled"], 0)
AssertEq("general titleBar wins over legacy", legacy["general"]["titleBar"]["triggerHeightMaximized"], 12)
AssertEq("visibleHeight moved to general", legacy["general"]["titleBar"]["visibleHeight"], 55)
AssertEq("schema version stamped", legacy["configVersion"], ConfigManager.SchemaVersion)
AssertTrue("second migration run is a no-op", !ConfigManager.Migrate(legacy))

; Schema 2 rebinds the keyboard defaults, but only where the old default is intact.
v1 := Map(
    "configVersion", 1,
    "hotkeys", Map("profiles", Map(
        "default", Map(
            "window_move_left", ["NumLock + Alt + Left"],
            "window_close", ["NumLock + Q"]
        ),
        "custom", Map(
            "window_move_left", ["Ctrl + Shift + L"]
        )
    ))
)
AssertTrue("keyboard bindings migrate", ConfigManager.Migrate(v1))
AssertEq("old default rebound", JSON.Dump(v1["hotkeys"]["profiles"]["default"]["window_move_left"]), '["NumLock + Left"]')
AssertEq("custom binding kept", JSON.Dump(v1["hotkeys"]["profiles"]["custom"]["window_move_left"]), '["Ctrl + Shift + L"]')
AssertEq("other bindings kept", JSON.Dump(v1["hotkeys"]["profiles"]["default"]["window_close"]), '["NumLock + Q"]')
AssertEq("version bumped to current schema", v1["configVersion"], ConfigManager.SchemaVersion)
AssertTrue("rebind migration is idempotent", !ConfigManager.Migrate(v1))

; Schema 3 replaces snapMode with snapEnabled.
v2 := Map(
    "configVersion", 2,
    "general", Map("windowMover", Map("safeZone", 8, "snapMode", "custom"))
)
AssertTrue("snapMode config migrates", ConfigManager.Migrate(v2))
AssertTrue("snapMode removed on migration", !v2["general"]["windowMover"].Has("snapMode"))
AssertTrue("snapEnabled added on migration", v2["general"]["windowMover"]["snapEnabled"] == true)
AssertEq("version bumped to schema 3", v2["configVersion"], ConfigManager.SchemaVersion)
AssertTrue("snap migration is idempotent", !ConfigManager.Migrate(v2))

; ------------------------------------------------------------------- Import

imported := ConfigManager.PrepareImported(Map(
    "general", Map("windowMover", Map("safeZone", 33))
))
AssertEq("import keeps provided values", imported["general"]["windowMover"]["safeZone"], 33)
AssertEq("import fills missing defaults", imported["general"]["windowMover"]["keyboardStep"], 20)
AssertEq("import stamps schema version", imported["configVersion"], ConfigManager.SchemaVersion)
AssertTrue("import provides default hotkeys", imported["hotkeys"]["profiles"]["default"].Has("window_move_left"))

importError := ""
try {
    ConfigManager.PrepareImported("not a config")
} catch as e {
    importError := e.Message
}
AssertTrue("import rejects non-object payloads", importError != "")

legacyImport := ConfigManager.PrepareImported(Map(
    "titleBar", Map("visibleHeight", 77),
    "general", Map()
))
AssertEq("import migrates legacy sections", legacyImport["general"]["titleBar"]["visibleHeight"], 77)
AssertTrue("import drops legacy titleBar", !legacyImport.Has("titleBar"))

ConfigManager.configData := Map("probe", 1)
exportPath := A_ScriptDir "\tmp-export.json"
AssertTrue("export writes a file", ConfigManager.ExportToFile(exportPath))
AssertTrue("export contains config data", InStr(FileRead(exportPath, "UTF-8"), '"probe"') > 0)
try FileDelete(exportPath)

; ---------------------------------------------------------------- Snap zones

zone := ComputeSnapZone(10, 10, 0, 0, 1000, 800, 20)
AssertEq("snap top-left kind", zone["kind"], "top_left")
AssertEq("snap top-left x", zone["x"], 0)
AssertEq("snap top-left y", zone["y"], 0)
AssertEq("snap top-left width", zone["w"], 500)
AssertEq("snap top-left height", zone["h"], 400)

zone := ComputeSnapZone(990, 10, 0, 0, 1000, 800, 20)
AssertEq("snap top-right kind", zone["kind"], "top_right")
AssertEq("snap top-right x", zone["x"], 500)
AssertEq("snap top-right width", zone["w"], 500)

zone := ComputeSnapZone(10, 790, 0, 0, 1000, 800, 20)
AssertEq("snap bottom-left kind", zone["kind"], "bottom_left")
AssertEq("snap bottom-left y", zone["y"], 400)

zone := ComputeSnapZone(990, 790, 0, 0, 1000, 800, 20)
AssertEq("snap bottom-right kind", zone["kind"], "bottom_right")
AssertEq("snap bottom-right x", zone["x"], 500)
AssertEq("snap bottom-right y", zone["y"], 400)

zone := ComputeSnapZone(500, 5, 0, 0, 1000, 800, 20)
AssertEq("snap top edge maximises", zone["kind"], "max")
AssertEq("snap top edge height", zone["h"], 800)

zone := ComputeSnapZone(5, 400, 0, 0, 1000, 800, 20)
AssertEq("snap left half", zone["kind"], "left")
AssertEq("snap left half width", zone["w"], 500)

zone := ComputeSnapZone(995, 400, 0, 0, 1000, 800, 20)
AssertEq("snap right half", zone["kind"], "right")

AssertEq("no snap on bottom centre", Type(ComputeSnapZone(500, 795, 0, 0, 1000, 800, 20)), "Integer")
AssertEq("no snap in the middle", Type(ComputeSnapZone(500, 400, 0, 0, 1000, 800, 20)), "Integer")
AssertEq("no snap on a degenerate monitor", Type(ComputeSnapZone(0, 0, 0, 0, 0, 0, 20)), "Integer")

; ----------------------------------------------------- Native Aero Snap keys

AssertEq("native keys for left half", JSON.Dump(NativeSnapKeys(Map("kind", "left"))), '["Left"]')
AssertEq("native keys for right half", JSON.Dump(NativeSnapKeys(Map("kind", "right"))), '["Right"]')
AssertEq("native keys for maximize", JSON.Dump(NativeSnapKeys(Map("kind", "max"))), '["Up"]')
AssertEq("native keys for top-left", JSON.Dump(NativeSnapKeys(Map("kind", "top_left"))), '["Left", "Up"]')
AssertEq("native keys for bottom-left", JSON.Dump(NativeSnapKeys(Map("kind", "bottom_left"))), '["Left", "Down"]')
AssertEq("native keys for top-right", JSON.Dump(NativeSnapKeys(Map("kind", "top_right"))), '["Right", "Up"]')
AssertEq("native keys for bottom-right", JSON.Dump(NativeSnapKeys(Map("kind", "bottom_right"))), '["Right", "Down"]')
AssertEq("no native keys for unknown kind", NativeSnapKeys(Map("kind", "bottom")).Length, 0)
AssertEq("no native keys without a zone", NativeSnapKeys(0).Length, 0)

AssertEq("send sequence wraps Win around single arrow",
    BuildSnapSendSequence(["Left"]),
    "{LCtrl up}{RCtrl up}{LAlt up}{RAlt up}{LShift up}{RShift up}{LWin down}{Left}{LWin up}")
AssertEq("send sequence wraps Win around corner arrows",
    BuildSnapSendSequence(["Right", "Down"]),
    "{LCtrl up}{RCtrl up}{LAlt up}{RAlt up}{LShift up}{RShift up}{LWin down}{Right}{Down}{LWin up}")
AssertEq("empty send sequence for empty keys", BuildSnapSendSequence([]), "")

; -------------------------------------------------------- Pinning exclusions

; Terminal hosts pin like any other floating window: LayerPeeker already treats
; them as floating, so the pin hotkey must reach them as well.
AssertTrue("Windows Terminal stays pinnable", !IsPinningExcludedClass("cascadia_hosting_window_class"))
AssertTrue("console hosts stay pinnable", !IsPinningExcludedClass("consolewindowclass"))
AssertTrue("third-party terminals stay pinnable", !IsPinningExcludedClass("org.wezfurlong.wezterm"))
AssertTrue("task manager is never pinned", IsPinningExcludedClass("taskmanagerwindow"))
AssertTrue("screen clipping overlay is never pinned", IsPinningExcludedClass("screenclippinghost"))

defaults := ConfigManager.GetDefaultConfig()
AssertTrue("defaults carry configVersion", defaults.Has("configVersion"))
AssertTrue("defaults have no legacy titleBar", !defaults.Has("titleBar"))
AssertTrue("defaults have no legacy altTab", !defaults.Has("altTab"))
AssertEq("visibleHeight lives in general", defaults["general"]["titleBar"]["visibleHeight"], 40)
AssertTrue("keyboard step default", defaults["general"]["windowMover"]["keyboardStep"] == 20)
AssertTrue("snap enabled default is true", defaults["general"]["windowMover"]["snapEnabled"] == true)
AssertEq("snap preview default color is blue", defaults["appearance"]["colors"]["snapPreview"], "#0078D7")
AssertTrue("autostart default is off", !defaults["general"]["autostart"]["enabled"])

keyboardActions := [
    "window_move_left", "window_move_right", "window_move_up", "window_move_down",
    "window_resize_wider", "window_resize_narrower", "window_resize_taller", "window_resize_shorter"
]
defaultBinds := defaults["hotkeys"]["profiles"]["default"]
for actionKey in keyboardActions
    AssertTrue("default binding " actionKey, defaultBinds.Has(actionKey) && defaultBinds[actionKey].Length > 0)

AssertEq("overview toggle default", JSON.Dump(defaultBinds["overview_toggle"]), '["LAlt + Space"]')
AssertEq("move left default", JSON.Dump(defaultBinds["window_move_left"]), '["LAlt + Left"]')
AssertEq("move down default", JSON.Dump(defaultBinds["window_move_down"]), '["LAlt + Down"]')
AssertEq("resize wider default", JSON.Dump(defaultBinds["window_resize_wider"]), '["LAlt + Ctrl + Right"]')
AssertEq("resize shorter default", JSON.Dump(defaultBinds["window_resize_shorter"]), '["LAlt + Ctrl + Up"]')

settingsJs := FileRead(A_ScriptDir "\..\web\js\settings.js", "UTF-8")
for actionKey in keyboardActions
    AssertTrue("settings list " actionKey, InStr(settingsJs, '"' actionKey '"') > 0)

settingsHtml := FileRead(A_ScriptDir "\..\web\settings.html", "UTF-8")
AssertTrue("settings expose the snap toggle control", InStr(settingsHtml, 'id="gen_wm_snapEnabled"') > 0)
AssertTrue("settings expose the snap preview color picker", InStr(settingsHtml, 'id="col_snapPreview"') > 0)
AssertTrue("settings expose the snap preview hex input", InStr(settingsHtml, 'id="text_col_snapPreview"') > 0)

; ------------------------------------------------------------- Autostart XML

taskXml := AutostartManager.BuildTaskXml()
AssertTrue("autostart xml declares task", InStr(taskXml, "<Task version=") > 0)
AssertTrue("autostart runs elevated", InStr(taskXml, "<RunLevel>HighestAvailable</RunLevel>") > 0)
AssertTrue("autostart triggers on logon", InStr(taskXml, "<LogonTrigger>") > 0)
AssertTrue("autostart command points at the app", InStr(taskXml, "<Command>" AutostartManager.ExecCommand()) > 0)
if !A_IsCompiled
    AssertTrue("autostart arguments run the script", InStr(taskXml, AutostartManager.EscapeXml(A_ScriptFullPath)) > 0)

jsDefaults := FileRead(A_ScriptDir "\..\web\js\defaults.js", "UTF-8")
AssertTrue("generated web defaults carry configVersion", InStr(jsDefaults, '"configVersion": ' ConfigManager.SchemaVersion) > 0)

; --------------------------------------------------------------- ErrorLogger

ErrorLogger.Record("unit test action")
logText := ErrorLogger.Format(Error("boom", -1), "unit")
AssertTrue("log includes version", InStr(logText, "Version: " App.Version) > 0)
AssertTrue("log includes OS", InStr(logText, "OS: ") > 0)
AssertTrue("log includes active window", InStr(logText, "Active window: ") > 0)
AssertTrue("log includes monitors", InStr(logText, "Monitors: ") > 0)
AssertTrue("log includes recent action", InStr(logText, "unit test action") > 0)

ErrorLogger.actions := []
Loop 25
    ErrorLogger.Record("action " A_Index)
AssertEq("action ring is capped", ErrorLogger.actions.Length, ErrorLogger.maxActions)
AssertTrue("oldest actions are dropped", InStr(ErrorLogger.actions[1], "action 6") > 0)

; -------------------------------------------------------------------- i18n

CountText(haystack, needle) {
    return (StrLen(haystack) - StrLen(StrReplace(haystack, needle, ""))) / StrLen(needle)
}

i18nText := FileRead(A_ScriptDir "\..\web\js\i18n.js", "UTF-8")
for key in ["profileAlreadyExists", "defaultProfileName", "groupHotkeysSys",
            "groupHotkeysOverview", "groupHotkeysPocket", "groupHotkeysWorkspaces",
            "groupHotkeysWindow", "windowMoverKeyboardStep", "groupStartup",
            "autostartEnabled", "autostartFailed", "groupData", "settingsExport",
            "settingsImport", "settingsExported", "settingsImportFailed",
            "hotkeyConflictBadge", "hotkeyConflictsSummary",
            "windowMoverSnapEnabled", "windowMoverSnapEnabled_desc",
            "col_snapPreview", "col_snapPreview_desc",
            "act_window_move_left", "act_window_move_right", "act_window_move_up",
            "act_window_move_down", "act_window_resize_wider", "act_window_resize_narrower",
            "act_window_resize_taller", "act_window_resize_shorter",
            "groupOsdDesign", "osdPreview", "osdBgColor", "osdBgOpacity",
            "osdTextColor", "osdBorderTransparent", "osdBorderColor", "osdBorderWidth",
            "osdCornerRadius", "primaryModifierTitle", "primaryModifierDesc", "changePrimaryModBtn",
            "groupSettingsTheme", "settingsTheme", "theme_auto", "theme_light", "theme_dark",
            "groupOverviewDesign", "overviewDesign", "overviewDesign_default",
            "overviewDesign_glass", "overviewDesign_minimal", "overviewDesign_compact",
            "overviewDesign_high_contrast", "overviewCornerRadius",
            "overviewBgColor", "overviewBgOpacity"] {
    count := CountText(i18nText, "    " key ":")
    AssertEq("i18n key " key " exists in ru and en", count, 2)
}

; ------------------------------------------------------------------- Versions

AssertTrue("App.Version is set", App.Version != "")

exeDirective := ""
mainScript := FileRead(A_ScriptDir "\..\WindowAssist.ahk", "UTF-8")
if RegExMatch(mainScript, "@Ahk2Exe-SetVersion\s+([\d.]+)", &m)
    exeDirective := m[1]
AssertTrue(
    "Ahk2Exe version matches App.Version",
    exeDirective == App.Version || exeDirective == App.Version ".0"
)

; ------------------------------------------------------------------- Defaults

defaults := ConfigManager.GetDefaultConfig()
AssertEq(
    "Globals workspaces match defaults",
    JSON.Dump(maxWorkspacesPerMon),
    JSON.Dump(defaults["workspaces"]["maxWorkspacesPerMonitor"])
)

if (A_AhkPath != "") {
    genExit := RunWait('"' A_AhkPath '" "' A_ScriptDir '\..\tools\gen_defaults.ahk" check', , "Hide")
    AssertEq("web/js/defaults.js is generated and current", genExit, 0)
}

; --------------------------------------------------------------- Theme

AssertEq("ARGB accent converts", Theme.HexFromArgb(0xC469797E), "#69797E")
AssertEq("ABGR accent converts", Theme.HexFromAbgr(0xFF7E7969), "#69797E")
AssertEq("black accent converts", Theme.HexFromArgb(0x00000000), "#000000")
AssertEq("Windows 10 build family", Theme.OSFamily(19045), "win10")
AssertEq("Windows 11 build family", Theme.OSFamily(22621), "win11")
AssertEq("unknown build defaults to win10", Theme.OSFamily(0), "win10")

themeInfo := Theme.Read()
AssertTrue("theme info reports dark flag", themeInfo["dark"] == 0 || themeInfo["dark"] == 1)
AssertTrue("theme info reports an accent", InStr(themeInfo["accent"], "#") == 1 && StrLen(themeInfo["accent"]) == 7)
AssertTrue("theme info reports an OS family", themeInfo["os"] == "win10" || themeInfo["os"] == "win11")
AssertEq("theme payload is a THEME message", Theme.Payload()["action"], "THEME")

; ------------------------------------------------------- Settings design

settingsCss := FileRead(A_ScriptDir "\..\web\css\settings.css", "UTF-8")
AssertTrue("settings CSS has no acrylic or blur", !RegExMatch(settingsCss, "i)backdrop-filter|\bblur\("))
AssertTrue("settings CSS defines a dark theme", InStr(settingsCss, 'html[data-theme="dark"]') > 0)
AssertTrue("settings CSS defines Windows 10 tone", InStr(settingsCss, 'html[data-os="win10"]') > 0)

themeScript := FileRead(A_ScriptDir "\..\web\js\settings.js", "UTF-8")
AssertTrue("settings JS applies the system theme", InStr(themeScript, "function applyTheme") > 0)
AssertTrue("settings JS handles THEME messages", InStr(themeScript, 'msg.action === "THEME"') > 0)

; ---------------------------------------------------------- OSD Style & Layout

AssertEq("OSD hex normalizes lowercase", OsdRenderer.NormalizeHex("#ff8800"), "#FF8800")
AssertEq("OSD hex adds missing hash", OsdRenderer.NormalizeHex("00aaee"), "#00AAEE")
AssertEq("OSD hex falls back on invalid", OsdRenderer.NormalizeHex("bad", "#1A1A1A"), "#1A1A1A")
AssertEq("OSD HexToArgb full opacity", OsdRenderer.HexToArgb("#1A1A1A", 255), 0xFF1A1A1A)
AssertEq("OSD HexToArgb zero opacity", OsdRenderer.HexToArgb("#FFFFFF", 0), 0x00FFFFFF)
AssertEq("OSD ClampInt clamps low", OsdRenderer.ClampInt(-5, 0, 100, 50), 0)
AssertEq("OSD ClampInt clamps high", OsdRenderer.ClampInt(999, 1, 10, 1), 10)
AssertEq("OSD ClampInt falls back on garbage", OsdRenderer.ClampInt("abc", 1, 10, 3), 3)

ConfigManager.configData := Map()
osdDef := OsdRenderer.ResolveStyle()
AssertEq("OSD default bgColor", osdDef.bgColor, "#1A1A1A")
AssertEq("OSD default bgOpacity", osdDef.bgOpacity, 100)
AssertEq("OSD default textColor", osdDef.textColor, "#FFFFFF")
AssertEq("OSD default borderTransparent", osdDef.borderTransparent ? 1 : 0, 0)
AssertEq("OSD default borderColor", osdDef.borderColor, "#3D3D3D")
AssertEq("OSD default borderWidth", osdDef.borderWidth, 1)
AssertEq("OSD default cornerRadius", osdDef.cornerRadius, 10)

ConfigManager.configData := Map(
    "general", Map("osd", Map("fontSize", 20)),
    "appearance", Map("osd", Map(
        "backgroundColor", "#112233",
        "backgroundOpacity", 75,
        "textColor", "#AABBCC",
        "borderTransparent", true,
        "borderColor", "#445566",
        "borderWidth", 4,
        "cornerRadius", 0
    ))
)
osdCustom := OsdRenderer.ResolveStyle()
AssertEq("OSD custom fontSize", osdCustom.fontSize, 20)
AssertEq("OSD custom bgColor", osdCustom.bgColor, "#112233")
AssertEq("OSD custom bgOpacity", osdCustom.bgOpacity, 75)
AssertEq("OSD custom textColor", osdCustom.textColor, "#AABBCC")
AssertEq("OSD custom borderTransparent", osdCustom.borderTransparent ? 1 : 0, 1)
AssertEq("OSD custom borderColor", osdCustom.borderColor, "#445566")
AssertEq("OSD custom borderWidth", osdCustom.borderWidth, 4)
AssertEq("OSD custom cornerRadius zero", osdCustom.cornerRadius, 0)

defaultsAll := ConfigManager.GetDefaultConfig()
AssertEq("settingsTheme default is auto", defaultsAll["appearance"]["settingsTheme"], "auto")
AssertEq("overview design default is default", defaultsAll["appearance"]["overview"]["design"], "default")
AssertEq("overview cornerRadius default is 12", defaultsAll["appearance"]["overview"]["cornerRadius"], 12)
AssertEq("overview bgColor default is #000000", defaultsAll["appearance"]["overview"]["backgroundColor"], "#000000")
AssertEq("overview bgOpacity default is 50", defaultsAll["appearance"]["overview"]["backgroundOpacity"], 50)
AssertEq("primaryModifiers default is LAlt", defaultsAll["hotkeys"]["primaryModifiers"]["default"], "LAlt")

OsdRenderer.EnsureGdiPlus()
pinLayout := OsdRenderer.ComputeLayout("__PINNED__", osdDef, 96)
AssertTrue("OSD pinned layout is icon", pinLayout.isIcon && pinLayout.isPin && !pinLayout.isUnpin)
AssertTrue("OSD pinned layout has positive size", pinLayout.w > 0 && pinLayout.h > 0)

unpinLayout := OsdRenderer.ComputeLayout("__UNPINNED__", osdDef, 96)
AssertTrue("OSD unpinned layout is icon", unpinLayout.isIcon && !unpinLayout.isPin && unpinLayout.isUnpin)
AssertEq("OSD unpinned matches pinned size", unpinLayout.w, pinLayout.w)
AssertEq("OSD unpinned matches pinned height", unpinLayout.h, pinLayout.h)

wsLayout := OsdRenderer.ComputeLayout("1", osdDef, 96)
AssertTrue("OSD text layout is not icon", !wsLayout.isIcon)
AssertTrue("OSD text layout has positive size", wsLayout.w > 0 && wsLayout.h > 0)
OsdRenderer.Shutdown()

settingsHtmlOsd := FileRead(A_ScriptDir "\..\web\settings.html", "UTF-8")
for ctrlId in ["col_osd_bgColor", "app_osd_bgOpacity", "col_osd_textColor",
               "app_osd_borderTransparent", "col_osd_borderColor", "app_osd_borderWidth",
               "app_osd_cornerRadius", "osd-preview-strip", "app_settingsTheme",
               "app_overview_design", "app_overview_cornerRadius",
               "col_overview_bgColor", "app_overview_bgOpacity",
               "app_animationsEnabled", "primary-modifier-controls"] {
    AssertTrue("settings expose OSD control " ctrlId, InStr(settingsHtmlOsd, 'id="' ctrlId '"') > 0)
}

overviewCssText := FileRead(A_ScriptDir "\..\web\css\overview.css", "UTF-8")
AssertTrue("overview CSS defines --ov-radius", InStr(overviewCssText, "--ov-radius:") > 0)
AssertTrue("overview CSS defines --ov-bg", InStr(overviewCssText, "--ov-bg:") > 0)
AssertTrue("overview CSS disables hover lift when animations are off", InStr(overviewCssText, 'data-animations="off"') > 0)
for designName in ["glass", "minimal", "compact", "high_contrast"] {
    AssertTrue("overview CSS defines design " designName, InStr(overviewCssText, 'data-design="' designName '"') > 0)
}

; ---------------------------------------------------------------- Languages

languagesJs := FileRead(A_ScriptDir "\..\web\js\languages.js", "UTF-8")
AssertEq("twelve languages are offered", CountText(languagesJs, 'code: "'), 12)
for code in ["ru", "en", "zh-CN", "es", "de", "fr", "pt-BR", "ja", "ko", "it", "pl", "tr"]
    AssertTrue("language listed " code, InStr(languagesJs, '"' code '"') > 0)

settingsHtmlText := FileRead(A_ScriptDir "\..\web\settings.html", "UTF-8")
overviewHtmlText := FileRead(A_ScriptDir "\..\web\overview.html", "UTF-8")
for fileName in ["languages.js", "i18n.zh-CN.js", "i18n.es.js", "i18n.de.js", "i18n.fr.js"
    , "i18n.pt-BR.js", "i18n.ja.js", "i18n.ko.js", "i18n.it.js", "i18n.pl.js", "i18n.tr.js"] {
    AssertTrue("settings loads " fileName, InStr(settingsHtmlText, "js/" fileName) > 0)
}
for fileName in ["i18n.zh-CN.js", "i18n.ja.js", "i18n.pt-BR.js", "i18n.tr.js"]
    AssertTrue("overview loads " fileName, InStr(overviewHtmlText, "js/" fileName) > 0)

nodeFound := false
if (A_ComSpec != "")
    nodeFound := (RunWait('"' A_ComSpec '" /c where node >nul 2>&1', , "Hide") == 0)
if nodeFound {
    i18nExit := RunWait('"' A_ComSpec '" /c node "' A_ScriptDir '\..\tools\check_i18n.js"', , "Hide")
    AssertEq("translation key sets match English", i18nExit, 0)
}

; ------------------------------------------------------- Alt+Tab pending MRU

ConfigManager.configData := Map()
AssertEq("primary modifier defaults to LAlt", HotkeyManager.GetPrimaryModifier(), "LAlt")
ConfigManager.configData := Map(
    "hotkeys", Map(
        "activeProfile", "custom",
        "primaryModifiers", Map("custom", "CapsLock")
    )
)
AssertEq("primary modifier reads active profile", HotkeyManager.GetPrimaryModifier(), "CapsLock")
ConfigManager.configData := Map()

CrossWorkspaceAltTab.historyPerMon := Map()
CrossWorkspaceAltTab.pendingByMon := Map()
wsWindows := Map(
    101, { mon: 1, ws: 1, isOffscreen: false },
    202, { mon: 1, ws: 2, isOffscreen: false },
    303, { mon: 1, ws: 3, isOffscreen: false }
)
currentWorkspaces := [1, 1, 1, 1]

CrossWorkspaceAltTab.RecordActiveWindow(101)
CrossWorkspaceAltTab.MarkPendingSwitch(1, 2, 202)
CrossWorkspaceAltTab.MarkPendingSwitch(1, 3, 303)
AssertEq("intermediate ws not recorded before release", CrossWorkspaceAltTab.historyPerMon[1].Length, 1)
AssertTrue("pending switch tracked", CrossWorkspaceAltTab.HasPendingSwitch(1))

currentWorkspaces[1] := 3
CrossWorkspaceAltTab.CommitPendingSwitch(1, (m, w, pref) => pref)
AssertTrue("pending switch cleared after commit", !CrossWorkspaceAltTab.HasPendingSwitch(1))
AssertEq("MRU has final and start windows only", CrossWorkspaceAltTab.historyPerMon[1].Length, 2)
AssertEq("MRU top is final ws window", CrossWorkspaceAltTab.historyPerMon[1][1], 303)
AssertEq("MRU second is origin ws window", CrossWorkspaceAltTab.historyPerMon[1][2], 101)

; Stale HWND fallback
CrossWorkspaceAltTab.MarkPendingSwitch(1, 3, 999)
CrossWorkspaceAltTab.CommitPendingSwitch(1, (m, w, pref) => (wsWindows.Has(pref) ? pref : 303))
AssertEq("stale preferred hwnd falls back to live window", CrossWorkspaceAltTab.historyPerMon[1][1], 303)

; Empty workspace (resolver returns 0)
CrossWorkspaceAltTab.MarkPendingSwitch(1, 4, 0)
currentWorkspaces[1] := 4
CrossWorkspaceAltTab.CommitPendingSwitch(1, (m, w, pref) => 0)
AssertTrue("empty workspace commit clears pending", !CrossWorkspaceAltTab.HasPendingSwitch(1))
AssertEq("empty workspace commit keeps existing MRU", CrossWorkspaceAltTab.historyPerMon[1].Length, 2)

; Fallback flush when Up event was missed
currentWorkspaces[1] := 3
CrossWorkspaceAltTab.historyPerMon[1] := [101]
CrossWorkspaceAltTab.MarkPendingSwitch(1, 3, 303)
CrossWorkspaceAltTab.FlushPendingIfModifierReleased(1, true, (m, w, pref) => pref)
AssertTrue("flush skips while modifier still held", CrossWorkspaceAltTab.HasPendingSwitch(1))
AssertEq("history unchanged while modifier held", CrossWorkspaceAltTab.historyPerMon[1].Length, 1)
CrossWorkspaceAltTab.FlushPendingIfModifierReleased(1, false, (m, w, pref) => pref)
AssertTrue("flush commits when modifier released", !CrossWorkspaceAltTab.HasPendingSwitch(1))
AssertEq("flush records final window in MRU", CrossWorkspaceAltTab.historyPerMon[1][1], 303)

wsWindows := Map()
currentWorkspaces := [1, 1, 1, 1]

; -------------------------------------------------------------------- Pocket

AssertTrue("pocket enabled by default in config", defaults["general"]["pocket"]["enabled"] == true)
ConfigManager.configData := Map("general", Map("pocket", Map("enabled", false)))
AssertTrue("pocket disabled when config false", !PocketManager.IsEnabled())
AssertEq("GetOverviewData empty when pocket disabled", PocketManager.GetOverviewData().Length, 0)
AssertTrue("pocket hotkey disabled when pocket off", !HotkeyManager.IsActionEnabled("pocket_summon"))
AssertTrue("non-pocket hotkey stays enabled", HotkeyManager.IsActionEnabled("overview_toggle"))

ConfigManager.configData := Map()
AssertTrue("pocket enabled by default at runtime", PocketManager.IsEnabled())
AssertTrue("pocket hotkey enabled by default", HotkeyManager.IsActionEnabled("pocket_summon"))

AssertTrue("settings expose pocket toggle", InStr(settingsHtmlText, 'id="gen_pocket_enabled"') > 0)
AssertTrue("overview CSS hides pocket when off", InStr(overviewCssText, 'html[data-pocket="off"]') > 0)
for key in ["groupPocket", "pocketEnabled", "pocketEnabled_desc"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; ------------------------------------------ WorkspaceOrder & SwapWorkspaces

wsWindowOrder := Map()
orderWins := Map(
    10, { mon: 1, ws: 1, isOffscreen: false },
    20, { mon: 1, ws: 1, isOffscreen: false },
    30, { mon: 1, ws: 1, isOffscreen: false },
    40, { mon: 1, ws: 2, isOffscreen: false }
)
wsWindowOrder["1_1"] := [999, 30, 40, 10]
ordered := WorkspaceOrder.GetOrderedHwnds(1, 1, orderWins, (h) => (h != 999), (h) => false)
AssertEq("GetOrderedHwnds keeps order, prunes stale/foreign, appends new", JSON.Dump(ordered), "[30, 10, 20]")
AssertEq("GetOrderedHwnds cleans wsWindowOrder in place", JSON.Dump(wsWindowOrder["1_1"]), "[30, 10, 20]")

wsWindowOrder["1_1"] := [10, 20, 30, 40]
WorkspaceOrder.ReorderMove(1, 1, [10], 40)
AssertEq("ReorderMove inserts before target hwnd", JSON.Dump(wsWindowOrder["1_1"]), "[20, 30, 10, 40]")
WorkspaceOrder.ReorderMove(1, 1, [20, 10], 0)
AssertEq("ReorderMove multi appends to end when beforeHwnd=0", JSON.Dump(wsWindowOrder["1_1"]), "[30, 40, 20, 10]")
WorkspaceOrder.ReorderMove(1, 1, [30], 30)
AssertEq("ReorderMove dropping on self keeps item without duplicate", JSON.Dump(wsWindowOrder["1_1"]), "[30, 40, 20, 10]")

; SwapWorkspacesData
wsWindowOrder := Map("1_1", [10, 20], "1_2", [30])
swapWins := Map(
    10, { mon: 1, ws: 1, isOffscreen: false },
    20, { mon: 1, ws: 1, isOffscreen: false },
    30, { mon: 1, ws: 2, isOffscreen: true }
)
swapCur := [1, 1, 1, 1]
swapStates := Map("1_1", true, "1_2", false)
AssertTrue("SwapWorkspacesData rejects same ws", !WorkspaceOrder.SwapWorkspacesData(1, 1, 1, swapWins, swapCur, swapStates))
AssertTrue("SwapWorkspacesData succeeds for distinct ws", WorkspaceOrder.SwapWorkspacesData(1, 1, 2, swapWins, swapCur, swapStates))
AssertEq("Swap moves win 10 to ws 2", swapWins[10].ws, 2)
AssertEq("Swap moves win 20 to ws 2", swapWins[20].ws, 2)
AssertEq("Swap moves win 30 to ws 1", swapWins[30].ws, 1)
AssertEq("Swap moves order 1_2", JSON.Dump(wsWindowOrder["1_2"]), "[10, 20]")
AssertEq("Swap moves order 1_1", JSON.Dump(wsWindowOrder["1_1"]), "[30]")
AssertTrue("Swap moves desktopState 1_2", swapStates["1_2"] == true)
AssertTrue("Swap moves desktopState 1_1", swapStates["1_1"] == false)
AssertEq("Swap follows active workspace to avoid flicker", swapCur[1], 2)

; ShiftAfterDelete
wsWindowOrder := Map("1_1", [10], "1_2", [20], "1_3", [30])
desktopStates := Map("1_1", false, "1_2", true, "1_3", true)
WorkspaceOrder.ShiftAfterDelete(1, 2, 3)
AssertEq("ShiftAfterDelete merges deleted ws into fallback", JSON.Dump(wsWindowOrder["1_1"]), "[10, 20]")
AssertEq("ShiftAfterDelete shifts ws 3 down to ws 2", JSON.Dump(wsWindowOrder["1_2"]), "[30]")
AssertTrue("ShiftAfterDelete deletes old tail order key", !wsWindowOrder.Has("1_3"))
AssertTrue("ShiftAfterDelete shifts desktopState 3 to 2", desktopStates["1_2"] == true)
AssertTrue("ShiftAfterDelete removes desktopState tail", !desktopStates.Has("1_3"))

wsWindowOrder := Map()
desktopStates := Map()

; ---------------------------------------------------------- WheelSwitcher

AssertTrue("wheelSwitch deferUntilRelease default true", defaults["general"]["wheelSwitch"]["deferUntilRelease"] == true)
AssertTrue("wheelSwitch showStripHud default true", defaults["general"]["wheelSwitch"]["showStripHud"] == true)
AssertTrue("wheelSwitch skipEmpty default false", defaults["general"]["wheelSwitch"]["skipEmpty"] == false)

AssertEq("wheel step right without skipEmpty", WheelSwitcher.ComputeNextWorkspace(2, 1, 6, Map(), false), 3)
AssertEq("wheel clamps at ws 1", WheelSwitcher.ComputeNextWorkspace(1, -1, 6, Map(), false), 1)
AssertEq("wheel clamps at maxWs", WheelSwitcher.ComputeNextWorkspace(6, 1, 6, Map(), false), 6)

occupiedWs := Map(1, true, 4, true, 6, true)
AssertEq("wheel skipEmpty jumps forward to occupied", WheelSwitcher.ComputeNextWorkspace(1, 1, 6, occupiedWs, true), 4)
AssertEq("wheel skipEmpty jumps to last occupied", WheelSwitcher.ComputeNextWorkspace(4, 1, 6, occupiedWs, true), 6)
AssertEq("wheel skipEmpty stops at last occupied", WheelSwitcher.ComputeNextWorkspace(6, 1, 6, occupiedWs, true), 6)
AssertEq("wheel skipEmpty jumps backward to occupied", WheelSwitcher.ComputeNextWorkspace(4, -1, 6, occupiedWs, true), 1)
AssertEq("wheel skipEmpty from empty ws left finds 1", WheelSwitcher.ComputeNextWorkspace(2, -1, 6, occupiedWs, true), 1)
AssertEq("wheel skipEmpty on all-empty monitor stays put forward", WheelSwitcher.ComputeNextWorkspace(3, 1, 6, Map(), true), 3)
AssertEq("wheel skipEmpty on all-empty monitor stays put backward", WheelSwitcher.ComputeNextWorkspace(3, -1, 6, Map(), true), 3)

OsdRenderer.EnsureGdiPlus()
wsStyle := OsdRenderer.ResolveStyle()
m96 := WheelSwitcher.ComputeStripMetrics(6, wsStyle, 96, 2560)
m144 := WheelSwitcher.ComputeStripMetrics(6, wsStyle, 144, 2560)
mNarrow := WheelSwitcher.ComputeStripMetrics(9, wsStyle, 96, 500)
AssertTrue("strip metrics positive size", m96.w > 0 && m96.h > 0 && m96.cellW > 0 && m96.iconSize > 0)
AssertTrue("strip metrics scale with DPI", m144.w > m96.w && m144.h > m96.h)
AssertTrue("strip metrics fit narrow portrait monitor", mNarrow.w <= 500)
OsdRenderer.Shutdown()

for ctrlId in ["gen_ws_deferUntilRelease", "gen_ws_showStripHud", "gen_ws_skipEmpty"] {
    AssertTrue("settings expose wheel control " ctrlId, InStr(settingsHtmlText, 'id="' ctrlId '"') > 0)
}
for key in ["groupWheelSwitch", "wheelDeferUntilRelease", "wheelDeferUntilRelease_desc",
            "wheelShowStripHud", "wheelShowStripHud_desc", "wheelSkipEmpty", "wheelSkipEmpty_desc"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; ----------------------------------------------------- RadialMenu & Schema v4

AssertEq("schema version is 4", ConfigManager.SchemaVersion, 4)
AssertEq("default radial_menu bind", JSON.Dump(defaults["hotkeys"]["profiles"]["default"]["radial_menu"]), '["LAlt + MButton"]')
AssertEq("default pocket_summon bind", JSON.Dump(defaults["hotkeys"]["profiles"]["default"]["pocket_summon"]), '["LAlt + V"]')
AssertEq("default radial deadzone", defaults["general"]["radialMenu"]["deadzonePx"], 28)
AssertEq("default radial radius", defaults["general"]["radialMenu"]["radiusPx"], 132)

v3Def := Map(
    "configVersion", 3,
    "hotkeys", Map(
        "primaryModifiers", Map("default", "NumLock", "altprof", "CapsLock"),
        "profiles", Map(
            "default", Map("pocket_summon", ["NumLock + MButton"]),
            "custom", Map("pocket_summon", ["Ctrl + P"]),
            "altprof", Map("pocket_summon", ["CapsLock + MButton"])
        )
    )
)
AssertTrue("schema v3 migrates to v4", ConfigManager.Migrate(v3Def))
AssertEq("v4 migrates default pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["default"]["pocket_summon"]), '["NumLock + V"]')
AssertEq("v4 adds radial_menu to default", JSON.Dump(v3Def["hotkeys"]["profiles"]["default"]["radial_menu"]), '["NumLock + MButton"]')
AssertEq("v4 preserves custom pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["custom"]["pocket_summon"]), '["Ctrl + P"]')
AssertEq("v4 adds radial_menu to custom", JSON.Dump(v3Def["hotkeys"]["profiles"]["custom"]["radial_menu"]), '["NumLock + MButton"]')
AssertEq("v4 migrates altprof pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["altprof"]["pocket_summon"]), '["CapsLock + V"]')
AssertEq("v4 adds altprof radial_menu", JSON.Dump(v3Def["hotkeys"]["profiles"]["altprof"]["radial_menu"]), '["CapsLock + MButton"]')
AssertEq("v4 stamps schema version", v3Def["configVersion"], 4)
AssertTrue("v4 migration is idempotent", !ConfigManager.Migrate(v3Def))

; HitTest
AssertEq("radial deadzone center", RadialMenu.HitTest(0, 0, 6, 28), 0)
AssertEq("radial deadzone diagonal inside", RadialMenu.HitTest(15, 15, 6, 28), 0)
AssertEq("radial 0 ws returns 0", RadialMenu.HitTest(60, 0, 0, 28), 0)
; 4 sectors (vertical mon 2)
AssertEq("radial 4-ws up", RadialMenu.HitTest(0, -60, 4, 28), 1)
AssertEq("radial 4-ws right", RadialMenu.HitTest(60, 0, 4, 28), 2)
AssertEq("radial 4-ws down", RadialMenu.HitTest(0, 60, 4, 28), 3)
AssertEq("radial 4-ws left", RadialMenu.HitTest(-60, 0, 4, 28), 4)
; 6 sectors (primary mon 1)
AssertEq("radial 6-ws up", RadialMenu.HitTest(0, -60, 6, 28), 1)
AssertEq("radial 6-ws upper-right", RadialMenu.HitTest(52, -30, 6, 28), 2)
AssertEq("radial 6-ws lower-right", RadialMenu.HitTest(52, 30, 6, 28), 3)
AssertEq("radial 6-ws down", RadialMenu.HitTest(0, 60, 6, 28), 4)
AssertEq("radial 6-ws lower-left", RadialMenu.HitTest(-52, 30, 6, 28), 5)
AssertEq("radial 6-ws upper-left", RadialMenu.HitTest(-52, -30, 6, 28), 6)
; Clamp max 8 sectors
AssertEq("radial 9-ws clamps to 8 max", RadialMenu.HitTest(-35, -50, 9, 28), 8)

; ClampCenterToMonitor
cl1 := RadialMenu.ClampCenterToMonitor(5, 5, 132, 0, 0, 2560, 1440, 8)
AssertEq("radial clamp top-left x", cl1.x, 140)
AssertEq("radial clamp top-left y", cl1.y, 140)
AssertTrue("radial clamp top-left flag", cl1.clamped)

cl2 := RadialMenu.ClampCenterToMonitor(3210, 2395, 132, 3200, 0, 4550, 2400, 8)
AssertEq("radial clamp mon2 x", cl2.x, 3340)
AssertEq("radial clamp mon2 y", cl2.y, 2260)
AssertTrue("radial clamp mon2 flag", cl2.clamped)

cl3 := RadialMenu.ClampCenterToMonitor(1280, 720, 132, 0, 0, 2560, 1440, 8)
AssertEq("radial center unchanged x", cl3.x, 1280)
AssertEq("radial center unchanged y", cl3.y, 720)
AssertTrue("radial center unclamped flag", !cl3.clamped)

; ExtractTriggerKey
AssertEq("extract trigger NumLock & MButton", RadialMenu.ExtractTriggerKey("NumLock & MButton"), "MButton")
AssertEq("extract trigger <!MButton", RadialMenu.ExtractTriggerKey("<!MButton"), "MButton")

; ParseShortcutString with LAlt
d1 := HotkeyManager.ParseShortcutString("LAlt + 1", false)
AssertEq("parse LAlt + 1 key", d1[1]["key"], "<!1")
AssertEq("parse LAlt + 1 cond is unconditional", d1[1]["cond"], 0)
d2 := HotkeyManager.ParseShortcutString("LAlt + 1", true)
AssertEq("parse LAlt + 1 move-prefix key", d2[1]["key"], "*<!1")
AssertTrue("parse LAlt + 1 move-prefix has cond", d2[1]["cond"] != 0)
d3 := HotkeyManager.ParseShortcutString("LAlt + WheelUp", true)
AssertEq("parse LAlt + WheelUp move-prefix key", d3[1]["key"], "*<!WheelUp")
AssertTrue("parse LAlt + WheelUp move-prefix has cond", d3[1]["cond"] != 0)
d4 := HotkeyManager.ParseShortcutString("LAlt + Shift + 1", false)
AssertEq("parse LAlt + Shift + 1 key", d4[1]["key"], "<!+1")
d5 := HotkeyManager.ParseShortcutString("LAlt + Ctrl + Right", false)
AssertEq("parse LAlt + Ctrl + Right key", d5[1]["key"], "^<!Right")
d6 := HotkeyManager.ParseShortcutString("LAlt + LButton", false)
AssertEq("parse LAlt + LButton key", d6[1]["key"], "<!LButton")
d7 := HotkeyManager.ParseShortcutString("LAlt + Space", false)
AssertEq("parse LAlt + Space key", d7[1]["key"], "<!Space")
d8 := HotkeyManager.ParseShortcutString("Alt + Tab", false)
AssertEq("parse Alt + Tab stays !Tab", d8[1]["key"], "!Tab")
AssertEq("extract trigger ^!MButton", RadialMenu.ExtractTriggerKey("^!MButton"), "MButton")
AssertEq("extract trigger ~*XButton1", RadialMenu.ExtractTriggerKey("~*XButton1"), "XButton1")
AssertEq("extract trigger F4", RadialMenu.ExtractTriggerKey("F4"), "F4")

AssertTrue("settings JS registers radial_menu", InStr(settingsJs, '"radial_menu"') > 0)
AssertTrue("settings expose radial deadzone", InStr(settingsHtmlText, 'id="gen_radial_deadzonePx"') > 0)
AssertTrue("settings expose radial radius", InStr(settingsHtmlText, 'id="gen_radial_radiusPx"') > 0)
for key in ["act_radial_menu", "act_radial_menu_desc", "groupRadialMenu",
            "radialDeadzonePx", "radialDeadzonePx_desc", "radialRadiusPx", "radialRadiusPx_desc"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; ------------------------------------------------------------------ AppRules

AssertTrue("defaults include rules.appAssignments array", defaults.Has("rules") && defaults["rules"].Has("appAssignments") && (defaults["rules"]["appAssignments"] is Array))
AssertTrue("generated defaults.js exposes appAssignments", InStr(jsDefaults, '"appAssignments"') > 0)

dirtyRules := [
    Map("process", "", "mon", 1, "ws", 1, "enabled", 1),
    Map("process", "  Brave.exe  ", "titleContains", " Docs ", "class", "", "mon", 99, "ws", 15, "enabled", 1),
    Map("process", "code.exe", "mon", 0, "ws", -2, "enabled", 0)
]
cleanRules := AppRules.SanitizeList(dirtyRules)
AssertEq("SanitizeList drops blank process", cleanRules.Length, 2)
AssertEq("SanitizeList trims and lowercases process", cleanRules[1]["process"], "brave.exe")
AssertEq("SanitizeList trims titleContains", cleanRules[1]["titleContains"], "Docs")
AssertEq("SanitizeList clamps mon high", cleanRules[1]["mon"], 4)
AssertEq("SanitizeList clamps ws high", cleanRules[1]["ws"], 9)
AssertEq("SanitizeList clamps mon low", cleanRules[2]["mon"], 1)
AssertEq("SanitizeList clamps ws low", cleanRules[2]["ws"], 1)
AssertEq("SanitizeList preserves disabled flag", cleanRules[2]["enabled"], 0)

matchRules := [
    Map("process", "code.exe", "titleContains", "", "class", "", "mon", 2, "ws", 1, "enabled", 0),
    Map("process", "brave.exe", "titleContains", "youtube", "class", "", "mon", 2, "ws", 3, "enabled", 1),
    Map("process", "brave.exe", "titleContains", "", "class", "", "mon", 1, "ws", 1, "enabled", 1),
    Map("process", "explorer.exe", "titleContains", "", "class", "CabinetWClass", "mon", 1, "ws", 2, "enabled", 1)
]
r1 := AppRules.Match(matchRules, "BRAVE.EXE", "Chrome_WidgetWin_1", "My YouTube Music")
AssertTrue("AppRules.Match specific title rule wins first", r1 is Map && r1["mon"] == 2 && r1["ws"] == 3)
r2 := AppRules.Match(matchRules, "brave.exe", "Chrome_WidgetWin_1", "GitHub")
AssertTrue("AppRules.Match falls back to general process rule", r2 is Map && r2["mon"] == 1 && r2["ws"] == 1)
AssertEq("AppRules.Match ignores disabled rule", AppRules.Match(matchRules, "code.exe", "", "VS Code"), 0)
AssertEq("AppRules.Match requires matching class when specified", AppRules.Match(matchRules, "explorer.exe", "Progman", "Desktop"), 0)
r3 := AppRules.Match(matchRules, "explorer.exe", "CabinetWClass", "Downloads")
AssertTrue("AppRules.Match matches explicit class", r3 is Map && r3["ws"] == 2)

t1 := AppRules.ResolveTarget(Map("mon", 2, "ws", 8), 1, [6, 4])
AssertEq("ResolveTarget clamps disconnected mon to 1", t1.mon, 1)
AssertEq("ResolveTarget clamps ws to fallback monitor max", t1.ws, 6)
t2 := AppRules.ResolveTarget(Map("mon", 2, "ws", 6), 2, [6, 4])
AssertEq("ResolveTarget keeps valid mon 2", t2.mon, 2)
AssertEq("ResolveTarget clamps ws to mon 2 max", t2.ws, 4)

rm1 := AppRules.RemapRectToMonitor(100, 100, 2000, 1200, { l: 0, t: 0, r: 2560, b: 1440 }, { l: 3200, t: 0, r: 4550, b: 2400 }, false)
AssertTrue("RemapRect clamps width to target monitor", rm1.w <= 1350 && rm1.w > 0)
AssertTrue("RemapRect places window inside target bounds", rm1.x >= 3200 && rm1.x + rm1.w <= 4550 && rm1.y >= 0 && rm1.y + rm1.h <= 2400)
rm2 := AppRules.RemapRectToMonitor(0, 0, 2560, 1440, { l: 0, t: 0, r: 2560, b: 1440 }, { l: 3200, t: 0, r: 4550, b: 2400 }, true)
AssertEq("RemapRect maximized x snaps to dst left", rm2.x, 3200)
AssertEq("RemapRect maximized y snaps to dst top", rm2.y, 0)

AssertTrue("settings expose app-rules-list", InStr(settingsHtmlText, 'id="app-rules-list"') > 0)
AssertTrue("settings expose btn-add-app-rule", InStr(settingsHtmlText, 'id="btn-add-app-rule"') > 0)
for key in ["groupAppRules", "appRulesDesc", "addAppRuleBtn", "pickRunningAppPlaceholder",
            "refreshRunningAppsBtn", "appRuleProcess", "appRuleTitleFilter",
            "appRuleMonitor", "appRuleWorkspace", "appRulesEmpty", "removeAppRuleTooltip"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; --------------------------------------------- Per-monitor Overview instances

AssertEq("overview target mon clamps low", OverviewController.ResolveTargetMonitor(0, 2), 1)
AssertEq("overview target mon clamps high", OverviewController.ResolveTargetMonitor(5, 2), 2)
AssertEq("overview target mon keeps valid", OverviewController.ResolveTargetMonitor(2, 2), 2)

OverviewController.instances := Map(
    1, { hwnd: 1111, mon: 1, gui: 0, web: 0, bounds: { x: 0, y: 0, w: 2560, h: 1440 } },
    2, { hwnd: 2222, mon: 2, gui: 0, web: 0, bounds: { x: 3200, y: 0, w: 1350, h: 2400 } }
)
AssertTrue("IsOverviewHwnd matches monitor 1 instance", OverviewController.IsOverviewHwnd(1111))
AssertTrue("IsOverviewHwnd matches monitor 2 instance", OverviewController.IsOverviewHwnd(2222))
AssertTrue("IsOverviewHwnd rejects unrelated hwnd", !OverviewController.IsOverviewHwnd(3333))
AssertTrue("IsOverviewHwnd rejects zero", !OverviewController.IsOverviewHwnd(0))
OverviewController.instances := Map()

AssertTrue("NeedsBoundsUpdate false when unchanged", !OverviewController.NeedsBoundsUpdate({ x: 0, y: 0, w: 2560, h: 1440 }, { x: 0, y: 0, w: 2560, h: 1440 }))
AssertTrue("NeedsBoundsUpdate true on pos change", OverviewController.NeedsBoundsUpdate({ x: 0, y: 0, w: 2560, h: 1440 }, { x: 100, y: 0, w: 2560, h: 1440 }))
AssertTrue("NeedsBoundsUpdate true on size change", OverviewController.NeedsBoundsUpdate({ x: 3200, y: 0, w: 1350, h: 2400 }, { x: 3200, y: 0, w: 1920, h: 1080 }))

AssertTrue("overview HTML stores width per monitor", InStr(overviewHtmlText, "overview_container_width_mon_") > 0)
pocketCode := FileRead(A_ScriptDir "\..\modules\Workspaces\PocketManager.ahk", "UTF-8")
peekerCode := FileRead(A_ScriptDir "\..\modules\Peeker\LayerPeeker.ahk", "UTF-8")
AssertTrue("PocketManager uses IsOverviewHwnd", InStr(pocketCode, "OverviewController.IsOverviewHwnd") > 0)
AssertTrue("LayerPeeker uses IsOverviewHwnd", InStr(peekerCode, "OverviewController.IsOverviewHwnd") > 0)

; ------------------------------------------------------- AHK v1 leftovers

; AHK v1 built-ins that no longer exist in v2. They only produce a VarUnset
; warning at runtime (not caught by /validate), so scan the sources instead.
; Needles are built by concatenation so this file does not match itself.
v1Needles := ["FileSelect" "File", "FileSelect" "Folder", "StringRe" "place(", "StringSp" "lit(", "FileRead" "Line("]
Loop Files, A_ScriptDir "\..\*.ahk", "R" {
    content := FileRead(A_LoopFileFullPath, "UTF-8")
    for needle in v1Needles
        AssertTrue("no v1 API " needle " in " A_LoopFileName, !InStr(content, needle))
}

; --------------------------------------------------------------------- Report

summary := (gFail = 0 ? "PASS" : "FAIL") " - " (gRun - gFail) "/" gRun " tests passed`n"
report := summary . gOut
try FileAppend report, "*" ; stdout is absent when the runner is started by double-click
try FileDelete(A_ScriptDir "\last-run.txt")
FileAppend report, A_ScriptDir "\last-run.txt", "UTF-8-RAW"

ExitApp(gFail ? 1 : 0)
