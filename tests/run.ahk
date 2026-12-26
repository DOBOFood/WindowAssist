#Requires AutoHotkey v2.0
#Warn All, StdOut
#SingleInstance Off

OnError(OnTestError)
OnTestError(err, mode) {
    msg := "ERROR: " err.Message " at " err.File ":" err.Line "`n"
    try FileAppend(msg, "*")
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
#Include ..\Lib\Promise.ahk
#Include ..\core\Globals.ahk
#Include ..\core\Win32API.ahk
#Include ..\core\App.ahk
#Include ..\core\ErrorLogger.ahk
#Include ..\core\Autostart.ahk
#Include ..\core\Theme.ahk
#Include ..\core\ConfigManager.ahk
#Include ..\core\CaptureEngine.ahk
#Include ..\core\WebViewManager.ahk
#Include ..\modules\Workspaces\WindowMover.ahk
#Include ..\modules\Workspaces\WorkspaceManager.ahk
#Include ..\modules\Workspaces\PocketManager.ahk
#Include ..\modules\Workspaces\PinnedBorderManager.ahk
#Include ..\modules\AltTab\CrossWorkspaceAltTab.ahk
#Include ..\modules\Workspaces\WheelSwitcher.ahk
#Include ..\modules\Workspaces\RadialMenu.ahk
#Include ..\modules\Workspaces\AppRules.ahk
#Include ..\modules\TitleBar\TitleBarEngine.ahk
#Include ..\modules\Overview\OverviewController.ahk
#Include ..\modules\Peeker\LayerPeeker.ahk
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
    genExit := RunWait('"' A_AhkPath '" /ErrorStdOut=UTF-8 /force "' A_ScriptDir '\..\tools\gen_defaults.ahk" check', , "Hide")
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
    peekerUiExit := RunWait('"' A_ComSpec '" /c node "' A_ScriptDir '\..\tools\check_peeker_ui.js"', , "Hide")
    AssertEq("peeker UI checks pass", peekerUiExit, 0)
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

; ----------------------------------------------------- RadialMenu & Schema v5

AssertEq("schema version is 5", ConfigManager.SchemaVersion, 5)
AssertEq("default radial_menu bind", JSON.Dump(defaults["hotkeys"]["profiles"]["default"]["radial_menu"]), '["LAlt + MButton"]')
AssertEq("default pocket_summon bind", JSON.Dump(defaults["hotkeys"]["profiles"]["default"]["pocket_summon"]), '["LAlt + V"]')
AssertEq("default radial deadzone", defaults["general"]["radialMenu"]["deadzonePx"], 28)
AssertEq("default radial radius", defaults["general"]["radialMenu"]["radiusPx"], 132)
AssertEq("default radial maxWorkspaces", defaults["general"]["radialMenu"]["maxWorkspaces"], 8)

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
AssertTrue("schema v3 migrates to v5", ConfigManager.Migrate(v3Def))
AssertEq("v4 migrates default pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["default"]["pocket_summon"]), '["NumLock + V"]')
AssertEq("v4 adds radial_menu to default", JSON.Dump(v3Def["hotkeys"]["profiles"]["default"]["radial_menu"]), '["NumLock + MButton"]')
AssertEq("v4 preserves custom pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["custom"]["pocket_summon"]), '["Ctrl + P"]')
AssertEq("v4 adds radial_menu to custom", JSON.Dump(v3Def["hotkeys"]["profiles"]["custom"]["radial_menu"]), '["NumLock + MButton"]')
AssertEq("v4 migrates altprof pocket_summon", JSON.Dump(v3Def["hotkeys"]["profiles"]["altprof"]["pocket_summon"]), '["CapsLock + V"]')
AssertEq("v4 adds altprof radial_menu", JSON.Dump(v3Def["hotkeys"]["profiles"]["altprof"]["radial_menu"]), '["CapsLock + MButton"]')
AssertEq("v3 migration stamps schema version 5", v3Def["configVersion"], 5)
AssertTrue("v3->v5 migration is idempotent", !ConfigManager.Migrate(v3Def))

; Schema v4 -> v5 migration + numeric activeProfile
v4Cfg := Map(
    "configVersion", 4,
    "hotkeys", Map(
        "activeProfile", 1,
        "primaryModifiers", Map("1", "NumLock"),
        "profiles", Map(
            "1", Map(
                "__PRIMARY_MODIFIER__", ["LAlt"],
                "window_mouse_modifier", ["NumLock"],
                "window_close", ["LAlt + Alt + Q"]
            )
        )
    ),
    "appearance", Map(
        "osd", Map("backgroundColor", "#223344", "backgroundOpacity", 100, "textColor", "#EEEEEE", "borderColor", "#556677"),
        "colors", Map("workspaceBorderHover", "#12AB34")
    )
)
AssertTrue("schema v4 migrates to v5", ConfigManager.Migrate(v4Cfg))
AssertEq("v4->v5 stamps version 5", v4Cfg["configVersion"], 5)
AssertEq("v4->v5 normalizes numeric activeProfile type", Type(v4Cfg["hotkeys"]["activeProfile"]), "String")
AssertEq("v4->v5 normalizes numeric activeProfile value", v4Cfg["hotkeys"]["activeProfile"], "1")
AssertEq("v4->v5 initializes peeker mode", v4Cfg["general"]["peeker"]["mode"], "new")
AssertTrue("v4->v5 removes __PRIMARY_MODIFIER__", !v4Cfg["hotkeys"]["profiles"]["1"].Has("__PRIMARY_MODIFIER__"))
AssertEq("v4->v5 adds default layer_peeker", JSON.Dump(v4Cfg["hotkeys"]["profiles"]["1"]["layer_peeker"]), '["Alt + Ctrl"]')
AssertEq("v4->v5 synthesizes legacy_peeker from mouse modifier", JSON.Dump(v4Cfg["hotkeys"]["profiles"]["1"]["legacy_peeker"]), '["NumLock + LButton"]')
AssertEq("v4->v5 deduplicates LAlt + Alt", JSON.Dump(v4Cfg["hotkeys"]["profiles"]["1"]["window_close"]), '["LAlt + Q"]')
AssertEq("v4->v5 snapshots radial bgColor", v4Cfg["appearance"]["radialMenu"]["backgroundColor"], "#223344")
AssertEq("v4->v5 clamps radial bgOpacity to 94", v4Cfg["appearance"]["radialMenu"]["backgroundOpacity"], 94)
AssertEq("v4->v5 snapshots radial accentColor", v4Cfg["appearance"]["radialMenu"]["accentColor"], "#12AB34")
AssertTrue("v4->v5 migration is idempotent", !ConfigManager.Migrate(v4Cfg))

; Schema v6 -> v5 downgrade/cleanup migration
v6Cfg := Map(
    "configVersion", 6,
    "general", Map("peeker", Map("mode", "bogus")),
    "appearance", Map("radialMenu", Map("design", "glass", "backgroundColor", "#1A1A1A")),
    "hotkeys", Map(
        "activeProfile", 1,
        "profiles", Map("1", Map("__PRIMARY_MODIFIER__", ["LAlt"], "layer_peeker", ["Ctrl + Shift"]))
    )
)
AssertTrue("schema v6 migrates down to v5", ConfigManager.Migrate(v6Cfg))
AssertEq("v6->v5 stamps version 5", v6Cfg["configVersion"], 5)
AssertEq("v6->v5 resets invalid peeker mode", v6Cfg["general"]["peeker"]["mode"], "new")
AssertTrue("v6->v5 strips radialMenu.design", !v6Cfg["appearance"]["radialMenu"].Has("design"))
AssertTrue("v6->v5 strips __PRIMARY_MODIFIER__", !v6Cfg["hotkeys"]["profiles"]["1"].Has("__PRIMARY_MODIFIER__"))
AssertEq("v6->v5 keeps custom layer_peeker", JSON.Dump(v6Cfg["hotkeys"]["profiles"]["1"]["layer_peeker"]), '["Ctrl + Shift"]')
AssertEq("v6->v5 adds fallback legacy_peeker", JSON.Dump(v6Cfg["hotkeys"]["profiles"]["1"]["legacy_peeker"]), '["LAlt + LButton"]')
AssertTrue("v6->v5 migration is idempotent", !ConfigManager.Migrate(v6Cfg))

; PrepareImported & HotkeyManager with numeric activeProfile 1
impNum := ConfigManager.PrepareImported(Map(
    "hotkeys", Map(
        "activeProfile", 1,
        "primaryModifiers", Map("1", "NumLock"),
        "profiles", Map("1", Map("window_close", ["NumLock + Q"]))
    )
))
AssertEq("PrepareImported normalizes activeProfile type", Type(impNum["hotkeys"]["activeProfile"]), "String")
AssertEq("PrepareImported normalizes activeProfile value", impNum["hotkeys"]["activeProfile"], "1")
ConfigManager.configData := impNum
AssertEq("HotkeyManager activeProfile stringifies numeric 1", HotkeyManager.GetActiveProfileName(), "1")
AssertEq("HotkeyManager GetPrimaryModifier reads profile 1", HotkeyManager.GetPrimaryModifier(), "NumLock")
AssertTrue("HotkeyManager _GetProfileBinds resolves profile 1", HotkeyManager._GetProfileBinds().Has("window_close"))
ConfigManager.configData := Map()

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
; 9 sectors + 10->9 clamp
AssertEq("radial 9-ws sector 1", RadialMenu.HitTest(0, -60, 9, 28), 1)
AssertEq("radial 9-ws sector 2", RadialMenu.HitTest(39, -46, 9, 28), 2)
AssertEq("radial 9-ws sector 3", RadialMenu.HitTest(59, -10, 9, 28), 3)
AssertEq("radial 9-ws sector 4", RadialMenu.HitTest(52, 30, 9, 28), 4)
AssertEq("radial 9-ws sector 5", RadialMenu.HitTest(21, 56, 9, 28), 5)
AssertEq("radial 9-ws sector 6", RadialMenu.HitTest(-21, 56, 9, 28), 6)
AssertEq("radial 9-ws sector 7", RadialMenu.HitTest(-52, 30, 9, 28), 7)
AssertEq("radial 9-ws sector 8", RadialMenu.HitTest(-59, -10, 9, 28), 8)
AssertEq("radial 9-ws sector 9", RadialMenu.HitTest(-39, -46, 9, 28), 9)
AssertEq("radial 10-ws clamps to 9", RadialMenu.HitTest(-39, -46, 10, 28), 9)

; OsdRenderer.ResolveRadialStyle()
ConfigManager.configData := Map()
radDef := OsdRenderer.ResolveRadialStyle()
AssertEq("radial style default bgColor", radDef.bgColor, "#1A1A1A")
AssertEq("radial style default bgOpacity", radDef.bgOpacity, 94)
AssertEq("radial style default bgAlpha", radDef.bgAlpha, Round(94 * 2.55))
AssertEq("radial style default fillOpacity", radDef.fillOpacity, 100)
AssertEq("radial style default fillFactor", radDef.fillFactor, 1.0)
AssertEq("radial style default textColor", radDef.textColor, "#FFFFFF")
AssertEq("radial style default borderColor", radDef.borderColor, "#3D3D3D")
AssertEq("radial style default accentColor", radDef.accentColor, "#0078D7")

ConfigManager.configData := Map("appearance", Map("radialMenu", Map(
    "backgroundColor", "#112233",
    "backgroundOpacity", 150,
    "fillOpacity", 150,
    "textColor", "aabbcc",
    "borderColor", "bad",
    "accentColor", "#ff5500"
)))
radCust := OsdRenderer.ResolveRadialStyle()
AssertEq("radial style custom bgColor", radCust.bgColor, "#112233")
AssertEq("radial style clamps opacity high", radCust.bgOpacity, 100)
AssertEq("radial style clamps fillOpacity high", radCust.fillOpacity, 100)
AssertEq("radial style normalizes bare hex", radCust.textColor, "#AABBCC")
AssertEq("radial style invalid borderColor falls back", radCust.borderColor, "#3D3D3D")
AssertEq("radial style uppercases accentColor", radCust.accentColor, "#FF5500")

ConfigManager.configData := Map("appearance", Map("radialMenu", Map("fillOpacity", -10)))
radZero := OsdRenderer.ResolveRadialStyle()
AssertEq("radial style clamps fillOpacity low", radZero.fillOpacity, 0)
AssertEq("radial style fillFactor 0", radZero.fillFactor, 0.0)

ConfigManager.configData := Map("appearance", Map("radialMenu", Map("fillOpacity", "bad")))
radBad := OsdRenderer.ResolveRadialStyle()
AssertEq("radial style invalid fillOpacity falls back", radBad.fillOpacity, 100)
ConfigManager.configData := Map()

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
AssertTrue("settings JS registers layer_peeker", InStr(settingsJs, '"layer_peeker"') > 0)
AssertTrue("settings JS registers legacy_peeker", InStr(settingsJs, '"legacy_peeker"') > 0)
AssertTrue("settings expose radial deadzone", InStr(settingsHtmlText, 'id="gen_radial_deadzonePx"') > 0)
AssertTrue("settings expose radial radius", InStr(settingsHtmlText, 'id="gen_radial_radiusPx"') > 0)
AssertTrue("settings expose radial maxWorkspaces", InStr(settingsHtmlText, 'id="gen_radial_maxWorkspaces"') > 0)
AssertTrue("settings omit #app_radial_design", !InStr(settingsHtmlText, 'id="app_radial_design"') && !InStr(settingsHtmlText, "appearance.radialMenu.design"))
AssertTrue("defaults.js omits radialMenu.design", !InStr(jsDefaults, '"design"', , InStr(jsDefaults, '"radialMenu"')))
for ctrlId in ["col_radial_bgColor", "app_radial_bgOpacity", "col_radial_textColor",
               "col_radial_borderColor", "col_radial_accentColor",
               "gen_peeker_mode", "gen_peeker_activateByModifierClick", "gen_peeker_hoverAutoSelect"] {
    AssertTrue("settings expose control " ctrlId, InStr(settingsHtmlText, 'id="' ctrlId '"') > 0)
}
for key in ["act_radial_menu", "act_radial_menu_desc", "groupRadialMenu",
            "radialDeadzonePx", "radialDeadzonePx_desc", "radialRadiusPx", "radialRadiusPx_desc",
            "radialMaxWorkspaces", "radialMaxWorkspaces_desc", "groupRadialDesign",
            "radialBgColor", "radialBgColor_desc", "radialBgOpacity", "radialBgOpacity_desc",
            "radialTextColor", "radialTextColor_desc", "radialBorderColor", "radialBorderColor_desc",
            "radialAccentColor", "radialAccentColor_desc",
            "act_layer_peeker", "act_layer_peeker_desc", "act_legacy_peeker", "act_legacy_peeker_desc",
            "groupPeeker", "peekerMode", "peekerMode_desc", "peekerMode_new", "peekerMode_legacy",
            "peekerActivateByClick", "peekerActivateByClick_desc",
            "peekerHoverAutoSelect", "peekerHoverAutoSelect_desc",
            "peekerBindBlockedByClick", "peekerBindDisabledByMode"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; ----------------------------------------------------- Peeker & Border-Crossing

ConfigManager.configData := Map()
AssertEq("peeker mode defaults to new", HotkeyManager.GetPeekerMode(), "new")
AssertTrue("modifier+click disabled by default", !HotkeyManager.IsPeekerModifierClickEnabled())

ConfigManager.configData := Map("general", Map("peeker", Map("mode", "bogus", "activateByModifierClick", true)))
AssertEq("invalid peeker mode falls back to new", HotkeyManager.GetPeekerMode(), "new")
AssertTrue("modifier+click active in new mode", HotkeyManager.IsPeekerModifierClickEnabled())

ConfigManager.configData := Map("general", Map("peeker", Map("mode", "legacy", "activateByModifierClick", true)))
AssertEq("legacy peeker mode recognized", HotkeyManager.GetPeekerMode(), "legacy")
AssertTrue("modifier+click disabled in legacy mode", !HotkeyManager.IsPeekerModifierClickEnabled())

; MatchMouseDragTapAction (new click vs legacy vs disabled)
ConfigManager.configData := Map(
    "general", Map("peeker", Map("mode", "new", "activateByModifierClick", false)),
    "hotkeys", Map("activeProfile", "default", "profiles", Map("default", Map("window_mouse_modifier", ["NumLock"], "legacy_peeker", ["NumLock + LButton"])))
)
AssertEq("new mode without modifier+click ignores LButton tap", HotkeyManager.MatchMouseDragTapAction("NumLock", "LButton", (k) => (k == "NumLock")), 0)

ConfigManager.configData["general"]["peeker"]["activateByModifierClick"] := true
newTap := HotkeyManager.MatchMouseDragTapAction("NumLock", "LButton", (k) => (k == "NumLock"))
AssertTrue("new mode with modifier+click triggers new_click", (newTap is Map) && newTap["kind"] == "new_click" && newTap["shortcut"] == "NumLock")
AssertEq("new mode with modifier+click ignores RButton tap", HotkeyManager.MatchMouseDragTapAction("NumLock", "RButton", (k) => (k == "NumLock")), 0)

ConfigManager.configData["general"]["peeker"]["mode"] := "legacy"
legTap := HotkeyManager.MatchMouseDragTapAction("NumLock", "LButton", (k) => (k == "NumLock"))
AssertTrue("legacy mode matches legacy_peeker LButton tap", (legTap is Map) && legTap["kind"] == "legacy" && legTap["shortcut"] == "NumLock + LButton")
AssertEq("legacy mode ignores unmatched RButton tap", HotkeyManager.MatchMouseDragTapAction("NumLock", "RButton", (k) => (k == "NumLock")), 0)

; Token helpers & lock state tracking
AssertTrue("Alt + Ctrl is pure modifier shortcut", HotkeyManager.IsPureModifierShortcut("Alt + Ctrl"))
AssertTrue("NumLock is pure modifier shortcut", HotkeyManager.IsPureModifierShortcut("NumLock"))
AssertTrue("LAlt + Q is not pure modifier shortcut", !HotkeyManager.IsPureModifierShortcut("LAlt + Q"))
AssertTrue("NumLock is lock token", HotkeyManager.IsLockToken("numlock"))
AssertTrue("ShortcutContainsToken matches generic Alt for LAlt", HotkeyManager.ShortcutContainsToken("Alt + Ctrl", "LAlt"))
AssertTrue("ShortcutContainsToken matches NumLock", HotkeyManager.ShortcutContainsToken("NumLock", "NumLock"))

HotkeyManager.lockHeld := Map()
HotkeyManager.lockTapUsed := Map()
HotkeyManager._OnLockKeyDown("NumLock", false, false, false)
AssertTrue("lockHeld tracks NumLock down", HotkeyManager.lockHeld.Get("NumLock", false))
HotkeyManager.MarkActiveLocksUsed()
AssertTrue("MarkActiveLocksUsed marks held NumLock", HotkeyManager.lockTapUsed.Get("NumLock", false))
HotkeyManager._OnLockKeyUp("NumLock", false, false, false)
AssertTrue("lockHeld clears NumLock on up", !HotkeyManager.lockHeld.Get("NumLock", false))
AssertTrue("lockTapUsed clears NumLock on up", !HotkeyManager.lockTapUsed.Get("NumLock", false))

; SortPreviewByArea & HitTestPreview / HitTestAllPreview
pkItems := [
    { hwnd: 100, rect: { x: 0, y: 0, w: 400, h: 300 }, origZ: 1, isTopMost: false, alphaModified: true },
    { hwnd: 200, rect: { x: 50, y: 50, w: 100, h: 100 }, origZ: 2, isTopMost: false, alphaModified: true },
    { hwnd: 300, rect: { x: 10, y: 10, w: 100, h: 100 }, origZ: 3, isTopMost: true, alphaModified: false }
]
pkSorted := LayerPeeker.SortPreviewByArea(pkItems)
AssertEq("SortPreviewByArea puts smaller area first", pkSorted[1].hwnd, 200)
AssertEq("SortPreviewByArea preserves input order on area tie", pkSorted[2].hwnd, 300)
AssertEq("SortPreviewByArea puts largest last", pkSorted[3].hwnd, 100)
AssertEq("HitTestPreview picks first hit", LayerPeeker.HitTestPreview(75, 75, pkSorted), 200)
AssertEq("HitTestAllPreview returns all hits in order", JSON.Dump(LayerPeeker.HitTestAllPreview(75, 75, pkSorted)), "[200, 300, 100]")
AssertEq("HitTestPreview returns 0 outside rects", LayerPeeker.HitTestPreview(999, 999, pkSorted), 0)

; Border-Crossing PickHoverCrossingTarget
prevInside := Map(100, true)
AssertEq("border-crossing switches when entering new window", LayerPeeker.PickHoverCrossingTarget([200, 100], prevInside, pkSorted, 100), 200)
prevInside2 := Map(200, true, 100, true)
AssertEq("border-crossing preserves current selection when no border crossed", LayerPeeker.PickHoverCrossingTarget([200, 100], prevInside2, [100, 200], 200), 0)
AssertEq("border-crossing falls back to topmost remaining when leaving selected", LayerPeeker.PickHoverCrossingTarget([100], prevInside2, [200, 100], 200), 100)
AssertEq("border-crossing returns 0 when leaving all windows", LayerPeeker.PickHoverCrossingTarget([], prevInside2, [200, 100], 200), 0)

; BuildRestorePlan (normal confirm vs cancelled)
planConfirm := LayerPeeker.BuildRestorePlan(pkSorted, 200, false)
AssertEq("BuildRestorePlan confirm activateHwnd", planConfirm.activateHwnd, 200)
AssertEq("BuildRestorePlan confirm removeTopMost skips orig topmost", JSON.Dump(planConfirm.removeTopMost), "[100, 200]")
AssertEq("BuildRestorePlan confirm restoreNormal skips selected and topmost", JSON.Dump(planConfirm.restoreNormal), "[100]")
AssertEq("BuildRestorePlan confirm restoreAlpha preserves origZ order", planConfirm.restoreAlpha[1].hwnd, 100)

planCancel := LayerPeeker.BuildRestorePlan(pkSorted, 200, true)
AssertEq("BuildRestorePlan cancel clears activateHwnd", planCancel.activateHwnd, 0)
AssertEq("BuildRestorePlan cancel restores all non-topmost", JSON.Dump(planCancel.restoreNormal), "[100, 200]")

; BuildRestorePlan with origZOrder (restorePlacements)
pkEntriesZ := [
    { hwnd: 1001, origZ: 2, isTopMost: false },
    { hwnd: 1002, origZ: 3, isTopMost: false },
    { hwnd: 1003, origZ: 4, isTopMost: false }
]
; Scenario 1: [MaxWin, F1, F2, F3], selected=F2, cancelled=false
planZ1 := LayerPeeker.BuildRestorePlan(pkEntriesZ, 1002, false, [9001, 1001, 1002, 1003])
AssertEq("BuildRestorePlan Z1 activateHwnd", planZ1.activateHwnd, 1002)
AssertEq("BuildRestorePlan Z1 count", planZ1.restorePlacements.Length, 2)
AssertEq("BuildRestorePlan Z1 F1 hwnd", planZ1.restorePlacements[1].hwnd, 1001)
AssertEq("BuildRestorePlan Z1 F1 under MaxWin", planZ1.restorePlacements[1].insertAfter, 9001)
AssertEq("BuildRestorePlan Z1 F3 hwnd", planZ1.restorePlacements[2].hwnd, 1003)
AssertEq("BuildRestorePlan Z1 F3 under F1", planZ1.restorePlacements[2].insertAfter, 1001)

; Scenario 2: [F1, MaxWin, F2, MaxWin2, F3], selected=F2, cancelled=false
planZ2 := LayerPeeker.BuildRestorePlan(pkEntriesZ, 1002, false, [1001, 9001, 1002, 9002, 1003])
AssertEq("BuildRestorePlan Z2 count", planZ2.restorePlacements.Length, 2)
AssertEq("BuildRestorePlan Z2 F1 hwnd", planZ2.restorePlacements[1].hwnd, 1001)
AssertEq("BuildRestorePlan Z2 F1 at HWND_TOP", planZ2.restorePlacements[1].insertAfter, 0)
AssertEq("BuildRestorePlan Z2 F3 hwnd", planZ2.restorePlacements[2].hwnd, 1003)
AssertEq("BuildRestorePlan Z2 F3 under MaxWin2", planZ2.restorePlacements[2].insertAfter, 9002)

; Scenario 3: [MaxWin, F1, F2], selected=F1, cancelled=true
pkEntriesZ3 := [
    { hwnd: 1001, origZ: 2, isTopMost: false },
    { hwnd: 1002, origZ: 3, isTopMost: false }
]
planZ3 := LayerPeeker.BuildRestorePlan(pkEntriesZ3, 1001, true, [9001, 1001, 1002])
AssertEq("BuildRestorePlan Z3 cancel activateHwnd", planZ3.activateHwnd, 0)
AssertEq("BuildRestorePlan Z3 count", planZ3.restorePlacements.Length, 2)
AssertEq("BuildRestorePlan Z3 F1 under MaxWin", planZ3.restorePlacements[1].hwnd, 1001)
AssertEq("BuildRestorePlan Z3 F1 insertAfter MaxWin", planZ3.restorePlacements[1].insertAfter, 9001)
AssertEq("BuildRestorePlan Z3 F2 under F1", planZ3.restorePlacements[2].hwnd, 1002)
AssertEq("BuildRestorePlan Z3 F2 insertAfter F1", planZ3.restorePlacements[2].insertAfter, 1001)

; Scenario 4: [T1, MaxWin, F1, F2] where T1 is orig topmost, selected=F2
pkEntriesZ4 := [
    { hwnd: 2001, origZ: 1, isTopMost: true },
    { hwnd: 1001, origZ: 3, isTopMost: false },
    { hwnd: 1002, origZ: 4, isTopMost: false }
]
planZ4 := LayerPeeker.BuildRestorePlan(pkEntriesZ4, 1002, false, [2001, 9001, 1001, 1002])
AssertEq("BuildRestorePlan Z4 count", planZ4.restorePlacements.Length, 1)
AssertEq("BuildRestorePlan Z4 F1 hwnd", planZ4.restorePlacements[1].hwnd, 1001)
AssertEq("BuildRestorePlan Z4 F1 under MaxWin not T1", planZ4.restorePlacements[1].insertAfter, 9001)

; LayerPeeker Start / Wheel / OnTriggerKeyUp / Cancel + SuppressedRelease with mock ops
pkState := { held: true, restored: 0, activated: 0 }
pkOps := {
    hoverAutoSelect: false,
    isShortcutHeld: (_, sc) => pkState.held,
    getCursor: (*) => { x: 75, y: 75 },
    isAlive: (_, h) => true,
    collect: (*) => {
        entries: [
            { hwnd: 11, rect: { x: 0, y: 0, w: 400, h: 300 }, origZ: 1, origExStyle: 0, isTopMost: false, origLayered: false, hasAlpha: false, origAlpha: 255, canDim: true },
            { hwnd: 22, rect: { x: 50, y: 50, w: 120, h: 120 }, origZ: 2, origExStyle: 0, isTopMost: false, origLayered: false, hasAlpha: false, origAlpha: 255, canDim: true }
        ],
        zOrder: [11, 22]
    },
    getForeground: (*) => 11,
    maskAlt: (*) => 0,
    applyPreviewOrder: (*) => 0,
    applyOpacity: (*) => 0,
    showBorder: (*) => 0,
    hideBorder: (*) => 0,
    restore: (_, plan) => (pkState.restored := plan),
    activate: (_, h) => (pkState.activated := h)
}
LayerPeeker.Reset()
AssertTrue("LayerPeeker.Start activates with mock ops", LayerPeeker.Start("NumLock", pkOps, true))
AssertTrue("LayerPeeker.IsActive is true after Start", LayerPeeker.IsActive())
AssertEq("LayerPeeker initial selection hits smallest under cursor", LayerPeeker.selectedHwnd, 22)
LayerPeeker.OnPreviewWheel(1)
AssertEq("LayerPeeker wheel cycles to next window", LayerPeeker.selectedHwnd, 11)
pkState.held := false
AssertTrue("LayerPeeker OnTriggerKeyUp ends preview on NumLock release", LayerPeeker.OnTriggerKeyUp("NumLock"))
AssertTrue("LayerPeeker inactive after release", !LayerPeeker.IsActive())
AssertEq("LayerPeeker activates cycled window on confirm", pkState.activated, 11)
AssertTrue("LayerPeeker restore plan populated on confirm", IsObject(pkState.restored) && pkState.restored.activateHwnd == 11)

pkState.held := true
pkState.activated := 0
pkState.restored := 0
AssertTrue("LayerPeeker restarts cleanly", LayerPeeker.Start("Alt + Ctrl", pkOps, false))
AssertTrue("LayerPeeker.Cancel succeeds", LayerPeeker.Cancel())
AssertTrue("LayerPeeker inactive after Cancel", !LayerPeeker.IsActive())
AssertEq("LayerPeeker Cancel does not activate selection", pkState.activated, 0)
AssertTrue("LayerPeeker Cancel restore plan clears activateHwnd", IsObject(pkState.restored) && pkState.restored.activateHwnd == 0)
AssertTrue("LayerPeeker suppresses held shortcut after Cancel", LayerPeeker.HasSuppressedShortcut())
AssertTrue("LayerPeeker blocks restart while shortcut still held", !LayerPeeker.Start("Alt + Ctrl", pkOps, false))
pkState.held := false
AssertTrue("CheckSuppressedRelease clears suppression on key up", LayerPeeker.CheckSuppressedRelease(pkOps))
AssertTrue("HasSuppressedShortcut false after release", !LayerPeeker.HasSuppressedShortcut())
LayerPeeker.Reset()

pkDeadAlive := Map(11, true, 22, true)
pkDeadOps := {
    hoverAutoSelect: false,
    isShortcutHeld: (_, sc) => true,
    getCursor: (*) => { x: 75, y: 75 },
    isAlive: (_, h) => pkDeadAlive.Get(h, false),
    collect: pkOps.collect,
    getForeground: pkOps.getForeground,
    maskAlt: pkOps.maskAlt,
    applyPreviewOrder: pkOps.applyPreviewOrder,
    applyOpacity: pkOps.applyOpacity,
    showBorder: pkOps.showBorder,
    hideBorder: pkOps.hideBorder,
    restore: pkOps.restore,
    activate: pkOps.activate
}
AssertTrue("LayerPeeker starts for dead-window test", LayerPeeker.Start("NumLock", pkDeadOps, true))
AssertEq("LayerPeeker selects 22 before close", LayerPeeker.selectedHwnd, 22)
pkDeadAlive[22] := false
LayerPeeker._PollTick()
AssertTrue("LayerPeeker cleans dead window when hoverAutoSelect=false", !LayerPeeker.entryByHwnd.Has(22))
AssertEq("LayerPeeker reselects surviving window when selected closes", LayerPeeker.selectedHwnd, 11)
AssertTrue("LayerPeeker stays active with remaining window", LayerPeeker.IsActive())
LayerPeeker.Reset()
ConfigManager.configData := Map()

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

; ----------------------------------------------------- Drag + SwitchWorkspace carry

wsWindowOrder := Map()
dragMap := Map(
    101, { mon: 1, ws: 1, isOffscreen: false, x: 100, y: 120, w: 800, h: 600, isMax: false },
    102, { mon: 1, ws: 0, isOffscreen: false, x: 50, y: 50, w: 400, h: 300, isMax: false },
    103, { mon: 2, ws: 1, isOffscreen: false, x: 2600, y: 100, w: 700, h: 500, isMax: false }
)
wsWindowOrder["1_1"] := [101]
wsWindowOrder["1_3"] := [201]

AssertEq("ResolveCarriedDragWindow rejects 0", ResolveCarriedDragWindow(0, dragMap, 1, 3), 0)
AssertEq("ResolveCarriedDragWindow rejects unmanaged", ResolveCarriedDragWindow(999, dragMap, 1, 3), 0)
AssertEq("ResolveCarriedDragWindow rejects pocket ws=0", ResolveCarriedDragWindow(102, dragMap, 1, 3), 0)
AssertEq("ResolveCarriedDragWindow rejects other monitor without cross-mon", ResolveCarriedDragWindow(103, dragMap, 1, 3), 0)
AssertEq("ResolveCarriedDragWindow accepts same monitor", ResolveCarriedDragWindow(101, dragMap, 1, 3), 101)
AssertEq("ResolveCarriedDragWindow accepts cross-monitor drag onto targetMon", ResolveCarriedDragWindow(103, dragMap, 1, 3, 1), 103)

savedCalls := []
carryOk := CarryDraggedWindowState(101, 1, 3, dragMap, 220, 240, 810, 610, "", (h, info) => savedCalls.Push(h))
AssertTrue("CarryDraggedWindowState succeeds for managed window", carryOk)
AssertEq("CarryDraggedWindowState updates mon", dragMap[101].mon, 1)
AssertEq("CarryDraggedWindowState updates ws", dragMap[101].ws, 3)
AssertEq("CarryDraggedWindowState clears isOffscreen", dragMap[101].isOffscreen ? 1 : 0, 0)
AssertEq("CarryDraggedWindowState updates x", dragMap[101].x, 220)
AssertEq("CarryDraggedWindowState updates y", dragMap[101].y, 240)
AssertEq("CarryDraggedWindowState removes from old ws order", wsWindowOrder["1_1"].Length, 0)
AssertEq("CarryDraggedWindowState appends to target ws order", JSON.Dump(wsWindowOrder["1_3"]), "[201, 101]")
AssertEq("CarryDraggedWindowState invokes SaveWindowProps callback", savedCalls.Length, 1)
AssertTrue("CarryDraggedWindowState refuses pocket ws=0", !CarryDraggedWindowState(102, 1, 3, dragMap))
AssertEq("Pocket window stays on ws=0", dragMap[102].ws, 0)
wsWindowOrder := Map()

; ------------------------------------------ Cross-monitor Overview rehoming

monRects := [
    { mon: 1, l: 0, t: 0, r: 2560, b: 1440 },
    { mon: 2, l: 3200, t: 0, r: 4550, b: 2400 },
    { mon: 3, l: -1920, t: -100, r: 0, b: 980 }
]
AssertEq("ResolveMonitorFromRects matches primary", ResolveMonitorFromRects(100, 100, monRects), 1)
AssertEq("ResolveMonitorFromRects matches offset monitor", ResolveMonitorFromRects(3500, 2000, monRects), 2)
AssertEq("ResolveMonitorFromRects matches negative coords", ResolveMonitorFromRects(-500, 100, monRects), 3)
AssertEq("ResolveMonitorFromRects rejects right edge exclusive", ResolveMonitorFromRects(2560, 100, monRects), 0)
AssertEq("ResolveMonitorFromRects returns 0 in gap", ResolveMonitorFromRects(2800, 500, monRects), 0)
AssertEq("ResolveMonitorFromRects returns 0 outside all", ResolveMonitorFromRects(9999, 9999, monRects), 0)
AssertEq("ResolveMonitorFromRects returns 0 for empty list", ResolveMonitorFromRects(10, 10, []), 0)

srcAreaA := { l: 0, t: 0, r: 2560, b: 1440 }
dstAreaB := { l: 3200, t: 0, r: 4550, b: 2400 }

; visible -> active targetWs on same monitor
p1 := ComputeRehomeGeometry({ mon: 1, ws: 1, isOffscreen: false, x: 100, y: 120, w: 800, h: 600, isMax: false }, 0, srcAreaA, 1, 2, 2)
AssertTrue("Rehome visible->active same mon not sameSlot", !p1.sameSlot)
AssertTrue("Rehome visible->active same mon shouldBeVisible", p1.shouldBeVisible)
AssertTrue("Rehome visible->active same mon clears offscreen", !p1.isOffscreen)
AssertTrue("Rehome visible->active same mon no park", !p1.needParkOffscreen)
AssertEq("Rehome visible->active same mon keeps x", p1.x, 100)

; visible -> inactive targetWs on same monitor
p2 := ComputeRehomeGeometry({ mon: 1, ws: 1, isOffscreen: false, x: 100, y: 120, w: 800, h: 600, isMax: false }, 0, srcAreaA, 1, 3, 2)
AssertTrue("Rehome visible->inactive same mon sets offscreen", p2.isOffscreen)
AssertTrue("Rehome visible->inactive same mon parks offscreen", p2.needParkOffscreen)
AssertTrue("Rehome visible->inactive same mon no repark", !p2.needReparkOffscreen)

; offscreen -> active targetWs on same monitor
p3 := ComputeRehomeGeometry({ mon: 1, ws: 3, isOffscreen: true, x: 150, y: 160, w: 700, h: 500, isMax: false }, 0, srcAreaA, 1, 2, 2)
AssertTrue("Rehome offscreen->active same mon visible", p3.shouldBeVisible)
AssertTrue("Rehome offscreen->active same mon clears offscreen", !p3.isOffscreen)
AssertTrue("Rehome offscreen->active same mon no park", !p3.needParkOffscreen)

; offscreen -> inactive targetWs on same monitor
p4 := ComputeRehomeGeometry({ mon: 1, ws: 3, isOffscreen: true, x: 150, y: 160, w: 700, h: 500, isMax: false }, 0, srcAreaA, 1, 4, 2)
AssertTrue("Rehome offscreen->inactive same mon stays offscreen", p4.isOffscreen)
AssertTrue("Rehome offscreen->inactive same mon no park", !p4.needParkOffscreen)
AssertTrue("Rehome offscreen->inactive same mon no repark", !p4.needReparkOffscreen)

; cross-monitor visible -> inactive targetWs remaps and parks without overwrite
p5 := ComputeRehomeGeometry({ mon: 1, ws: 1, isOffscreen: false, x: 100, y: 100, w: 2000, h: 1200, isMax: false }, srcAreaA, dstAreaB, 2, 3, 1)
AssertTrue("Rehome cross-mon normal marks crossMon", p5.crossMon)
AssertTrue("Rehome cross-mon normal remaps into dst x", p5.x >= dstAreaB.l && p5.x + p5.w <= dstAreaB.r)
AssertTrue("Rehome cross-mon normal clamps width to dst", p5.w == 1350)
AssertTrue("Rehome cross-mon normal parks offscreen", p5.needParkOffscreen)
AssertTrue("Rehome cross-mon normal sets offscreen", p5.isOffscreen)

; cross-monitor offscreen -> inactive targetWs remaps and reparks
p6 := ComputeRehomeGeometry({ mon: 1, ws: 2, isOffscreen: true, x: 200, y: 200, w: 900, h: 700, isMax: false }, srcAreaA, dstAreaB, 2, 4, 1)
AssertTrue("Rehome cross-mon offscreen->inactive reparks", p6.needReparkOffscreen)
AssertTrue("Rehome cross-mon offscreen->inactive no park", !p6.needParkOffscreen)
AssertTrue("Rehome cross-mon offscreen->inactive remaps into dst", p6.x >= dstAreaB.l && p6.y >= dstAreaB.t)

; cross-monitor maximized -> active targetWs restores before move and re-maximizes
p7 := ComputeRehomeGeometry({ mon: 1, ws: 1, isOffscreen: false, x: 0, y: 0, w: 2560, h: 1440, isMax: true }, srcAreaA, dstAreaB, 2, 1, 1)
AssertTrue("Rehome cross-mon max sets isMax", p7.isMax)
AssertEq("Rehome cross-mon max rect x", p7.x, dstAreaB.l)
AssertEq("Rehome cross-mon max rect w", p7.w, dstAreaB.r - dstAreaB.l)
AssertEq("Rehome cross-mon max rect h", p7.h, dstAreaB.b - dstAreaB.t)
AssertTrue("Rehome cross-mon max restores before move", p7.needRestoreBeforeMove)
AssertTrue("Rehome cross-mon max re-maximizes", p7.needShowMaximized)

; pocket window (ws=0) -> active workspace
p8 := ComputeRehomeGeometry({ mon: 1, ws: 0, isOffscreen: true, x: 100, y: 100, w: 600, h: 400, isMax: false }, srcAreaA, dstAreaB, 2, 1, 1)
AssertTrue("Rehome pocket ws=0 is not sameSlot", !p8.sameSlot)
AssertEq("Rehome pocket ws=0 updates ws", p8.ws, 1)
AssertEq("Rehome pocket ws=0 updates mon", p8.mon, 2)
AssertTrue("Rehome pocket ws=0 clears offscreen", !p8.isOffscreen)

; same slot reorder-only
p9 := ComputeRehomeGeometry({ mon: 2, ws: 3, isOffscreen: false, x: 3300, y: 100, w: 600, h: 400, isMax: false }, dstAreaB, dstAreaB, 2, 3, 3)
AssertTrue("Rehome same slot detected", p9.sameSlot)

; OverviewController.NormalizePointToBounds
n1 := OverviewController.NormalizePointToBounds(1280, 720, { x: 0, y: 0, w: 2560, h: 1440 })
AssertEq("NormalizePointToBounds center x", n1.nx, 0.5)
AssertEq("NormalizePointToBounds center y", n1.ny, 0.5)
n2 := OverviewController.NormalizePointToBounds(3875, 1200, { x: 3200, y: 0, w: 1350, h: 2400 })
AssertEq("NormalizePointToBounds offset mon x", n2.nx, 0.5)
AssertEq("NormalizePointToBounds offset mon y", n2.ny, 0.5)
n3 := OverviewController.NormalizePointToBounds(-100, 3000, { x: 0, y: 0, w: 2560, h: 1440 })
AssertEq("NormalizePointToBounds clamps low x", n3.nx, 0.0)
AssertEq("NormalizePointToBounds clamps high y", n3.ny, 1.0)
n4 := OverviewController.NormalizePointToBounds(50, 50, { x: 0, y: 0, w: 0, h: 0 })
AssertEq("NormalizePointToBounds degenerate w", n4.nx, 0.0)
AssertEq("NormalizePointToBounds degenerate h", n4.ny, 0.0)

ovCode := FileRead(A_ScriptDir "\..\modules\Overview\OverviewController.ahk", "UTF-8")
wsMgrCode := FileRead(A_ScriptDir "\..\modules\Workspaces\WorkspaceManager.ahk", "UTF-8")
AssertTrue("PocketManager RemoveWindow supports reassign flag", InStr(pocketCode, "RemoveWindow(hwnd, reassign := true)") > 0)
AssertTrue("WorkspaceManager SetWindowVisibility supports captureGeom flag", InStr(wsMgrCode, "SetWindowVisibility(hwnd, isVisible, captureGeom := true)") > 0)
AssertTrue("WorkspaceManager defines RehomeWindowsToDesktop", InStr(wsMgrCode, "RehomeWindowsToDesktop(hwnds, targetMon, targetWs, beforeHwnd := 0)") > 0)
AssertTrue("OverviewController handles WINDOW_DRAG_START", InStr(ovCode, "WINDOW_DRAG_START") > 0)
AssertTrue("OverviewController handles WINDOW_DRAG_DROP", InStr(ovCode, "WINDOW_DRAG_DROP") > 0)
AssertTrue("OverviewController emits DRAG_SYNC", InStr(ovCode, "DRAG_SYNC") > 0)
AssertTrue("OverviewController emits DRAG_DROP", InStr(ovCode, "DRAG_DROP") > 0)
AssertTrue("OverviewController emits DRAG_CLEAR", InStr(ovCode, "DRAG_CLEAR") > 0)

; ------------------------------------------------------- Pinned window border

; Defaults and backward-compatible merge when config lacks appearance.pinnedBorder
defCfgPb := ConfigManager.GetDefaultConfig()
AssertTrue("default config has appearance.pinnedBorder", defCfgPb.Has("appearance") && defCfgPb["appearance"].Has("pinnedBorder"))
pbDef := defCfgPb["appearance"]["pinnedBorder"]
AssertEq("pinnedBorder default enabled", pbDef["enabled"] ? 1 : 0, 1)
AssertEq("pinnedBorder default color", pbDef["color"], "#0078D7")
AssertEq("pinnedBorder default width", pbDef["width"], 2)
AssertEq("pinnedBorder default opacity", pbDef["opacity"], 90)

legacyNoPb := Map("configVersion", 5, "appearance", Map("settingsTheme", "dark"))
mergedNoPb := ConfigManager._MergeMaps(defCfgPb, legacyNoPb)
pbLegacy := PinnedBorderManager.ResolveStyle(mergedNoPb)
AssertTrue("legacy config without pinnedBorder defaults enabled", pbLegacy.enabled)
AssertEq("legacy config without pinnedBorder default color", pbLegacy.color, "#0078D7")
AssertEq("legacy config without pinnedBorder default width", pbLegacy.width, 2)
AssertEq("legacy config without pinnedBorder default opacity", pbLegacy.opacity, 90)

; Clamping, hex normalization, alpha calculation, and invalid inputs
pbCustom := PinnedBorderManager.ResolveStyle(Map("appearance", Map("pinnedBorder", Map(
    "enabled", 0,
    "color", "ff00aa",
    "width", 99,
    "opacity", -10
))))
AssertTrue("pinnedBorder respects enabled=0", !pbCustom.enabled)
AssertEq("pinnedBorder normalizes bare hex", pbCustom.color, "#FF00AA")
AssertEq("pinnedBorder strips hash for colorHex", pbCustom.colorHex, "FF00AA")
AssertEq("pinnedBorder clamps width high", pbCustom.width, 15)
AssertEq("pinnedBorder clamps opacity low", pbCustom.opacity, 0)
AssertEq("pinnedBorder alpha at opacity 0", pbCustom.alpha, 0)

pbLow := PinnedBorderManager.ResolveStyle(Map("appearance", Map("pinnedBorder", Map(
    "enabled", 1,
    "color", "not-a-color",
    "width", 0,
    "opacity", 150
))))
AssertEq("pinnedBorder invalid hex falls back", pbLow.color, "#0078D7")
AssertEq("pinnedBorder clamps width low", pbLow.width, 1)
AssertEq("pinnedBorder clamps opacity high", pbLow.opacity, 100)
AssertEq("pinnedBorder alpha at opacity 100", pbLow.alpha, 255)

; DPI scaling and tiny-window safe width clamping
AssertEq("pinnedBorder scaled width at 96 DPI", PinnedBorderManager.ComputeScaledWidth(2, 96), 2)
AssertEq("pinnedBorder scaled width at 144 DPI", PinnedBorderManager.ComputeScaledWidth(2, 144), 3)
AssertEq("pinnedBorder scaled width at 192 DPI", PinnedBorderManager.ComputeScaledWidth(3, 192), 6)
AssertEq("pinnedBorder effective width clamps to tiny window", PinnedBorderManager.ComputeEffectiveWidth(15, 192, 10, 8), 4)
AssertEq("pinnedBorder effective width zero on empty rect", PinnedBorderManager.ComputeEffectiveWidth(2, 96, 0, 100), 0)

; Visibility gating matrix
pbOnStyle := PinnedBorderManager.ResolveStyle(Map("appearance", Map("pinnedBorder", Map("enabled", true, "opacity", 90))))
pbOffStyle := PinnedBorderManager.ResolveStyle(Map("appearance", Map("pinnedBorder", Map("enabled", false, "opacity", 90))))
pbZeroStyle := PinnedBorderManager.ResolveStyle(Map("appearance", Map("pinnedBorder", Map("enabled", true, "opacity", 0))))
AssertTrue("ShouldShowBorder true when all guards pass", PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, true, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when disabled", !PinnedBorderManager.ShouldShowBorderForState(pbOffStyle, false, true, false, true, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when opacity is 0", !PinnedBorderManager.ShouldShowBorderForState(pbZeroStyle, false, true, false, true, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when Overview open", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, true, true, false, true, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when offscreen", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, true, true, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when desktop unpinned", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, false, true, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when not on active ws", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, true, false, true, true, false, false, true))
AssertTrue("ShouldShowBorder false when minimized", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, true, true, true, true, true, false, true))
AssertTrue("ShouldShowBorder false when cloaked", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, true, true, true, true, false, true, true))
AssertTrue("ShouldShowBorder false when not topmost", !PinnedBorderManager.ShouldShowBorderForState(pbOnStyle, false, true, false, true, true, true, false, false, false, true))

; SetWindowPos flags helper
AssertEq("SWP flags move only", PinnedBorderManager.ComputeSetWindowPosFlags(true, false, false, false), 0x0015)
AssertEq("SWP flags size only", PinnedBorderManager.ComputeSetWindowPosFlags(false, true, false, false), 0x0016)
AssertEq("SWP flags z+show only", PinnedBorderManager.ComputeSetWindowPosFlags(false, false, true, true), 0x0053)
AssertEq("SWP flags move+size+z", PinnedBorderManager.ComputeSetWindowPosFlags(true, true, true, false), 0x0010)

; Settings UI exposure and i18n keys
for id in ["app_pinnedBorder_enabled", "col_pinnedBorder_color", "text_pinnedBorder_color", "app_pinnedBorder_width", "app_pinnedBorder_opacity"] {
    AssertTrue("settings.html exposes " id, InStr(settingsHtmlText, 'id="' id '"') > 0)
}
for key in ["groupPinnedBorder", "pinnedBorderEnabled", "pinnedBorderEnabled_desc",
            "pinnedBorderColor", "pinnedBorderColor_desc",
            "pinnedBorderWidth", "pinnedBorderWidth_desc",
            "pinnedBorderOpacity", "pinnedBorderOpacity_desc"] {
    AssertEq("i18n key " key " exists in ru and en", CountText(i18nText, "    " key ":"), 2)
}

; Integration source wiring checks
pbCode := FileRead(A_ScriptDir "\..\modules\Workspaces\PinnedBorderManager.ahk", "UTF-8")
AssertTrue("PinnedBorderManager uses DWMWA_EXTENDED_FRAME_BOUNDS", InStr(pbCode, "DwmGetWindowAttribute") > 0 && InStr(pbCode, "GetWindowRect") > 0)
AssertTrue("PinnedBorderManager overlay styles include click-through+layered+noactivate+toolwindow",
    InStr(pbCode, "+ToolWindow") > 0 && InStr(pbCode, "+E0x80000") > 0 && InStr(pbCode, "+E0x20") > 0 && InStr(pbCode, "+E0x08000000") > 0)
AssertTrue("WorkspaceManager excludes PinnedBorderManager.IsBorderHwnd", InStr(wsMgrCode, "PinnedBorderManager.IsBorderHwnd") > 0)
AssertTrue("PocketManager excludes PinnedBorderManager.IsBorderHwnd", InStr(pocketCode, "PinnedBorderManager.IsBorderHwnd") > 0)
AssertTrue("LayerPeeker excludes PinnedBorderManager.IsBorderHwnd", InStr(peekerCode, "PinnedBorderManager.IsBorderHwnd") > 0)
AssertTrue("OverviewController notifies PinnedBorderManager", InStr(ovCode, "PinnedBorderManager.OnOverviewChanged") > 0)
AssertTrue("App.CleanExit shuts down PinnedBorderManager", InStr(FileRead(A_ScriptDir "\..\core\App.ahk", "UTF-8"), "PinnedBorderManager.Shutdown()") > 0)
AssertTrue("PinnedBorderManager uses GetWindowLongPtr instead of WinGetExStyle in Z-order walk", InStr(pbCode, "GetWindowLongPtr") > 0 && !InStr(pbCode, "WinGetExStyle"))
AssertTrue("WindowMover ResizeWindowWithMouse updates PinnedBorderManager", CountText(FileRead(A_ScriptDir "\..\modules\Workspaces\WindowMover.ahk", "UTF-8"), "PinnedBorderManager.UpdateBorder(winId)") >= 2)
AssertTrue("WorkspaceManager SwitchWorkspace early return syncs PinnedBorderManager", InStr(wsMgrCode, "PocketManager.ApplyLayerHierarchy()`n        PinnedBorderManager.SyncAll()") > 0 || InStr(wsMgrCode, "PocketManager.ApplyLayerHierarchy()`r`n        PinnedBorderManager.SyncAll()") > 0)

; ApplyConfig clears _previewStyle only for appearance / pinnedBorder changes
PinnedBorderManager._previewStyle := { enabled: true, color: "#112233", colorHex: "112233", width: 4, opacity: 50, alpha: 128 }
PinnedBorderManager.ApplyConfig("general.osd.fontSize")
AssertTrue("ApplyConfig keeps preview on unrelated setting", IsObject(PinnedBorderManager._previewStyle))
PinnedBorderManager.ApplyConfig("appearance.osd.borderColor")
AssertTrue("ApplyConfig keeps preview on unrelated appearance subkey", IsObject(PinnedBorderManager._previewStyle))
PinnedBorderManager.ApplyConfig("appearance.pinnedBorder.color")
AssertTrue("ApplyConfig clears preview on pinnedBorder change", !IsObject(PinnedBorderManager._previewStyle))
PinnedBorderManager._previewStyle := { enabled: true, color: "#112233", colorHex: "112233", width: 4, opacity: 50, alpha: 128 }
PinnedBorderManager.ApplyConfig("appearance")
AssertTrue("ApplyConfig clears preview on appearance root replace", !IsObject(PinnedBorderManager._previewStyle))

; ------------------------------------------------------- JSON round-trip & config repair

jsonSample := Chr(0xFEFF) '{"emptyArr":[],"numArr":[1,2],"emptyObj":{},"nestedEmpty":{"arr":[]}}'
jsonParsed := JSON.Load(jsonSample)
AssertTrue("JSON.Load handles UTF-8 BOM and empty array", jsonParsed.Has("emptyArr") && (jsonParsed["emptyArr"] is Array) && jsonParsed["emptyArr"].Length == 0)
AssertTrue("JSON.Load keeps non-empty array", jsonParsed.Has("numArr") && (jsonParsed["numArr"] is Array) && jsonParsed["numArr"].Length == 2)
AssertTrue("JSON.Load keeps empty object as Map", jsonParsed.Has("emptyObj") && (jsonParsed["emptyObj"] is Map) && jsonParsed["emptyObj"].Count == 0)
AssertTrue("JSON.Load keeps nested empty array", (jsonParsed["nestedEmpty"]["arr"] is Array) && jsonParsed["nestedEmpty"]["arr"].Length == 0)
AssertEq("JSON.Dump preserves empty array and object", JSON.Dump(Map("a", [], "b", Map())), '{"a": [], "b": {}}')

jsonCtrlMap := Map('key"quote' "`n", "val" Chr(0x01) Chr(0x1F) "`t`b`f\`"")
jsonCtrlDump := JSON.Dump(jsonCtrlMap)
AssertTrue("JSON.Dump escapes map keys and control chars", InStr(jsonCtrlDump, '\u0001') > 0 && InStr(jsonCtrlDump, '\u001f') > 0 && InStr(jsonCtrlDump, '\"quote\n') > 0)
jsonCtrlLoaded := JSON.Load(jsonCtrlDump)
AssertEq("JSON round-trip preserves escaped key and control chars", jsonCtrlLoaded['key"quote' "`n"], "val" Chr(0x01) Chr(0x1F) "`t`b`f\`"")

legacyEmptyMapCfg := Map(
    "hotkeys", Map("activeProfile", "pop", "profiles", Map("pop", Map("move_window_prefix", Map(), "window_pin", ["NumLock + E"]))),
    "rules", Map("groupedProcesses", Map(), "ignoreProcesses", Map(), "appAssignments", Map()),
    "workspaces", Map("maxWorkspacesPerMonitor", Map())
)
ConfigManager._RepairArrayFields(legacyEmptyMapCfg)
AssertTrue("RepairArrayFields converts empty hotkey map to array", legacyEmptyMapCfg["hotkeys"]["profiles"]["pop"]["move_window_prefix"] is Array)
AssertTrue("RepairArrayFields keeps populated hotkey array", legacyEmptyMapCfg["hotkeys"]["profiles"]["pop"]["window_pin"].Length == 1)
AssertTrue("RepairArrayFields converts empty rules lists to arrays", (legacyEmptyMapCfg["rules"]["groupedProcesses"] is Array) && (legacyEmptyMapCfg["rules"]["ignoreProcesses"] is Array) && (legacyEmptyMapCfg["rules"]["appAssignments"] is Array))
AssertTrue("RepairArrayFields restores empty maxWorkspacesPerMonitor", (legacyEmptyMapCfg["workspaces"]["maxWorkspacesPerMonitor"] is Array) && legacyEmptyMapCfg["workspaces"]["maxWorkspacesPerMonitor"].Length == 4)

; --------------------------------------------- WebView2 timeouts & re-entrancy

AssertTrue("WebViewManager envTimeoutMs is positive", WebViewManager.envTimeoutMs > 0)
AssertTrue("WebViewManager controllerTimeoutMs is positive", WebViewManager.controllerTimeoutMs > 0)

wvMgrText := FileRead(A_ScriptDir "\..\core\WebViewManager.ahk", "UTF-8")
AssertTrue("WebViewManager GetSharedEnv passes timeout to await", InStr(wvMgrText, "envPromise.await(this.envTimeoutMs)") > 0)
AssertTrue("WebViewManager Create passes timeout to await", InStr(wvMgrText, "ctrlPromise.await(this.controllerTimeoutMs)") > 0)
AssertTrue("WebViewManager Create supports silent flag", InStr(wvMgrText, "silent := false") > 0 && InStr(wvMgrText, "if (!silent)") > 0)
AssertTrue("WebViewManager GetSharedEnv deduplicates in-flight promise", InStr(wvMgrText, "sharedEnvPromise") > 0 && InStr(wvMgrText, "OnEnvLate") > 0)
AssertTrue("WebViewManager Create does not double-wait via WebView2.CreateControllerAsync", !InStr(wvMgrText, "WebView2.CreateControllerAsync"))
AssertTrue("WebViewManager Create has no unbounded .await()", !InStr(wvMgrText, ".await()"))
AssertTrue("WebViewManager Create has no unbounded WebView2.create(", !InStr(wvMgrText, "WebView2.create("))
AssertTrue("WebViewManager Create closes late controller after timeout", InStr(wvMgrText, "OnLateController") > 0 && InStr(wvMgrText, "lateWvc.Close()") > 0)
AssertTrue("WebViewManager Create resets sharedEnv on timeout", InStr(wvMgrText, "this.sharedEnv := 0") > 0)
AssertTrue("WebViewManager Create logs failure via ErrorLogger", InStr(wvMgrText, 'ErrorLogger.Record("WebViewManager.Create failed') > 0 && InStr(wvMgrText, "ErrorLogger.Write(") > 0)

ovCtrlText := FileRead(A_ScriptDir "\..\modules\Overview\OverviewController.ahk", "UTF-8")
AssertTrue("OverviewController passes silent=true to WebViewManager.Create", InStr(ovCtrlText, "false,`r`n                true") > 0 || InStr(ovCtrlText, "false,`n                true") > 0)

promiseText := FileRead(A_ScriptDir "\..\Lib\Promise.ahk", "UTF-8")
AssertTrue("Promise.await uses 64-bit GetTickCount64", InStr(promiseText, "GetTickCount64") > 0)
AssertTrue("Promise.await does not use 32-bit A_TickCount", !RegExMatch(SubStr(promiseText, InStr(promiseText, "await(timeout"), 750), "\bA_TickCount\b"))

; Scan project AHK files outside Lib/ for any unbounded .await() or WebView2.create( calls.
Loop Files, A_ScriptDir "\..\*.ahk", "R" {
    if (InStr(A_LoopFileFullPath, "\Lib\") || InStr(A_LoopFileFullPath, "\tests\"))
        continue
    src := FileRead(A_LoopFileFullPath, "UTF-8")
    AssertTrue("no unbounded .await() in " A_LoopFileName, !InStr(src, ".await()"))
    AssertTrue("no unbounded WebView2.create( in " A_LoopFileName, !InStr(src, "WebView2.create("))
}

; Promise.await must honor deadline even under continuous message traffic.
awaitSpam := (*) => DllCall("PostMessage", "ptr", A_ScriptHwnd, "uint", 0, "ptr", 0, "ptr", 0)
SetTimer(awaitSpam, 10)
pendingP := Promise((resolve, reject) => 0)
awaitStart := DllCall("kernel32\GetTickCount64", "int64")
awaitTimedOut := false
try {
    pendingP.await(150)
} catch as testAwaitErr {
    awaitTimedOut := (testAwaitErr is TimeoutError)
}
awaitElapsed := DllCall("kernel32\GetTickCount64", "int64") - awaitStart
SetTimer(awaitSpam, 0)
AssertTrue("Promise.await throws TimeoutError under traffic", awaitTimedOut)
AssertTrue("Promise.await honors deadline (>=120ms)", awaitElapsed >= 120)

; Promise.await(0) returns TimeoutError immediately when still pending.
zeroTimedOut := false
try {
    Promise((resolve, reject) => 0).await(0)
} catch as testZeroErr {
    zeroTimedOut := (testZeroErr is TimeoutError)
}
AssertTrue("Promise.await(0) throws TimeoutError immediately", zeroTimedOut)

; OverviewController re-entrancy guard, pending show/handoff, cancel/shutdown races, and cleanup.
origCreate := WebViewManager.GetOwnPropDesc("Create").Call
origPbOnOverview := PinnedBorderManager.GetOwnPropDesc("OnOverviewChanged").Call
origPocketUpdate := PocketManager.GetOwnPropDesc("UpdateBorder").Call
origPushState := OverviewController.GetOwnPropDesc("PushStateToWeb").Call
fakeCreateState := { calls: 0, lastSilent: -1, mode: "zero", resolveHook: 0 }
fakeDestroyedHwnds := []
fakePbStates := []
fakePocketUpdates := []
fakeOrigPocketWindows := PocketManager.pocketWindows
origDestroy := WebViewManager.GetOwnPropDesc("Destroy").Call

FakeCreate(self, hwnd, htmlPath, cb, isSettings := false, silent := false) {
    global fakeCreateState
    fakeCreateState.calls += 1
    fakeCreateState.lastSilent := silent ? 1 : 0
    if (fakeCreateState.mode == "throw")
        throw Error("boom")
    if (fakeCreateState.mode == "close") {
        OverviewController.Close()
        return { wvc: 0, wv: 0, hwnd: hwnd }
    }
    if (fakeCreateState.mode == "shutdown") {
        OverviewController.Shutdown()
        return { wvc: 0, wv: 0, hwnd: hwnd }
    }
    if (fakeCreateState.mode == "ok")
        return { wvc: 0, wv: 0, hwnd: hwnd }
    return 0
}
FakeDestroy(self, hwnd) {
    global fakeDestroyedHwnds
    fakeDestroyedHwnds.Push(hwnd)
}
FakePbOnOverview(self, open) {
    global fakePbStates
    fakePbStates.Push(open ? 1 : 0)
}
FakePocketUpdate(self, hwnd) {
    global fakePocketUpdates
    fakePocketUpdates.Push(hwnd)
}
FakePushState(self, monIdx := 0, force := false) {
    return
}
WebViewManager.DefineProp("Create", { Call: FakeCreate })
WebViewManager.DefineProp("Destroy", { Call: FakeDestroy })
PinnedBorderManager.DefineProp("OnOverviewChanged", { Call: FakePbOnOverview })
PocketManager.DefineProp("UpdateBorder", { Call: FakePocketUpdate })
OverviewController.DefineProp("PushStateToWeb", { Call: FakePushState })
PocketManager.pocketWindows := [55555]

OverviewController.instances := Map()
OverviewController.creatingMonitors := Map()
OverviewController.pendingShowMon := 0
OverviewController.pendingHandoffMon := 0
OverviewController._openingCount := 0
OverviewController.isOpen := false
OverviewController.overlayGui := 0
OverviewController.webInstance := 0

; 1) In-flight guard prevents duplicate creation, queues pendingShowMon, and defers _ShowForHandoff.
OverviewController.creatingMonitors[2] := true
reentRes := OverviewController._GetOrCreateInstance(2, { x: 0, y: 0, w: 300, h: 200 }, false)
AssertEq("in-flight _GetOrCreateInstance returns 0", reentRes, 0)
AssertEq("in-flight _GetOrCreateInstance does not call WebViewManager.Create", fakeCreateState.calls, 0)
AssertTrue("in-flight _GetOrCreateInstance preserves creatingMonitors flag", OverviewController.creatingMonitors.Has(2))
; Scenarios using monitor 2 via _ShowMonitor/_ShowForHandoff require a second display (CI runners have one).
if (MonitorGetCount() >= 2) {
    AssertTrue("_ShowMonitor queues pendingShowMon while creating", OverviewController._ShowMonitor(2))
    AssertEq("pendingShowMon set to 2", OverviewController.pendingShowMon, 2)
    AssertEq("_ShowMonitor queue does not call WebViewManager.Create", fakeCreateState.calls, 0)
    AssertTrue("_ShowForHandoff defers while creating", !OverviewController._ShowForHandoff(2))
    AssertEq("pendingHandoffMon set to 2", OverviewController.pendingHandoffMon, 2)
    AssertEq("_ShowForHandoff defer does not call WebViewManager.Create", fakeCreateState.calls, 0)
    OverviewController.creatingMonitors.Delete(2)

    ; 2) Completing _GetOrCreateInstance flushes pendingShowMon via timer and passes silent=true.
    fakeCreateState.mode := "ok"
    warmedInst := OverviewController._GetOrCreateInstance(2, { x: 0, y: 0, w: 300, h: 200 }, false)
    AssertTrue("warmed instance succeeds", IsObject(warmedInst))
    AssertEq("OverviewController passes silent=true to WebViewManager.Create", fakeCreateState.lastSilent, 1)
    Sleep(30)
    AssertEq("pendingShowMon flushed after warm", OverviewController.pendingShowMon, 0)
    AssertTrue("flushed pendingShowMon opens Overview on mon 2", OverviewController.isOpen && OverviewController.currentMon == 2)
    OverviewController.Shutdown()
}
if (OverviewController.creatingMonitors.Has(2))
    OverviewController.creatingMonitors.Delete(2)

; 3) Failed creation destroys ovGui, clears creatingMonitors, and does not cache instance.
fakeCreateState.calls := 0
fakeCreateState.mode := "zero"
fakeDestroyedHwnds := []
fakePbStates := []
fakePocketUpdates := []
failRes := OverviewController._GetOrCreateInstance(2, { x: 0, y: 0, w: 300, h: 200 }, false)
AssertEq("failed _GetOrCreateInstance returns 0", failRes, 0)
AssertEq("failed _GetOrCreateInstance called Create once", fakeCreateState.calls, 1)
AssertEq("failed _GetOrCreateInstance called Destroy once", fakeDestroyedHwnds.Length, 1)
AssertTrue("failed _GetOrCreateInstance leaves no destroyed hwnd alive", !DllCall("user32\IsWindow", "ptr", fakeDestroyedHwnds[1], "int"))
AssertTrue("failed _GetOrCreateInstance clears creatingMonitors", !OverviewController.creatingMonitors.Has(2))
AssertTrue("failed _GetOrCreateInstance does not cache monitor", !OverviewController.instances.Has(2))

; 4) Exception during Create cleans up ovGui, resets isOpen when no other monitor is visible, restores borders.
fakeCreateState.mode := "throw"
OverviewController.isOpen := true
showFailRes := OverviewController._ShowMonitor(2)
AssertTrue("_ShowMonitor returns false when Create throws", !showFailRes)
AssertEq("exception path destroyed ovGui", fakeDestroyedHwnds.Length, 2)
AssertTrue("exception path leaves no hwnd alive", !DllCall("user32\IsWindow", "ptr", fakeDestroyedHwnds[2], "int"))
AssertTrue("exception path resets isOpen", !OverviewController.isOpen)
AssertTrue("exception path clears creatingMonitors", !OverviewController.creatingMonitors.Has(2))
AssertTrue("exception path calls PinnedBorderManager.OnOverviewChanged(false)", fakePbStates.Length == 1 && fakePbStates[1] == 0)
AssertTrue("exception path restores PocketManager borders", fakePocketUpdates.Length == 1 && fakePocketUpdates[1] == 55555)

; 5) Failed MoveToMonitor keeps an already-visible monitor open (does not hide it or restore borders).
if (MonitorGetCount() >= 2) {
    fakeCreateState.mode := "ok"
    mon1Inst := OverviewController._GetOrCreateInstance(1, { x: 0, y: 0, w: 300, h: 200 }, true)
    mon1Inst.visible := true
    OverviewController.isOpen := true
    OverviewController.currentMon := 1
    fakePbStates := []
    fakePocketUpdates := []
    fakeCreateState.mode := "throw"
    AssertTrue("MoveToMonitor(2) failure returns false", !OverviewController._ShowMonitor(2))
    AssertTrue("MoveToMonitor(2) failure keeps mon 1 visible and isOpen true", OverviewController.isOpen && mon1Inst.visible)
    AssertEq("MoveToMonitor(2) failure does not restore borders while mon 1 open", fakePbStates.Length + fakePocketUpdates.Length, 0)
    OverviewController.Shutdown()
}

; 6) Close() during very first Open() (_openingCount > 0 while isOpen is still false) cancels showing.
fakeCreateState.mode := "close"
OverviewController.isOpen := false
cancelShowRes := OverviewController._ShowMonitor(2)
AssertTrue("Close during first Open cancels _ShowMonitor", !cancelShowRes)
AssertTrue("Overview remains closed after cancelled first Open", !OverviewController.isOpen)
AssertEq("_openingCount returns to 0 after cancel", OverviewController._openingCount, 0)
if (OverviewController.instances.Has(2))
    AssertTrue("cancelled first Open leaves instance hidden", !OverviewController.instances[2].visible)
OverviewController.Shutdown()

; 7) Shutdown() during in-flight _GetOrCreateInstance discards returned instance and does not cache it.
fakeCreateState.mode := "shutdown"
fakeDestroyedHwnds := []
staleRes := OverviewController._GetOrCreateInstance(2, { x: 0, y: 0, w: 300, h: 200 }, false)
AssertEq("Shutdown during create returns 0", staleRes, 0)
AssertEq("Shutdown during create destroys returned ovGui", fakeDestroyedHwnds.Length, 1)
AssertTrue("Shutdown during create leaves no hwnd alive", !DllCall("user32\IsWindow", "ptr", fakeDestroyedHwnds[1], "int"))
AssertTrue("Shutdown during create does not cache instance", !OverviewController.instances.Has(2))
AssertTrue("Shutdown during create clears creatingMonitors", !OverviewController.creatingMonitors.Has(2))

; 8) Defer-then-fail handoff (both via failed warm and via _ShowForHandoff failure) resets
; pendingHandoffMon, pins hoverMon, stops retry loops on subsequent _DragPollTick calls, and allows retry after leaving/returning.
origReadCursor := OverviewController.GetOwnPropDesc("_ReadCursorPos").Call
origGetMonAtPt := OverviewController.GetOwnPropDesc("_GetMonitorAtPoint").Call
origIsDragBtnDown := OverviewController.GetOwnPropDesc("_IsDragButtonDown").Call
origSendDragClear := OverviewController.GetOwnPropDesc("_SendDragClear").Call
origSendDragSync := OverviewController.GetOwnPropDesc("_SendDragSync").Call
dragTestMon := { mon: 2 }
FakeReadCursor(self, &cx, &cy) {
    global dragTestMon
    cx := dragTestMon.mon == 2 ? 3300 : 100
    cy := 100
    return true
}
FakeGetMonAtPt(self, x, y) {
    return x >= 3200 ? 2 : 1
}
FakeDragBtnDown(self) => true
FakeNoopDrag(self, monIdx, arg := 0, arg2 := 0) {
    return
}
OverviewController.DefineProp("_ReadCursorPos", { Call: FakeReadCursor })
OverviewController.DefineProp("_GetMonitorAtPoint", { Call: FakeGetMonAtPt })
OverviewController.DefineProp("_IsDragButtonDown", { Call: FakeDragBtnDown })
OverviewController.DefineProp("_SendDragClear", { Call: FakeNoopDrag })
OverviewController.DefineProp("_SendDragSync", { Call: FakeNoopDrag })

; Sub-case A: handoff deferred during warming, then warming fails -> no retry on next _DragPollTick calls.
fakeCreateState.calls := 0
fakeCreateState.mode := "zero"
OverviewController.instances := Map()
OverviewController.creatingMonitors := Map()
OverviewController.pendingHandoffMon := 0
OverviewController.isOpen := true
OverviewController.dragSession := { active: true, dragId: 1, sourceMon: 1, hoverMon: 1, hwnds: [], sourceZone: "workspace", title: "", icon: "", count: 0, lastCx: 100, lastCy: 100, waitingDrop: false, dropTick: 0 }

if (MonitorGetCount() >= 2) {
    dragTestMon.mon := 2
    OverviewController.creatingMonitors[2] := true
    OverviewController._DragPollTick()
    AssertEq("warm defer sets pendingHandoffMon to 2", OverviewController.pendingHandoffMon, 2)
    AssertEq("warm defer keeps hoverMon on 1", OverviewController.dragSession.hoverMon, 1)
    OverviewController.creatingMonitors.Delete(2)
    warmFailRes := OverviewController._GetOrCreateInstance(2, { x: 3200, y: 0, w: 300, h: 200 }, false)
    AssertEq("warming failure returns 0", warmFailRes, 0)
    AssertEq("warming failure clears pendingHandoffMon", OverviewController.pendingHandoffMon, 0)
    AssertEq("warming failure pins hoverMon to failed monitor", OverviewController.dragSession.hoverMon, 2)
    callsAfterWarmFail := fakeCreateState.calls
    OverviewController._DragPollTick()
    OverviewController._DragPollTick()
    OverviewController._DragPollTick()
    AssertEq("subsequent _DragPollTick calls after warm fail do not retry Create", fakeCreateState.calls, callsAfterWarmFail)

    ; Sub-case B: real _DragPollTick defer-then-fail via _ShowForHandoff clears pendingHandoffMon, pins hoverMon, stops retries.
    fakeCreateState.calls := 0
    OverviewController.pendingHandoffMon := 2
    OverviewController.dragSession.hoverMon := 1
    OverviewController._DragPollTick()
    AssertEq("defer-then-fail tick called Create once", fakeCreateState.calls, 1)
    AssertEq("defer-then-fail tick clears pendingHandoffMon", OverviewController.pendingHandoffMon, 0)
    AssertEq("defer-then-fail tick pins hoverMon to 2", OverviewController.dragSession.hoverMon, 2)
    OverviewController._DragPollTick()
    OverviewController._DragPollTick()
    OverviewController._DragPollTick()
    AssertEq("subsequent _DragPollTick calls on failed mon 2 do not retry Create", fakeCreateState.calls, 1)

    ; Leaving mon 2 to mon 1 and returning to mon 2 allows a fresh handoff attempt.
    dragTestMon.mon := 1
    OverviewController._DragPollTick()
    AssertEq("leaving mon 2 resets hoverMon to 1", OverviewController.dragSession.hoverMon, 1)
    dragTestMon.mon := 2
    fakeCreateState.mode := "ok"
    OverviewController._DragPollTick()
    AssertEq("returning to mon 2 retries Create once", fakeCreateState.calls, 2)
    AssertEq("returning to mon 2 succeeds and sets hoverMon to 2", OverviewController.dragSession.hoverMon, 2)
    AssertEq("returning to mon 2 leaves pendingHandoffMon cleared", OverviewController.pendingHandoffMon, 0)
}

OverviewController.dragSession.active := false
OverviewController.Shutdown()
OverviewController.DefineProp("_ReadCursorPos", { Call: origReadCursor })
OverviewController.DefineProp("_GetMonitorAtPoint", { Call: origGetMonAtPt })
OverviewController.DefineProp("_IsDragButtonDown", { Call: origIsDragBtnDown })
OverviewController.DefineProp("_SendDragClear", { Call: origSendDragClear })
OverviewController.DefineProp("_SendDragSync", { Call: origSendDragSync })

; 9) _HideInstance resets HotIfWinActive criterion even when Escape hotkey is not registered for that HWND.
unregGui := Gui("-Caption +ToolWindow")
unregGui.Show("NoActivate Hide w100 h100")
OverviewController._HideInstance({ hwnd: unregGui.Hwnd, gui: unregGui, visible: true })
probeFn := (*) => 0
Hotkey("F24", probeFn, "On")
HotIfWinActive()
hotIfResetOk := true
try {
    Hotkey("F24", "Off")
} catch {
    hotIfResetOk := false
}
unregGui.Destroy()
AssertTrue("_HideInstance resets HotIfWinActive when Escape hotkey is missing", hotIfResetOk)

; Check all HotIfWinActive blocks in OverviewController use finally to reset HotIf.
ovHotIfCheck := FileRead(A_ScriptDir "\..\modules\Overview\OverviewController.ahk", "UTF-8")
AssertEq("OverviewController HotIfWinActive reset count matches finally blocks", CountText(ovHotIfCheck, "HotIfWinActive()"), 3)
AssertTrue("OverviewController wraps _HideInstance Escape Off in inner try/finally", InStr(ovHotIfCheck, 'try Hotkey("Escape", "Off")') > 0)

; 10) Subsequent creation succeeds cleanly after failures/cancel/shutdown.
fakeCreateState.mode := "ok"
retryInst := OverviewController._GetOrCreateInstance(2, { x: 0, y: 0, w: 300, h: 200 }, false)
AssertTrue("retry after failure succeeds", IsObject(retryInst))
AssertTrue("retry caches instance", OverviewController.instances.Has(2))
AssertTrue("retry clears creatingMonitors", !OverviewController.creatingMonitors.Has(2))
retryHwnd := retryInst.hwnd
OverviewController.Shutdown()
AssertTrue("Shutdown destroys cached overview hwnd", !DllCall("user32\IsWindow", "ptr", retryHwnd, "int"))
AssertEq("Shutdown clears instances", OverviewController.instances.Count, 0)
AssertEq("Shutdown clears creatingMonitors", OverviewController.creatingMonitors.Count, 0)
AssertEq("Shutdown clears pendingShowMon", OverviewController.pendingShowMon, 0)
AssertEq("Shutdown clears pendingHandoffMon", OverviewController.pendingHandoffMon, 0)

; Restore original methods and state.
PocketManager.pocketWindows := fakeOrigPocketWindows
WebViewManager.DefineProp("Create", { Call: origCreate })
WebViewManager.DefineProp("Destroy", { Call: origDestroy })
PinnedBorderManager.DefineProp("OnOverviewChanged", { Call: origPbOnOverview })
PocketManager.DefineProp("UpdateBorder", { Call: origPocketUpdate })
OverviewController.DefineProp("PushStateToWeb", { Call: origPushState })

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
