// Theme follows the Windows app theme and accent color, sent by AHK.
function hexToRgb(hex) {
  return {
    r: parseInt(hex.slice(1, 3), 16),
    g: parseInt(hex.slice(3, 5), 16),
    b: parseInt(hex.slice(5, 7), 16)
  };
}

function mixColor(hex, target, amount) {
  const a = hexToRgb(hex);
  const b = hexToRgb(target);
  const mix = (x, y) => Math.round(x + (y - x) * amount);
  return "#" + [mix(a.r, b.r), mix(a.g, b.g), mix(a.b, b.b)]
    .map(v => v.toString(16).padStart(2, "0"))
    .join("");
}

let lastSystemTheme = { dark: false, accent: "#0078D7", os: "win11" };

function applyTheme(info) {
  if (info && typeof info === "object") {
    lastSystemTheme = Object.assign({}, lastSystemTheme, info);
  }
  const src = lastSystemTheme;
  const root = document.documentElement;
  const themePref = (typeof currentConfig === "object" && currentConfig)
    ? (getPropertyByPath(currentConfig, "appearance.settingsTheme") || "auto")
    : "auto";
  const dark = themePref === "dark" ? true : (themePref === "light" ? false : !!src.dark);
  const accent = /^#[0-9a-fA-F]{6}$/.test(src.accent || "") ? src.accent : "#0078D7";
  const rgb = hexToRgb(accent);

  root.setAttribute("data-theme", dark ? "dark" : "light");
  root.setAttribute("data-os", src.os === "win11" ? "win11" : "win10");
  root.style.colorScheme = dark ? "dark" : "light";
  root.style.setProperty("--accent", accent);
  root.style.setProperty("--accent-hover", mixColor(accent, dark ? "#ffffff" : "#000000", dark ? 0.12 : 0.08));
  root.style.setProperty("--accent-pressed", mixColor(accent, dark ? "#ffffff" : "#000000", dark ? 0.22 : 0.18));
  root.style.setProperty("--accent-subtle", `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${dark ? 0.2 : 0.12})`);
  root.style.setProperty("--accent-faint", `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${dark ? 0.3 : 0.2})`);
}

function onSettingsThemeChange(val) {
  updateSetting("appearance.settingsTheme", val);
  applyTheme(lastSystemTheme);
}

// State Management
// Nested objects from the cache must not hide new default keys (a shallow
// assign dropped fields added in later versions).
function deepMerge(base, override) {
  if (!override || typeof override !== "object" || Array.isArray(override)) return base;
  const result = Object.assign({}, base);
  for (const key in override) {
    const baseValue = result[key];
    const overrideValue = override[key];
    if (baseValue && overrideValue
        && typeof baseValue === "object" && typeof overrideValue === "object"
        && !Array.isArray(baseValue) && !Array.isArray(overrideValue)) {
      result[key] = deepMerge(baseValue, overrideValue);
    } else {
      result[key] = overrideValue;
    }
  }
  return result;
}

function loadCachedConfig() {
  try {
    const cached = localStorage.getItem("windowassist_config");
    if (cached) {
      const parsed = JSON.parse(cached);
      // Drop the cache when the config schema changed, migrations run in AHK.
      if (parsed && typeof parsed === "object"
          && parsed.configVersion === window.DEFAULT_CONFIG.configVersion) {
        return deepMerge(window.DEFAULT_CONFIG, parsed);
      }
    }
  } catch (e) {}
  return JSON.parse(JSON.stringify(window.DEFAULT_CONFIG));
}

function saveConfigToStorage() {
  try {
    localStorage.setItem("windowassist_config", JSON.stringify(currentConfig));
  } catch (e) {}
}

function normalizeConfigState(cfg) {
  const next = (cfg && typeof cfg === "object" && !Array.isArray(cfg)) ? cfg : {};
  if (!next.hotkeys || typeof next.hotkeys !== "object" || Array.isArray(next.hotkeys)) {
    next.hotkeys = {};
  }
  if (!next.hotkeys.profiles || typeof next.hotkeys.profiles !== "object" || Array.isArray(next.hotkeys.profiles)) {
    next.hotkeys.profiles = {};
  }
  const rawProfile = next.hotkeys.activeProfile;
  const profileName = (rawProfile === undefined || rawProfile === null || String(rawProfile) === "")
    ? "default"
    : String(rawProfile);
  next.hotkeys.activeProfile = profileName;
  if (!next.hotkeys.profiles[profileName] || typeof next.hotkeys.profiles[profileName] !== "object" || Array.isArray(next.hotkeys.profiles[profileName])) {
    next.hotkeys.profiles[profileName] = {};
  }
  // Older AHK JSON.Load builds could persist empty arrays as {}. Normalize every
  // profile bind list and known array field so UI rendering cannot throw.
  for (const pName of Object.keys(next.hotkeys.profiles)) {
    const pMap = next.hotkeys.profiles[pName];
    if (!pMap || typeof pMap !== "object" || Array.isArray(pMap)) {
      next.hotkeys.profiles[pName] = {};
      continue;
    }
    for (const actKey of Object.keys(pMap)) {
      const val = pMap[actKey];
      if (!Array.isArray(val)) {
        pMap[actKey] = (typeof val === "string" && val.trim()) ? [val] : [];
      } else {
        pMap[actKey] = val.filter(item => typeof item === "string");
      }
    }
  }
  if (!next.rules || typeof next.rules !== "object" || Array.isArray(next.rules)) {
    next.rules = {};
  }
  for (const rk of ["groupedProcesses", "ignoreProcesses", "appAssignments"]) {
    if (!Array.isArray(next.rules[rk])) {
      next.rules[rk] = [];
    }
  }
  return next;
}

let currentConfig = normalizeConfigState(loadCachedConfig());
let currentLang = currentConfig.language || "en";
let activeTabId = "tab-hotkeys";
let currentSearchQuery = "";
let recordingTarget = null; // { actionKey: string }
let heldCustomModifier = ""; // Legacy tracker kept in sync for compatibility
let recorderHeldTokens = []; // Physical modifier/special tokens currently held while recording
let hostPressedTokens = new Set(); // Modifiers currently held according to HOST_KEY_EVENT
let altGraphKeys = new Set(); // Active AltGraph sources during recording
let hostAltGraphActive = false;
let recorderDedup = new Map(); // event:canonicalKey -> { time, source }
const RECORDER_DEDUP_MS = 50;
let pendingPrimaryCtrl = "";
let pendingPrimaryCtrlTimer = null;
let mouseModRecorderTokens = [];
let mouseModAltGrSeen = false;

const HOTKEY_ACTIONS = [
  { key: "move_window_prefix", group: "sys", i18nTitle: "act_move_window_prefix", i18nDesc: "act_move_window_prefix_desc" },
  { key: "overview_toggle", group: "overview", i18nTitle: "act_overview_toggle", i18nDesc: "act_overview_toggle_desc" },
  { key: "radial_menu", group: "overview", i18nTitle: "act_radial_menu", i18nDesc: "act_radial_menu_desc" },
  { key: "pocket_toggle_window", group: "pocket", i18nTitle: "act_pocket_toggle_window", i18nDesc: "act_pocket_toggle_window_desc" },
  { key: "pocket_cycle", group: "pocket", i18nTitle: "act_pocket_cycle", i18nDesc: "act_pocket_cycle_desc" },
  { key: "pocket_summon", group: "pocket", i18nTitle: "act_pocket_summon", i18nDesc: "act_pocket_summon_desc" },
  
  // Workspaces 1..9
  { key: "workspace_switch_1", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 1 },
  { key: "workspace_switch_2", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 2 },
  { key: "workspace_switch_3", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 3 },
  { key: "workspace_switch_4", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 4 },
  { key: "workspace_switch_5", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 5 },
  { key: "workspace_switch_6", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 6 },
  { key: "workspace_switch_7", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 7 },
  { key: "workspace_switch_8", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 8 },
  { key: "workspace_switch_9", group: "workspaces", i18nTitle: "act_workspace_switch", i18nDesc: "act_workspace_switch_desc", param: 9 },

  // Move window 1..9
  { key: "workspace_move_1", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 1 },
  { key: "workspace_move_2", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 2 },
  { key: "workspace_move_3", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 3 },
  { key: "workspace_move_4", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 4 },
  { key: "workspace_move_5", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 5 },
  { key: "workspace_move_6", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 6 },
  { key: "workspace_move_7", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 7 },
  { key: "workspace_move_8", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 8 },
  { key: "workspace_move_9", group: "workspaces", i18nTitle: "act_workspace_move", i18nDesc: "act_workspace_move_desc", param: 9 },

  // Workspaces relative
  { key: "workspace_prev", group: "workspaces", i18nTitle: "act_workspace_prev", i18nDesc: "act_workspace_prev_desc" },
  { key: "workspace_next", group: "workspaces", i18nTitle: "act_workspace_next", i18nDesc: "act_workspace_next_desc" },

  // Window operations
  { key: "window_close", group: "window", i18nTitle: "act_window_close", i18nDesc: "act_window_close_desc" },
  { key: "window_minimize", group: "window", i18nTitle: "act_window_minimize", i18nDesc: "act_window_minimize_desc" },
  { key: "window_pin", group: "window", i18nTitle: "act_window_pin", i18nDesc: "act_window_pin_desc" },
  { key: "window_move_left", group: "window", i18nTitle: "act_window_move_left", i18nDesc: "act_window_move_left_desc" },
  { key: "window_move_right", group: "window", i18nTitle: "act_window_move_right", i18nDesc: "act_window_move_right_desc" },
  { key: "window_move_up", group: "window", i18nTitle: "act_window_move_up", i18nDesc: "act_window_move_up_desc" },
  { key: "window_move_down", group: "window", i18nTitle: "act_window_move_down", i18nDesc: "act_window_move_down_desc" },
  { key: "window_resize_wider", group: "window", i18nTitle: "act_window_resize_wider", i18nDesc: "act_window_resize_wider_desc" },
  { key: "window_resize_narrower", group: "window", i18nTitle: "act_window_resize_narrower", i18nDesc: "act_window_resize_narrower_desc" },
  { key: "window_resize_taller", group: "window", i18nTitle: "act_window_resize_taller", i18nDesc: "act_window_resize_taller_desc" },
  { key: "window_resize_shorter", group: "window", i18nTitle: "act_window_resize_shorter", i18nDesc: "act_window_resize_shorter_desc" },
  { key: "layer_peeker", group: "window", i18nTitle: "act_layer_peeker", i18nDesc: "act_layer_peeker_desc" },
  { key: "legacy_peeker", group: "window", i18nTitle: "act_legacy_peeker", i18nDesc: "act_legacy_peeker_desc" },
  { key: "fullscreen_next", group: "window", i18nTitle: "act_fullscreen_next", i18nDesc: "act_fullscreen_next_desc" },
  { key: "fullscreen_prev", group: "window", i18nTitle: "act_fullscreen_prev", i18nDesc: "act_fullscreen_prev_desc" },
  { key: "window_mouse_modifier", group: "window", i18nTitle: "act_window_mouse_modifier", i18nDesc: "act_window_mouse_modifier_desc" },

  // System
  { key: "open_settings", group: "sys", i18nTitle: "act_open_settings", i18nDesc: "act_open_settings_desc" },
  { key: "reload_script", group: "sys", i18nTitle: "act_reload_script", i18nDesc: "act_reload_script_desc" },
  { key: "panic_key", group: "sys", i18nTitle: "act_panic_key", i18nDesc: "act_panic_key_desc" },
  { key: "alt_tab", group: "sys", i18nTitle: "act_alt_tab", i18nDesc: "act_alt_tab_desc" }
];

function getPropertyByPath(obj, path) {
  const parts = path.split('.');
  let current = obj;
  for (const part of parts) {
    if (current == null) return undefined;
    current = current[part];
  }
  return current;
}

function setPropertyByPath(obj, path, value) {
  const parts = path.split('.');
  let current = obj;
  for (let i = 0; i < parts.length - 1; i++) {
    const part = parts[i];
    if (!current[part] || typeof current[part] !== 'object') {
      current[part] = {};
    }
    current = current[part];
  }
  current[parts[parts.length - 1]] = value;
}

function sendToAhk(action, payload) {
  if (action !== "SETTINGS_READY" && action !== "START_KEY_RECORDING" && action !== "STOP_KEY_RECORDING" && action !== "PREVIEW_OSD" && action !== "PREVIEW_PINNED_BORDER" && action !== "CLEAR_PINNED_BORDER_PREVIEW" && action !== "OPEN_OVERVIEW_LAYOUT_EDITOR") {
    setSavingStatus(true);
    setTimeout(() => setSavingStatus(false), 250);
  }
  if (window.ahk && window.ahk.send) {
    window.ahk.send(Object.assign({ action: action }, payload));
  }
}

let monitorsInfo = [];
let selectedOverviewMonitor = 1;

function getOverviewLayoutForMonitor(monIdx) {
  const ov = getPropertyByPath(currentConfig, "appearance.overview") || {};
  const base = {
    containerWidthPercent: clampOverviewLayoutVal(ov.containerWidthPercent, 35, 96, 70),
    workspaceCardMinWidth: clampOverviewLayoutVal(ov.workspaceCardMinWidth, 120, 480, 240),
    appCardSize: clampOverviewLayoutVal(ov.appCardSize, 44, 160, 76),
    verticalPosition: clampOverviewLayoutVal(ov.verticalPosition, 0, 100, 50)
  };
  const byMon = (ov.layoutByMonitor && typeof ov.layoutByMonitor === "object" && !Array.isArray(ov.layoutByMonitor))
    ? ov.layoutByMonitor
    : null;
  const monKey = String(Math.max(1, parseInt(monIdx, 10) || 1));
  const entry = byMon ? byMon[monKey] : null;
  if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
    return base;
  }
  return {
    containerWidthPercent: clampOverviewLayoutVal(entry.containerWidthPercent, 35, 96, base.containerWidthPercent),
    workspaceCardMinWidth: clampOverviewLayoutVal(entry.workspaceCardMinWidth, 120, 480, base.workspaceCardMinWidth),
    appCardSize: clampOverviewLayoutVal(entry.appCardSize, 44, 160, base.appCardSize),
    verticalPosition: clampOverviewLayoutVal(entry.verticalPosition, 0, 100, base.verticalPosition)
  };
}

function renderOverviewMonitorSelect() {
  const sel = document.getElementById("overview_layout_monitor");
  if (!sel) return;
  if (!Array.isArray(monitorsInfo) || monitorsInfo.length <= 1) {
    sel.style.display = "none";
    sel.innerHTML = "";
    if (Array.isArray(monitorsInfo) && monitorsInfo.length === 1) {
      selectedOverviewMonitor = Number(monitorsInfo[0].index) || 1;
    }
    return;
  }
  const hasSelected = monitorsInfo.some(m => Number(m.index) === Number(selectedOverviewMonitor));
  if (!hasSelected) {
    const primary = monitorsInfo.find(m => m.isPrimary) || monitorsInfo[0];
    selectedOverviewMonitor = Number(primary.index) || 1;
  }
  sel.innerHTML = "";
  monitorsInfo.forEach(m => {
    const idx = Number(m.index) || 1;
    const opt = document.createElement("option");
    opt.value = String(idx);
    opt.textContent = `${t("overviewLayoutMonitor")} ${idx} · ${m.width}×${m.height}`;
    if (idx === Number(selectedOverviewMonitor)) opt.selected = true;
    sel.appendChild(opt);
  });
  sel.style.display = "";
}

function onOverviewLayoutMonitorChange(val) {
  const idx = parseInt(val, 10);
  if (!Number.isFinite(idx) || idx < 1) return;
  selectedOverviewMonitor = idx;
  updateOverviewLayoutSummary();
}

function openOverviewLayoutEditor() {
  sendToAhk("OPEN_OVERVIEW_LAYOUT_EDITOR", { monitor: selectedOverviewMonitor });
}

function clampOverviewLayoutVal(val, min, max, fallback) {
  if (val === null || val === undefined || typeof val === "object" || typeof val === "boolean") return fallback;
  if (typeof val === "string" && val.trim() === "") return fallback;
  const n = Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, Math.round(n)));
}

function updateOverviewLayoutSummary() {
  const el = document.getElementById("overview_layout_summary");
  if (!el) return;
  const layout = getOverviewLayoutForMonitor(selectedOverviewMonitor);
  el.textContent = `${layout.containerWidthPercent}% · ${layout.workspaceCardMinWidth}px · ${layout.appCardSize}px · ${layout.verticalPosition}%`;
}

function setSavingStatus(isSaving) {
  const statusEl = document.getElementById("save-status");
  const textEl = document.getElementById("save-text");
  if (!statusEl || !textEl) return;
  if (isSaving) {
    statusEl.classList.add("saving");
    textEl.textContent = t("savingStatus");
  } else {
    statusEl.classList.remove("saving");
    textEl.textContent = t("savedStatus");
  }
}

function t(key, params) {
  if (!key) return "";
  const dict = (window.I18N && window.I18N[currentLang]) || (window.I18N && window.I18N["en"]) || {};
  let text = (key in dict) ? dict[key] : key;
  if (params && typeof text === 'string') {
    for (const p in params) {
      text = text.replace(new RegExp(`\\{${p}\\}`, 'g'), params[p]);
    }
  }
  return text;
}

function toggleLangDropdown(e) {
  if (e) e.stopPropagation();
  const popup = document.getElementById("lang-popup");
  const btn = document.getElementById("lang-globe-btn");
  if (!popup) return;
  const isShown = popup.classList.toggle("show");
  if (btn) btn.classList.toggle("active", isShown);
}

function closeLangDropdown() {
  const popup = document.getElementById("lang-popup");
  const btn = document.getElementById("lang-globe-btn");
  if (popup) popup.classList.remove("show");
  if (btn) btn.classList.remove("active");
}

function selectLanguage(lang, e) {
  if (e) e.stopPropagation();
  closeLangDropdown();
  setLanguage(lang);
}

document.addEventListener("click", (e) => {
  const wrapper = document.getElementById("lang-dropdown-wrapper");
  if (wrapper && !wrapper.contains(e.target)) {
    closeLangDropdown();
  }
});

function renderLanguageOptions() {
  const popup = document.getElementById("lang-popup");
  if (!popup) return;

  const languages = window.LANGUAGES || [];
  const dictionaries = window.I18N || {};
  popup.innerHTML = "";

  languages.forEach(language => {
    if (!dictionaries[language.code]) return;

    const option = document.createElement("div");
    option.className = "lang-option";
    option.setAttribute("data-lang", language.code);

    const name = document.createElement("span");
    name.className = "lang-name";
    name.textContent = language.name;

    const tag = document.createElement("span");
    tag.className = "lang-code-tag";
    tag.textContent = language.tag;

    option.appendChild(name);
    option.appendChild(tag);
    option.addEventListener("click", (event) => selectLanguage(language.code, event));
    popup.appendChild(option);
  });

  setLanguage(currentLang, false);
}

function setLanguage(lang, persist = true) {
  const dictionaries = window.I18N || {};
  if (!dictionaries[lang]) lang = "en";

  currentLang = lang;
  currentConfig.language = lang;
  if (persist) saveConfigToStorage();

  const meta = (window.LANGUAGES || []).find(language => language.code === lang);
  const currentLabel = document.getElementById("lang-current-label");
  if (currentLabel) currentLabel.textContent = meta ? meta.tag : lang.toUpperCase();

  document.documentElement.lang = lang;
  document.querySelectorAll(".lang-option").forEach(option => {
    option.classList.toggle("active", option.getAttribute("data-lang") === lang);
  });

  document.querySelectorAll("[data-i18n]").forEach(el => {
    const key = el.getAttribute("data-i18n");
    el.textContent = t(key);
  });

  document.querySelectorAll("[data-i18n-ph]").forEach(el => {
    const key = el.getAttribute("data-i18n-ph");
    el.placeholder = t(key);
  });

  document.querySelectorAll("[data-i18n-title]").forEach(el => {
    const key = el.getAttribute("data-i18n-title");
    el.title = t(key);
  });

  updatePageTitle();
  renderOverviewMonitorSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  if (persist) sendToAhk("SET_SETTING", { key: "language", value: lang });
}

function switchTab(tabId) {
  activeTabId = tabId;
  document.querySelectorAll(".nav-item").forEach(item => {
    item.classList.toggle("active", item.getAttribute("data-tab") === tabId);
  });
  document.querySelectorAll(".tab-panel").forEach(panel => {
    panel.classList.toggle("active", panel.id === tabId);
  });
  updatePageTitle();
}

function updatePageTitle() {
  const titleEl = document.getElementById("page-title");
  if (!titleEl) return;
  if (activeTabId === "tab-hotkeys") titleEl.textContent = t("tabHotkeysTitle");
  else if (activeTabId === "tab-general") titleEl.textContent = t("tabGeneralTitle");
  else if (activeTabId === "tab-appearance") titleEl.textContent = t("tabAppearanceTitle");
}

function syncFormValues() {
  const elFontSize = document.getElementById("gen_osd_fontSize");
  if (elFontSize) elFontSize.value = currentConfig.general.osd.fontSize;
  const elPos = document.getElementById("gen_osd_position");
  if (elPos) elPos.value = currentConfig.general.osd.position;
  const elPosY = document.getElementById("gen_osd_posYPercent");
  if (elPosY) elPosY.value = currentConfig.general.osd.posYPercent;
  const elDelay = document.getElementById("gen_osd_hideDelayMs");
  if (elDelay) elDelay.value = currentConfig.general.osd.hideDelayMs;
  onOsdPositionChange(currentConfig.general.osd.position, false);

  const elWsDefer = document.getElementById("gen_ws_deferUntilRelease");
  if (elWsDefer) {
    const v = getPropertyByPath(currentConfig, "general.wheelSwitch.deferUntilRelease");
    elWsDefer.checked = (v === undefined) ? true : !!v;
  }
  const elWsStrip = document.getElementById("gen_ws_showStripHud");
  if (elWsStrip) {
    const v = getPropertyByPath(currentConfig, "general.wheelSwitch.showStripHud");
    elWsStrip.checked = (v === undefined) ? true : !!v;
  }
  const elWsSkip = document.getElementById("gen_ws_skipEmpty");
  if (elWsSkip) {
    elWsSkip.checked = !!getPropertyByPath(currentConfig, "general.wheelSwitch.skipEmpty");
  }

  const elRadDeadzone = document.getElementById("gen_radial_deadzonePx");
  if (elRadDeadzone) {
    const v = getPropertyByPath(currentConfig, "general.radialMenu.deadzonePx");
    elRadDeadzone.value = (v !== undefined) ? v : 28;
  }
  const elRadRadius = document.getElementById("gen_radial_radiusPx");
  if (elRadRadius) {
    const v = getPropertyByPath(currentConfig, "general.radialMenu.radiusPx");
    elRadRadius.value = (v !== undefined) ? v : 132;
  }
  const elRadMaxWorkspaces = document.getElementById("gen_radial_maxWorkspaces");
  if (elRadMaxWorkspaces) {
    const v = getPropertyByPath(currentConfig, "general.radialMenu.maxWorkspaces");
    elRadMaxWorkspaces.value = (v !== undefined) ? v : 8;
  }

  const elSafeZone = document.getElementById("gen_wm_safeZone");
  if (elSafeZone) {
    const safeZone = getPropertyByPath(currentConfig, "general.windowMover.safeZone");
    const defaultSafeZone = getPropertyByPath(window.DEFAULT_CONFIG, "general.windowMover.safeZone");
    elSafeZone.value = (safeZone !== undefined) ? safeZone : (defaultSafeZone !== undefined ? defaultSafeZone : 8);
  }

  const elKeyboardStep = document.getElementById("gen_wm_keyboardStep");
  if (elKeyboardStep) {
    const step = getPropertyByPath(currentConfig, "general.windowMover.keyboardStep");
    const defaultStep = getPropertyByPath(window.DEFAULT_CONFIG, "general.windowMover.keyboardStep");
    elKeyboardStep.value = (step !== undefined) ? step : (defaultStep !== undefined ? defaultStep : 20);
  }

  const elSnapEnabled = document.getElementById("gen_wm_snapEnabled");
  if (elSnapEnabled) {
    const snapVal = getPropertyByPath(currentConfig, "general.windowMover.snapEnabled");
    elSnapEnabled.checked = (snapVal === undefined) ? true : !!snapVal;
  }

  const elAutostart = document.getElementById("gen_autostart");
  if (elAutostart) elAutostart.checked = !!getPropertyByPath(currentConfig, "general.autostart.enabled");

  const elTbAuto = document.getElementById("gen_tb_autoHide");
  if (elTbAuto) elTbAuto.checked = !!currentConfig.general.titleBar.autoHide;
  const elTbDark = document.getElementById("gen_tb_darkTheme");
  if (elTbDark) elTbDark.checked = !!currentConfig.general.titleBar.darkTheme;

  document.getElementById("gen_tb_hideTaskList").checked = !!currentConfig.general.taskbar.hideTaskList;

  const elPocketEnabled = document.getElementById("gen_pocket_enabled");
  if (elPocketEnabled) {
    elPocketEnabled.checked = isPocketEnabled();
  }
  updatePocketControlsState();
  renderAppRulesList();

  const elPeekerMode = document.getElementById("gen_peeker_mode");
  if (elPeekerMode) elPeekerMode.value = getPeekerMode();
  const elPeekerClick = document.getElementById("gen_peeker_activateByModifierClick");
  if (elPeekerClick) {
    elPeekerClick.checked = !!getPropertyByPath(currentConfig, "general.peeker.activateByModifierClick");
  }
  const elPeekerHover = document.getElementById("gen_peeker_hoverAutoSelect");
  if (elPeekerHover) {
    elPeekerHover.checked = !!getPropertyByPath(currentConfig, "general.peeker.hoverAutoSelect");
  }
  updatePeekerControlsState();

  const elFsEnabled = document.getElementById("gen_fs_enabled");
  if (elFsEnabled) {
    elFsEnabled.checked = isFullscreenSwitchEnabled();
  }
  const elFsIncludeMaximized = document.getElementById("gen_fs_includeMaximized");
  if (elFsIncludeMaximized) {
    elFsIncludeMaximized.checked = !!getPropertyByPath(currentConfig, "general.fullscreenSwitch.includeMaximized");
  }
  updateFullscreenSwitchControlsState();

  const elSettingsTheme = document.getElementById("app_settingsTheme");
  if (elSettingsTheme) {
    const themeVal = getPropertyByPath(currentConfig, "appearance.settingsTheme");
    elSettingsTheme.value = (themeVal === "light" || themeVal === "dark" || themeVal === "auto") ? themeVal : "auto";
  }

  const elOvDesign = document.getElementById("app_overview_design");
  if (elOvDesign) {
    const ovDesign = getPropertyByPath(currentConfig, "appearance.overview.design") || "default";
    elOvDesign.value = ovDesign;
  }
  const elOvRadius = document.getElementById("app_overview_cornerRadius");
  if (elOvRadius) {
    const ovRad = getPropertyByPath(currentConfig, "appearance.overview.cornerRadius");
    elOvRadius.value = (ovRad !== undefined) ? ovRad : 12;
  }
  syncColorControl("appearance.overview.backgroundColor", "col_overview_bgColor", "text_overview_bgColor", "box_overview_bgColor");
  const elOvBgOpacity = document.getElementById("app_overview_bgOpacity");
  if (elOvBgOpacity) {
    const ovOp = getPropertyByPath(currentConfig, "appearance.overview.backgroundOpacity");
    elOvBgOpacity.value = (ovOp !== undefined) ? ovOp : 50;
  }
  updateOverviewLayoutSummary();

  syncColorControl("appearance.radialMenu.backgroundColor", "col_radial_bgColor", "text_radial_bgColor", "box_radial_bgColor", "#1A1A1A");
  syncColorControl("appearance.radialMenu.textColor", "col_radial_textColor", "text_radial_textColor", "box_radial_textColor", "#FFFFFF");
  syncColorControl("appearance.radialMenu.borderColor", "col_radial_borderColor", "text_radial_borderColor", "box_radial_borderColor", "#3D3D3D");
  syncColorControl("appearance.radialMenu.accentColor", "col_radial_accentColor", "text_radial_accentColor", "box_radial_accentColor", "#0078D7");
  const elRadialBgOpacity = document.getElementById("app_radial_bgOpacity");
  if (elRadialBgOpacity) {
    const radialOp = getPropertyByPath(currentConfig, "appearance.radialMenu.backgroundOpacity");
    elRadialBgOpacity.value = (radialOp !== undefined) ? radialOp : 94;
  }
  const elRadialFillOpacity = document.getElementById("app_radial_fillOpacity");
  if (elRadialFillOpacity) {
    const radialFillOp = getPropertyByPath(currentConfig, "appearance.radialMenu.fillOpacity");
    elRadialFillOpacity.value = (radialFillOp !== undefined) ? radialFillOp : 100;
  }

  const elAnimEnabled = document.getElementById("app_animationsEnabled");
  if (elAnimEnabled) {
    const enabled = getPropertyByPath(currentConfig, "appearance.animationsEnabled");
    elAnimEnabled.checked = (enabled === undefined) ? true : !!enabled;
  }
  updateAnimationDurationControlState();

  document.getElementById("app_animationDurationMs").value = currentConfig.appearance.animationDurationMs;

  syncColorControl("appearance.colors.workspaceBorderHover", "col_workspaceBorderHover", "text_col_wsBorder", "box_col_wsBorder");
  syncColorControl("appearance.colors.pocketTheme", "col_pocketTheme", "text_col_pocket", "box_col_pocket");
  syncColorControl("appearance.colors.windowDragPulse", "col_windowDragPulse", "text_col_dragPulse", "box_col_dragPulse");
  const elDragPulseWidth = document.getElementById("app_windowDragPulseWidth");
  if (elDragPulseWidth) elDragPulseWidth.value = currentConfig.appearance.colors.windowDragPulseWidth || 3;
  syncColorControl("appearance.colors.pocketWindowBorder", "col_pocketWindowBorder", "text_col_pocketBorder", "box_col_pocketBorder");
  document.getElementById("app_pocketBorderWidth").value = currentConfig.appearance.colors.pocketBorderWidth;
  syncColorControl("appearance.colors.snapPreview", "col_snapPreview", "text_col_snapPreview", "box_col_snapPreview");

  const elPinnedEnabled = document.getElementById("app_pinnedBorder_enabled");
  if (elPinnedEnabled) {
    elPinnedEnabled.checked = isPinnedBorderEnabled();
  }
  syncColorControl("appearance.pinnedBorder.color", "col_pinnedBorder_color", "text_pinnedBorder_color", "box_pinnedBorder_color", "#0078D7");
  const elPinnedWidth = document.getElementById("app_pinnedBorder_width");
  if (elPinnedWidth) {
    const pbW = getPropertyByPath(currentConfig, "appearance.pinnedBorder.width");
    elPinnedWidth.value = (pbW !== undefined) ? pbW : 2;
  }
  const elPinnedOpacity = document.getElementById("app_pinnedBorder_opacity");
  if (elPinnedOpacity) {
    const pbOp = getPropertyByPath(currentConfig, "appearance.pinnedBorder.opacity");
    elPinnedOpacity.value = (pbOp !== undefined) ? pbOp : 90;
  }
  updatePinnedBorderControlsState();

  syncColorControl("appearance.osd.backgroundColor", "col_osd_bgColor", "text_osd_bgColor", "box_osd_bgColor");
  const elOsdBgOpacity = document.getElementById("app_osd_bgOpacity");
  if (elOsdBgOpacity) {
    const op = getPropertyByPath(currentConfig, "appearance.osd.backgroundOpacity");
    elOsdBgOpacity.value = (op !== undefined) ? op : 100;
  }
  syncColorControl("appearance.osd.textColor", "col_osd_textColor", "text_osd_textColor", "box_osd_textColor");
  const elOsdBorderTrans = document.getElementById("app_osd_borderTransparent");
  if (elOsdBorderTrans) elOsdBorderTrans.checked = !!getPropertyByPath(currentConfig, "appearance.osd.borderTransparent");
  syncColorControl("appearance.osd.borderColor", "col_osd_borderColor", "text_osd_borderColor", "box_osd_borderColor");
  const elOsdBorderWidth = document.getElementById("app_osd_borderWidth");
  if (elOsdBorderWidth) {
    const bw = getPropertyByPath(currentConfig, "appearance.osd.borderWidth");
    elOsdBorderWidth.value = (bw !== undefined) ? bw : 1;
  }
  const elOsdCornerRadius = document.getElementById("app_osd_cornerRadius");
  if (elOsdCornerRadius) {
    const cr = getPropertyByPath(currentConfig, "appearance.osd.cornerRadius");
    elOsdCornerRadius.value = (cr !== undefined) ? cr : 10;
  }
  updateOsdBorderControlsState();
  updateOsdPreview();

  syncProfileSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  updateResetButtonsStatus();
}

function onAnimationsEnabledChange(checked) {
  updateSetting("appearance.animationsEnabled", checked ? 1 : 0);
  updateAnimationDurationControlState();
}

function isPocketEnabled() {
  const val = getPropertyByPath(currentConfig, "general.pocket.enabled");
  return (val === undefined) ? true : !!val;
}

function onPocketEnabledChange(checked) {
  updateSetting("general.pocket.enabled", !!checked);
  updatePocketControlsState();
  renderHotkeysList();
}

function updatePocketControlsState() {
  const enabled = isPocketEnabled();
  for (const rowId of ["row_col_pocketTheme", "row_col_pocketWindowBorder", "row_app_pocketBorderWidth"]) {
    const row = document.getElementById(rowId);
    if (row) row.classList.toggle("is-disabled", !enabled);
  }
}

function isFullscreenSwitchEnabled() {
  const val = getPropertyByPath(currentConfig, "general.fullscreenSwitch.enabled");
  return (val === undefined) ? true : !!val;
}

function onFullscreenSwitchEnabledChange(checked) {
  updateSetting("general.fullscreenSwitch.enabled", !!checked);
  updateFullscreenSwitchControlsState();
  renderHotkeysList();
}

function updateFullscreenSwitchControlsState() {
  const enabled = isFullscreenSwitchEnabled();
  for (const rowId of ["row_fs_includeMaximized"]) {
    const row = document.getElementById(rowId);
    if (row) row.classList.toggle("is-disabled", !enabled);
  }
}

function isPinnedBorderEnabled() {
  const val = getPropertyByPath(currentConfig, "appearance.pinnedBorder.enabled");
  return (val === undefined) ? true : !!val;
}

function onPinnedBorderEnabledChange(checked) {
  updateSetting("appearance.pinnedBorder.enabled", checked ? 1 : 0);
  updatePinnedBorderControlsState();
}

function updatePinnedBorderControlsState() {
  const enabled = isPinnedBorderEnabled();
  for (const rowId of ["row_pinnedBorder_color", "row_pinnedBorder_width", "row_pinnedBorder_opacity"]) {
    const row = document.getElementById(rowId);
    if (row) row.classList.toggle("is-disabled", !enabled);
  }
}

function sendPinnedBorderPreview() {
  const enabled = isPinnedBorderEnabled();
  const color = getPropertyByPath(currentConfig, "appearance.pinnedBorder.color") || "#0078D7";
  const wRaw = getPropertyByPath(currentConfig, "appearance.pinnedBorder.width");
  const width = (wRaw !== undefined) ? wRaw : 2;
  const opRaw = getPropertyByPath(currentConfig, "appearance.pinnedBorder.opacity");
  const opacity = (opRaw !== undefined) ? opRaw : 90;
  sendToAhk("PREVIEW_PINNED_BORDER", { enabled: enabled ? 1 : 0, color, width, opacity });
}

function onPinnedBorderColorLive(hex) {
  setPropertyByPath(currentConfig, "appearance.pinnedBorder.color", hex);
  syncColorControl("appearance.pinnedBorder.color", "col_pinnedBorder_color", "text_pinnedBorder_color", "box_pinnedBorder_color", "#0078D7");
  sendPinnedBorderPreview();
}

function onPinnedBorderNumberLive(configPath, rawVal, minVal, maxVal) {
  const num = parseInt(rawVal, 10);
  if (isNaN(num)) return;
  const clamped = Math.min(maxVal, Math.max(minVal, num));
  setPropertyByPath(currentConfig, configPath, clamped);
  sendPinnedBorderPreview();
}

function getPeekerMode() {
  const mode = getPropertyByPath(currentConfig, "general.peeker.mode");
  return mode === "legacy" ? "legacy" : "new";
}

function getPeekerBlockedReason(actionKey) {
  const mode = getPeekerMode();
  const activateByModifierClick = !!getPropertyByPath(currentConfig, "general.peeker.activateByModifierClick");
  if (actionKey === "layer_peeker") {
    if (mode === "legacy") return t("peekerBindDisabledByMode");
    if (activateByModifierClick) return t("peekerBindBlockedByClick");
    return "";
  }
  if (actionKey === "legacy_peeker") {
    if (mode !== "legacy") return t("peekerBindDisabledByMode");
    return "";
  }
  return "";
}

function isHotkeyActionBlocked(actionKey) {
  return !!getPeekerBlockedReason(actionKey);
}

function updatePeekerControlsState() {
  const mode = getPeekerMode();
  const legacyMode = mode === "legacy";
  const elMode = document.getElementById("gen_peeker_mode");
  if (elMode) elMode.value = mode;

  const controls = [
    ["gen_peeker_activateByModifierClick", "row_peeker_activateByModifierClick"],
    ["gen_peeker_hoverAutoSelect", "row_peeker_hoverAutoSelect"]
  ];
  for (const [controlId, rowId] of controls) {
    const control = document.getElementById(controlId);
    if (control) control.disabled = legacyMode;
    const row = document.getElementById(rowId);
    if (row) row.classList.toggle("is-disabled", legacyMode);
  }
}

function onPeekerSettingChange(path, val) {
  updateSetting(path, val);
  if (recordingTarget && isHotkeyActionBlocked(recordingTarget.actionKey)) {
    stopRecording();
  }
  syncFormValues();
  renderHotkeysList();
}

// ------------------------------------------------------------ App Rules

let runningAppsCache = [];

function getAppRulesList() {
  if (!currentConfig.rules || typeof currentConfig.rules !== "object") {
    currentConfig.rules = {};
  }
  if (!Array.isArray(currentConfig.rules.appAssignments)) {
    currentConfig.rules.appAssignments = [];
  }
  return currentConfig.rules.appAssignments;
}

function saveAppRules() {
  saveConfigToStorage();
  sendToAhk("SET_SETTING", { key: "rules.appAssignments", value: getAppRulesList() });
}

function requestRunningApps() {
  sendToAhk("GET_RUNNING_APPS", {});
}

function renderRunningAppsSelect() {
  const sel = document.getElementById("running-apps-select");
  if (!sel) return;
  const placeholder = t("pickRunningAppPlaceholder");
  let html = `<option value="">${escapeHtml(placeholder)}</option>`;
  for (const app of runningAppsCache) {
    if (!app || !app.process) continue;
    const label = app.title ? `${app.process} — ${app.title.slice(0, 32)}` : app.process;
    html += `<option value="${escapeHtml(app.process)}">${escapeHtml(label)}</option>`;
  }
  sel.innerHTML = html;
}

function onRunningAppPicked(selEl) {
  if (!selEl || !selEl.value) return;
  addAppRule(selEl.value);
  selEl.value = "";
}

function addAppRule(processName) {
  const list = getAppRulesList();
  list.push({
    process: String(processName || "").trim().toLowerCase(),
    titleContains: "",
    class: "",
    mon: 1,
    ws: 1,
    enabled: 1
  });
  saveAppRules();
  renderAppRulesList();
}

function updateAppRule(idx, field, value) {
  const list = getAppRulesList();
  if (!list[idx]) return;
  if (field === "process") {
    list[idx].process = String(value || "").trim().toLowerCase();
  } else if (field === "titleContains" || field === "class") {
    list[idx][field] = String(value || "").trim();
  } else if (field === "mon") {
    const n = parseInt(value, 10);
    list[idx].mon = isNaN(n) ? 1 : Math.min(4, Math.max(1, n));
  } else if (field === "ws") {
    const n = parseInt(value, 10);
    list[idx].ws = isNaN(n) ? 1 : Math.min(9, Math.max(1, n));
  } else if (field === "enabled") {
    list[idx].enabled = value ? 1 : 0;
  }
  saveAppRules();
}

function removeAppRule(idx) {
  const list = getAppRulesList();
  if (idx < 0 || idx >= list.length) return;
  list.splice(idx, 1);
  saveAppRules();
  renderAppRulesList();
}

function renderAppRulesList() {
  const container = document.getElementById("app-rules-list");
  if (!container) return;
  const list = getAppRulesList();
  if (!list.length) {
    container.innerHTML = `<div class="app-rules-empty">${escapeHtml(t("appRulesEmpty"))}</div>`;
    return;
  }

  let html = "";
  list.forEach((rule, idx) => {
    const enabled = (rule.enabled === undefined) ? true : !!rule.enabled;
    const proc = rule.process || "";
    const titleFilter = rule.titleContains || "";
    const mon = Math.min(4, Math.max(1, parseInt(rule.mon, 10) || 1));
    const ws = Math.min(9, Math.max(1, parseInt(rule.ws, 10) || 1));

    let monOpts = "";
    for (let m = 1; m <= 4; m++) {
      monOpts += `<option value="${m}" ${m === mon ? "selected" : ""}>${escapeHtml(t("appRuleMonitor"))} ${m}</option>`;
    }
    let wsOpts = "";
    for (let w = 1; w <= 9; w++) {
      wsOpts += `<option value="${w}" ${w === ws ? "selected" : ""}>${escapeHtml(t("appRuleWorkspace"))} ${w}</option>`;
    }

    html += `<div class="app-rule-row">
      <label class="switch app-rule-toggle">
        <input type="checkbox" ${enabled ? "checked" : ""} onchange="updateAppRule(${idx}, 'enabled', this.checked)">
        <span class="slider"></span>
      </label>
      <input type="text" class="app-rule-input app-rule-proc" value="${escapeHtml(proc)}" placeholder="${escapeHtml(t("appRuleProcess"))}" onchange="updateAppRule(${idx}, 'process', this.value)">
      <input type="text" class="app-rule-input app-rule-title" value="${escapeHtml(titleFilter)}" placeholder="${escapeHtml(t("appRuleTitleFilter"))}" onchange="updateAppRule(${idx}, 'titleContains', this.value)">
      <select class="select-custom app-rule-select" onchange="updateAppRule(${idx}, 'mon', this.value)">${monOpts}</select>
      <select class="select-custom app-rule-select" onchange="updateAppRule(${idx}, 'ws', this.value)">${wsOpts}</select>
      <button type="button" class="btn-reset app-rule-remove" onclick="removeAppRule(${idx})" title="${escapeHtml(t("removeAppRuleTooltip"))}">✕</button>
    </div>`;
  });
  container.innerHTML = html;
}

function updateAnimationDurationControlState() {
  const raw = getPropertyByPath(currentConfig, "appearance.animationsEnabled");
  const enabled = (raw === undefined) ? true : !!raw;
  const rowDur = document.getElementById("row_animationDurationMs");
  if (rowDur) rowDur.classList.toggle("is-disabled", !enabled);
}

function onClampedNumberChange(configPath, rawVal, minVal, maxVal, fallback) {
  let num = parseInt(rawVal, 10);
  if (isNaN(num)) num = fallback;
  num = Math.min(maxVal, Math.max(minVal, num));
  setPropertyByPath(currentConfig, configPath, num);
  saveConfigToStorage();
  syncFormValues();
  sendToAhk("SET_SETTING", { key: configPath, value: num });
}

function onOsdColorLive(configPath, hex) {
  setPropertyByPath(currentConfig, configPath, hex);
  if (configPath === "appearance.osd.backgroundColor") {
    syncColorControl(configPath, "col_osd_bgColor", "text_osd_bgColor", "box_osd_bgColor");
  } else if (configPath === "appearance.osd.textColor") {
    syncColorControl(configPath, "col_osd_textColor", "text_osd_textColor", "box_osd_textColor");
  } else if (configPath === "appearance.osd.borderColor") {
    syncColorControl(configPath, "col_osd_borderColor", "text_osd_borderColor", "box_osd_borderColor");
  }
  updateOsdPreview();
}

function onOsdNumberChange(configPath, rawVal, minVal, maxVal, fallback) {
  let num = parseInt(rawVal, 10);
  if (isNaN(num)) num = fallback;
  num = Math.min(maxVal, Math.max(minVal, num));
  setPropertyByPath(currentConfig, configPath, num);
  saveConfigToStorage();
  syncFormValues();
  sendToAhk("SET_SETTING", { key: configPath, value: num });
}

function onOsdBorderTransparentChange(checked) {
  updateSetting("appearance.osd.borderTransparent", !!checked);
  updateOsdBorderControlsState();
  updateOsdPreview();
}

function updateOsdBorderControlsState() {
  const isTransparent = !!getPropertyByPath(currentConfig, "appearance.osd.borderTransparent");
  const rowColor = document.getElementById("row_osd_borderColor");
  const rowWidth = document.getElementById("row_osd_borderWidth");
  if (rowColor) rowColor.classList.toggle("is-disabled", isTransparent);
  if (rowWidth) rowWidth.classList.toggle("is-disabled", isTransparent);
}

function updateOsdPreview() {
  const strip = document.getElementById("osd-preview-strip");
  if (!strip) return;

  const bgHex = getPropertyByPath(currentConfig, "appearance.osd.backgroundColor") || "#1A1A1A";
  const bgOpacityRaw = getPropertyByPath(currentConfig, "appearance.osd.backgroundOpacity");
  const bgOpacity = Math.min(100, Math.max(0, bgOpacityRaw !== undefined ? Number(bgOpacityRaw) : 100));
  const textHex = getPropertyByPath(currentConfig, "appearance.osd.textColor") || "#FFFFFF";
  const borderTransparent = !!getPropertyByPath(currentConfig, "appearance.osd.borderTransparent");
  const borderHex = getPropertyByPath(currentConfig, "appearance.osd.borderColor") || "#3D3D3D";
  const borderWidthRaw = getPropertyByPath(currentConfig, "appearance.osd.borderWidth");
  const borderWidth = Math.min(10, Math.max(1, borderWidthRaw !== undefined ? Number(borderWidthRaw) : 1));
  const cornerRadiusRaw = getPropertyByPath(currentConfig, "appearance.osd.cornerRadius");
  const cornerRadius = Math.min(32, Math.max(0, cornerRadiusRaw !== undefined ? Number(cornerRadiusRaw) : 10));

  const rgb = /^#[0-9a-fA-F]{6}$/.test(bgHex) ? hexToRgb(bgHex) : { r: 26, g: 26, b: 26 };
  const bgCss = `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${(bgOpacity / 100).toFixed(2)})`;

  strip.querySelectorAll(".osd-preview-pill").forEach(pill => {
    pill.style.backgroundColor = bgCss;
    pill.style.color = textHex;
    pill.style.borderRadius = `${cornerRadius}px`;
    pill.style.borderStyle = "solid";
    if (borderTransparent) {
      pill.style.borderWidth = "0px";
      pill.style.borderColor = "transparent";
    } else {
      pill.style.borderWidth = `${borderWidth}px`;
      pill.style.borderColor = borderHex;
    }
  });
}

function previewOsd(kind) {
  sendToAhk("PREVIEW_OSD", { kind: kind });
}

function syncColorControl(configPath, inputId, textId, boxId, fallbackVal) {
  const val = getPropertyByPath(currentConfig, configPath) || fallbackVal || "#000000";
  const inp = document.getElementById(inputId);
  const txt = document.getElementById(textId);
  const box = document.getElementById(boxId);
  if (inp) inp.value = val;
  if (txt) txt.value = String(val).toUpperCase();
  if (box) box.style.backgroundColor = val;
}

function onOsdPositionChange(val, save = true) {
  const rowCustom = document.getElementById("row_osd_posYPercent");
  if (rowCustom) {
    rowCustom.style.display = (val === "custom") ? "flex" : "none";
  }
  if (save) {
    updateSetting("general.osd.position", val);
  }
}

function onColorInput(configPath, hex) {
  setPropertyByPath(currentConfig, configPath, hex);
  saveConfigToStorage();
  syncFormValues();
  sendToAhk("SET_SETTING", { key: configPath, value: hex });
}

function onHexTextInput(configPath, val) {
  if (/^#[0-9A-Fa-f]{6}$/.test(val)) {
    setPropertyByPath(currentConfig, configPath, val);
    saveConfigToStorage();
    syncFormValues();
    sendToAhk("SET_SETTING", { key: configPath, value: val });
  }
}

function updateSetting(path, val) {
  setPropertyByPath(currentConfig, path, val);
  saveConfigToStorage();
  updateResetButtonsStatus();
  sendToAhk("SET_SETTING", { key: path, value: val });
}

function exportSettings() {
  sendToAhk("EXPORT_SETTINGS", { title: t("settingsExport") });
}

function importSettings() {
  sendToAhk("IMPORT_SETTINGS", { title: t("settingsImport") });
}

function resetField(path) {
  const defVal = getPropertyByPath(window.DEFAULT_CONFIG, path);
  if (defVal === undefined) return;
  setPropertyByPath(currentConfig, path, JSON.parse(JSON.stringify(defVal)));
  if (path === "general.osd.position") {
    onOsdPositionChange(defVal, false);
  }
  saveConfigToStorage();
  syncFormValues();
  if (path === "appearance.settingsTheme") {
    applyTheme(lastSystemTheme);
  }
  sendToAhk("SET_SETTING", { key: path, value: defVal });
}

function resetActiveTab() {
  if (!confirm(t("confirmResetTab"))) return;

  if (activeTabId === "tab-general") {
    currentConfig.general = JSON.parse(JSON.stringify(window.DEFAULT_CONFIG.general));
    saveConfigToStorage();
    syncFormValues();
    sendToAhk("SET_SETTING", { key: "general", value: currentConfig.general });
  } else if (activeTabId === "tab-appearance") {
    currentConfig.appearance = JSON.parse(JSON.stringify(window.DEFAULT_CONFIG.appearance));
    saveConfigToStorage();
    applyTheme(lastSystemTheme);
    syncFormValues();
    sendToAhk("SET_SETTING", { key: "appearance", value: currentConfig.appearance });
  } else if (activeTabId === "tab-hotkeys") {
    const activeProf = getActiveProfileName();
    const defProf = window.DEFAULT_CONFIG.hotkeys.profiles["default"];
    currentConfig.hotkeys.profiles[activeProf] = JSON.parse(JSON.stringify(defProf));
    setPrimaryModifierValue(activeProf, "LAlt");
    saveConfigToStorage();
    renderPrimaryModifierBar();
    renderHotkeysList();
    sendToAhk("APPLY_PRIMARY_MODIFIER", {
      profile: String(activeProf),
      primaryModifier: "LAlt",
      binds: currentConfig.hotkeys.profiles[activeProf]
    });
  }
}

function valuesEqualNormalized(a, b) {
  const norm = (v) => (typeof v === "boolean") ? (v ? 1 : 0) : v;
  return JSON.stringify(norm(a)) === JSON.stringify(norm(b));
}

function updateResetButtonsStatus() {
  document.querySelectorAll(".btn-reset").forEach(btn => {
    const onclickAttr = btn.getAttribute("onclick");
    if (!onclickAttr) return;
    const match = onclickAttr.match(/resetField\('([^']+)'\)/);
    if (!match) return;
    const path = match[1];
    const currVal = getPropertyByPath(currentConfig, path);
    const defVal = getPropertyByPath(window.DEFAULT_CONFIG, path);
    const isModified = !valuesEqualNormalized(currVal, defVal);
    btn.classList.toggle("is-modified", isModified);
  });
}

function getActiveProfileName() {
  const hotkeys = (currentConfig && currentConfig.hotkeys) ? currentConfig.hotkeys : null;
  const raw = hotkeys ? hotkeys.activeProfile : undefined;
  if (raw === undefined || raw === null || String(raw) === "") return "default";
  return String(raw);
}

function getActiveProfileBinds() {
  const profName = String(getActiveProfileName());
  if (!currentConfig.hotkeys || typeof currentConfig.hotkeys !== "object") {
    currentConfig.hotkeys = {};
  }
  if (!currentConfig.hotkeys.profiles || typeof currentConfig.hotkeys.profiles !== "object") {
    currentConfig.hotkeys.profiles = {};
  }
  if (!currentConfig.hotkeys.profiles[profName] || typeof currentConfig.hotkeys.profiles[profName] !== "object") {
    currentConfig.hotkeys.profiles[profName] = {};
  }
  return currentConfig.hotkeys.profiles[profName];
}

function syncProfileSelect() {
  const sel = document.getElementById("profile-select");
  if (!sel) return;
  sel.innerHTML = "";
  const profiles = Object.keys(currentConfig.hotkeys.profiles);
  const active = getActiveProfileName();
  profiles.forEach(name => {
    const opt = document.createElement("option");
    opt.value = name;
    opt.textContent = name === "default" ? t("defaultProfileName") : name;
    if (name === active) opt.selected = true;
    sel.appendChild(opt);
  });
}

function getPrimaryModifier(profName) {
  const active = String(profName || getActiveProfileName());
  const map = currentConfig.hotkeys && currentConfig.hotkeys.primaryModifiers;
  return (map && map[active]) ? String(map[active]) : "LAlt";
}

function setPrimaryModifierValue(profName, mod) {
  if (!currentConfig.hotkeys.primaryModifiers || typeof currentConfig.hotkeys.primaryModifiers !== "object") {
    currentConfig.hotkeys.primaryModifiers = {};
  }
  currentConfig.hotkeys.primaryModifiers[String(profName)] = String(mod);
}

function normalizeModToken(token) {
  const low = String(token || "").trim().toLowerCase();
  if (low === "control") return "ctrl";
  if (low === "windows") return "win";
  if (low === "leftalt" || low === "altleft") return "lalt";
  if (low === "rightalt" || low === "altright" || low === "altgr" || low === "altgraph") return "ralt";
  if (low === "leftctrl" || low === "ctrlleft" || low === "lcontrol") return "lctrl";
  if (low === "rightctrl" || low === "ctrlright" || low === "rcontrol") return "rctrl";
  if (low === "leftshift" || low === "shiftleft") return "lshift";
  if (low === "rightshift" || low === "shiftright") return "rshift";
  if (low === "leftwin" || low === "winleft") return "lwin";
  if (low === "rightwin" || low === "winright") return "rwin";
  if (low === "meta") return "win";
  return low;
}

function getModifierFamily(token) {
  const norm = normalizeModToken(token);
  if (norm === "alt" || norm === "lalt" || norm === "ralt") return "alt";
  if (norm === "ctrl" || norm === "lctrl" || norm === "rctrl") return "ctrl";
  if (norm === "shift" || norm === "lshift" || norm === "rshift") return "shift";
  if (norm === "win" || norm === "lwin" || norm === "rwin") return "win";
  if (norm === "numlock" || norm === "capslock" || norm === "scrolllock") return norm;
  return norm;
}

function isSideSpecificModifier(token) {
  const norm = normalizeModToken(token);
  return ["lalt", "ralt", "lctrl", "rctrl", "lshift", "rshift", "lwin", "rwin"].includes(norm);
}

function dedupeModifierTokens(tokens, preferredToken) {
  const result = [];
  const preferredNorm = preferredToken ? normalizeModToken(preferredToken) : "";
  const preferredFamily = preferredToken ? getModifierFamily(preferredToken) : "";

  const add = (token, isPreferred) => {
    if (!token) return;
    const norm = normalizeModToken(token);
    if (!norm) return;
    const family = getModifierFamily(norm);
    const idx = result.findIndex(t => normalizeModToken(t) === norm || getModifierFamily(t) === family);
    if (idx < 0) {
      result.push(token);
      return;
    }
    const existingNorm = normalizeModToken(result[idx]);
    if (isPreferred) {
      result[idx] = token;
      return;
    }
    if (getModifierFamily(result[idx]) === family && !isSideSpecificModifier(existingNorm) && isSideSpecificModifier(norm)) {
      result[idx] = token;
    }
  };

  // Keep the new primary modifier when it collides with an equivalent family
  // member (for example LAlt + Alt) regardless of token order.
  for (const token of tokens) {
    add(token, preferredToken && normalizeModToken(token) === preferredNorm);
  }
  if (preferredToken && !result.some(t => normalizeModToken(t) === preferredNorm && getModifierFamily(t) === preferredFamily)) {
    add(preferredToken, true);
  }
  return result;
}

function pickPrefixFallbackModifier(newMod, existingTokens) {
  const usedFamilies = new Set(existingTokens.map(getModifierFamily));
  usedFamilies.add(getModifierFamily(newMod));
  for (const candidate of ["Ctrl", "Alt", "Shift", "Win"]) {
    if (!usedFamilies.has(getModifierFamily(candidate))) return candidate;
  }
  return "Ctrl";
}

function replacePrimaryModifierInCombo(combo, oldMod, newMod, isPrefixAction, requireTwoMods) {
  if (typeof combo !== "string" || !combo.trim()) return combo;
  const parts = combo.split("+").map(p => p.trim()).filter(Boolean);
  if (!parts.length) return combo;

  const oldNorm = normalizeModToken(oldMod);
  const newNorm = normalizeModToken(newMod);
  if (!newNorm) return combo;

  if (isPrefixAction) {
    const found = parts.some(p => normalizeModToken(p) === oldNorm);
    if (!found) return combo;
    const replacedTokens = parts.map(p => (normalizeModToken(p) === oldNorm ? newMod : p));

    // Keep only one instance of the replacement modifier; the new modifier
    // wins over generic Alt/Ctrl/Shift/Win aliases from the same family.
    const deduped = [];
    let placedNew = false;
    const newFamily = getModifierFamily(newMod);
    for (const token of replacedTokens) {
      if (normalizeModToken(token) === newNorm) {
        if (!placedNew) {
          deduped.push(newMod);
          placedNew = true;
        }
        continue;
      }
      if (getModifierFamily(token) === newFamily) continue;
      if (deduped.some(t => normalizeModToken(t) === normalizeModToken(token) || getModifierFamily(t) === getModifierFamily(token))) {
        continue;
      }
      deduped.push(token);
    }

    const needsTwoMods = !!requireTwoMods || parts.length >= 2;
    if (needsTwoMods && deduped.length < 2) {
      deduped.push(pickPrefixFallbackModifier(newMod, deduped));
    }
    return deduped.join(" + ");
  }

  if (parts.length < 2) return combo;
  const mods = parts.slice(0, -1);
  const key = parts[parts.length - 1];
  let found = false;

  for (const m of mods) {
    if (normalizeModToken(m) === oldNorm) {
      found = true;
      break;
    }
  }
  if (!found) {
    // Still clean accidental duplicate modifier families (e.g. LAlt + Alt + Left).
    const cleaned = dedupeModifierTokens(mods);
    if (cleaned.length === mods.length) return combo;
    return [...cleaned, key].join(" + ");
  }
  if (normalizeModToken(key) === newNorm) return combo;

  const rawMods = mods.map(m => (normalizeModToken(m) === oldNorm ? newMod : m));
  let normalizedMods = rawMods;
  if (getModifierFamily(oldMod) === "alt" && !isStandardModifierKey(newMod)) {
    // A leftover generic Alt alias of the old Alt primary is redundant once
    // the primary moves to a non-modifier key such as NumLock.
    normalizedMods = rawMods.filter(m => getModifierFamily(m) !== "alt" || normalizeModToken(m) === newNorm);
  }
  const finalMods = dedupeModifierTokens(normalizedMods, newMod);
  if (!finalMods.length) return combo;
  return [...finalMods, key].join(" + ");
}

function applyPrimaryModifier(newMod) {
  const cleanMod = String(newMod || "").trim();
  if (!cleanMod) return;
  const activeProf = String(getActiveProfileName());
  const oldMod = getPrimaryModifier(activeProf);
  const binds = getActiveProfileBinds();

  if (Object.prototype.hasOwnProperty.call(binds, "__PRIMARY_MODIFIER__")) {
    delete binds["__PRIMARY_MODIFIER__"];
  }

  if (normalizeModToken(cleanMod) !== normalizeModToken(oldMod)) {
    for (const actionKey in binds) {
      if (actionKey === "__PRIMARY_MODIFIER__") continue;
      const list = binds[actionKey];
      if (!Array.isArray(list)) continue;
      const isPrefix = (actionKey === "window_mouse_modifier" || actionKey === "move_window_prefix");
      const requireTwoMods = (actionKey === "move_window_prefix");
      const updated = [];
      for (const combo of list) {
        const nextCombo = replacePrimaryModifierInCombo(combo, oldMod, cleanMod, isPrefix, requireTwoMods);
        if (!updated.includes(nextCombo)) {
          updated.push(nextCombo);
        }
      }
      binds[actionKey] = updated;
    }
  }

  setPrimaryModifierValue(activeProf, cleanMod);
  resetRecorderState();
  saveConfigToStorage();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("APPLY_PRIMARY_MODIFIER", {
    profile: String(activeProf),
    primaryModifier: cleanMod,
    binds: binds
  });
  sendToAhk("STOP_KEY_RECORDING", {});
}

function startPrimaryModifierRecording() {
  resetRecorderState();
  recordingTarget = { actionKey: "__PRIMARY_MODIFIER__" };
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("START_KEY_RECORDING", {});
}

function resetPrimaryModifier() {
  applyPrimaryModifier("LAlt");
}

function renderPrimaryModifierBar() {
  const container = document.getElementById("primary-modifier-controls");
  if (!container) return;

  const currentMod = getPrimaryModifier();
  const isRecording = recordingTarget && recordingTarget.actionKey === "__PRIMARY_MODIFIER__";
  const isModified = normalizeModToken(currentMod) !== "lalt";

  if (isRecording) {
    container.innerHTML = `<div class="recording-chip">
      <span>${escapeHtml(t("pressKeyPrompt"))}</span>
      <span class="recording-cancel" onclick="cancelRecording()">${escapeHtml(t("cancelKeyRecord"))}</span>
    </div>`;
    return;
  }

  container.innerHTML = `
    <span class="primary-modifier-chip">${escapeHtml(currentMod)}</span>
    <button class="btn-add-bind" onclick="startPrimaryModifierRecording()">${escapeHtml(t("changePrimaryModBtn"))}</button>
    <button class="btn-reset ${isModified ? "is-modified" : ""}" onclick="resetPrimaryModifier()" title="${escapeHtml(t("resetFieldTooltip"))}">
      <svg viewBox="0 0 24 24"><path d="M17.65 6.35C16.2 4.9 14.21 4 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08c-.82 2.33-3.04 4-5.65 4-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z"/></svg>
    </button>
  `;
}

function onProfileChange(profName) {
  const profileName = String(profName);
  currentConfig.hotkeys.activeProfile = profileName;
  saveConfigToStorage();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("SWITCH_KEYBIND_PROFILE", { profile: profileName });
}

function addNewProfile() {
  const name = prompt(t("promptNewProfile"));
  if (!name || !String(name).trim()) return;
  const cleanName = String(name).trim();
  if (currentConfig.hotkeys.profiles[cleanName]) {
    alert(t("profileAlreadyExists"));
    return;
  }
  const defBinds = window.DEFAULT_CONFIG.hotkeys.profiles["default"] || {};
  const initialBinds = JSON.parse(JSON.stringify(defBinds));
  currentConfig.hotkeys.profiles[cleanName] = initialBinds;
  setPrimaryModifierValue(cleanName, "LAlt");
  currentConfig.hotkeys.activeProfile = String(cleanName);
  saveConfigToStorage();
  syncProfileSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("SAVE_KEYBIND_PROFILE", { profile: String(cleanName), binds: initialBinds, primaryModifier: "LAlt" });
}

function renameProfile() {
  const active = getActiveProfileName();
  if (active === "default") {
    alert(t("cannotDeleteDefaultProfile"));
    return;
  }
  const newName = prompt(t("promptRenameProfile"), active);
  if (!newName || !String(newName).trim() || String(newName).trim() === active) return;
  const clean = String(newName).trim();
  if (currentConfig.hotkeys.profiles[clean]) {
    alert(t("profileAlreadyExists"));
    return;
  }
  const binds = currentConfig.hotkeys.profiles[active];
  const pm = getPrimaryModifier(active);
  delete currentConfig.hotkeys.profiles[active];
  if (currentConfig.hotkeys.primaryModifiers) {
    delete currentConfig.hotkeys.primaryModifiers[active];
  }
  currentConfig.hotkeys.profiles[clean] = binds;
  setPrimaryModifierValue(clean, pm);
  currentConfig.hotkeys.activeProfile = String(clean);
  saveConfigToStorage();
  syncProfileSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("RENAME_KEYBIND_PROFILE", { oldName: String(active), newName: String(clean) });
}

function duplicateProfile() {
  const active = getActiveProfileName();
  const defName = active + t("duplicateProfileSuffix");
  const newName = prompt(t("promptDuplicateProfile"), defName);
  if (!newName || !String(newName).trim()) return;
  const clean = String(newName).trim();
  if (currentConfig.hotkeys.profiles[clean]) {
    alert(t("profileAlreadyExists"));
    return;
  }
  const bindsCopy = JSON.parse(JSON.stringify(currentConfig.hotkeys.profiles[active] || {}));
  const pm = getPrimaryModifier(active);
  currentConfig.hotkeys.profiles[clean] = bindsCopy;
  setPrimaryModifierValue(clean, pm);
  currentConfig.hotkeys.activeProfile = String(clean);
  saveConfigToStorage();
  syncProfileSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("SAVE_KEYBIND_PROFILE", { profile: String(clean), binds: bindsCopy, primaryModifier: pm });
}

function deleteProfile() {
  const active = getActiveProfileName();
  if (active === "default") {
    alert(t("cannotDeleteDefaultProfile"));
    return;
  }
  if (!confirm(t("confirmDeleteProfile", { name: active }))) return;
  delete currentConfig.hotkeys.profiles[active];
  if (currentConfig.hotkeys.primaryModifiers) {
    delete currentConfig.hotkeys.primaryModifiers[active];
  }
  currentConfig.hotkeys.activeProfile = "default";
  saveConfigToStorage();
  syncProfileSelect();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("DELETE_KEYBIND_PROFILE", { profile: active });
}

function filterHotkeys(query) {
  currentSearchQuery = (query || "").trim().toLowerCase();
  renderHotkeysList();
}

const CONFLICT_FAMILIES = [
  { generic: "alt", sides: ["lalt", "ralt"] },
  { generic: "ctrl", sides: ["lctrl", "rctrl"] },
  { generic: "shift", sides: ["lshift", "rshift"] },
  { generic: "win", sides: ["lwin", "rwin"] }
];

function normalizeConflictToken(token) {
  const low = String(token || "").trim().toLowerCase().replace(/[\s_-]+/g, "");
  if (!low) return "";
  if (low === "control" || low === "ctrl") return "ctrl";
  if (low === "lctrl" || low === "leftctrl" || low === "ctrlleft" || low === "lcontrol" || low === "leftcontrol") return "lctrl";
  if (low === "rctrl" || low === "rightctrl" || low === "ctrlright" || low === "rcontrol" || low === "rightcontrol") return "rctrl";
  if (low === "alt") return "alt";
  if (low === "lalt" || low === "leftalt" || low === "altleft") return "lalt";
  if (low === "ralt" || low === "rightalt" || low === "altright" || low === "altgr" || low === "altgraph") return "ralt";
  if (low === "shift") return "shift";
  if (low === "lshift" || low === "leftshift" || low === "shiftleft") return "lshift";
  if (low === "rshift" || low === "rightshift" || low === "shiftright") return "rshift";
  if (low === "win" || low === "windows" || low === "meta") return "win";
  if (low === "lwin" || low === "leftwin" || low === "winleft") return "lwin";
  if (low === "rwin" || low === "rightwin" || low === "winright") return "rwin";
  return low;
}

function collapseGenericModifierAliases(tokenSet) {
  for (const def of CONFLICT_FAMILIES) {
    if (def.sides.some(side => tokenSet.has(side))) {
      tokenSet.delete(def.generic);
    }
  }
  return tokenSet;
}

function normalizeCombo(combo) {
  if (typeof combo !== "string" || !combo.trim()) return "";
  const tokens = combo.split("+").map(normalizeConflictToken).filter(Boolean);
  const unique = collapseGenericModifierAliases(new Set(tokens));
  return Array.from(unique).sort().join("+");
}

// Expands generic modifiers (Alt, Ctrl, Shift, Win) into their side-specific
// variants. Generic Alt therefore conflicts with LAlt, while LAlt and RAlt stay
// distinct and never conflict with each other.
function expandComboSideVariants(combo) {
  if (typeof combo !== "string" || !combo.trim()) return [];
  const tokens = combo.split("+").map(normalizeConflictToken).filter(Boolean);
  if (!tokens.length) return [];
  const unique = collapseGenericModifierAliases(new Set(tokens));
  const sorted = Array.from(unique).sort();
  const options = sorted.map(token => {
    const family = CONFLICT_FAMILIES.find(def => def.generic === token);
    return family ? family.sides : [token];
  });
  let variants = [""];
  for (const opts of options) {
    const next = [];
    for (const variant of variants) {
      for (const opt of opts) {
        next.push(variant ? `${variant}+${opt}` : opt);
      }
    }
    variants = next;
  }
  return Array.from(new Set(variants)).sort();
}

// Actions that share an equivalent shortcut. Generic Alt conflicts with LAlt
// or RAlt, side variants stay distinct, and bindings of the inactive Peeker
// mode (or keyboard Peeker bindings blocked by Modifier + Left Click) are
// ignored.
function findHotkeyConflicts(binds) {
  const byVariant = new Map();
  const pocketDisabled = !isPocketEnabled();
  const fsDisabled = !isFullscreenSwitchEnabled();
  const peekerMode = getPeekerMode();
  const peekerClickMode = !!getPropertyByPath(currentConfig, "general.peeker.activateByModifierClick");
  for (const actionKey in binds) {
    if (actionKey === "__PRIMARY_MODIFIER__") continue;
    if (pocketDisabled && (actionKey === "pocket_toggle_window" || actionKey === "pocket_cycle" || actionKey === "pocket_summon")) {
      continue;
    }
    if (fsDisabled && (actionKey === "fullscreen_next" || actionKey === "fullscreen_prev")) {
      continue;
    }
    if (actionKey === "layer_peeker" && (peekerMode === "legacy" || peekerClickMode)) {
      continue;
    }
    if (actionKey === "legacy_peeker" && peekerMode === "new") {
      continue;
    }
    const list = binds[actionKey];
    if (!Array.isArray(list)) continue;
    for (const combo of list) {
      if (typeof combo !== "string" || !combo.trim()) continue;
      const variants = expandComboSideVariants(combo);
      for (const variant of variants) {
        if (!byVariant.has(variant)) byVariant.set(variant, new Set());
        byVariant.get(variant).add(actionKey);
      }
    }
  }

  const conflicts = new Map();
  const combos = [];
  byVariant.forEach((actions, variant) => {
    if (actions.size < 2) return;
    combos.push(variant);
    actions.forEach(actionKey => {
      if (!conflicts.has(actionKey)) conflicts.set(actionKey, new Set());
      actions.forEach(other => {
        if (other !== actionKey) conflicts.get(actionKey).add(other);
      });
    });
  });
  combos.sort();
  return { conflicts, combos };
}

function renderHotkeysList() {
  const container = document.getElementById("hotkeys-list-container");
  if (!container) return;

  const binds = getActiveProfileBinds();
  const defBinds = window.DEFAULT_CONFIG.hotkeys.profiles["default"] || {};
  const { conflicts, combos } = findHotkeyConflicts(binds);

  const groups = {
    sys: { title: t("groupHotkeysSys"), items: [] },
    overview: { title: t("groupHotkeysOverview"), items: [] },
    pocket: { title: t("groupHotkeysPocket"), items: [] },
    workspaces: { title: t("groupHotkeysWorkspaces"), items: [] },
    window: { title: t("groupHotkeysWindow"), items: [] }
  };

  const pocketDisabled = !isPocketEnabled();
  const fsDisabled = !isFullscreenSwitchEnabled();
  HOTKEY_ACTIONS.forEach(act => {
    if (pocketDisabled && act.group === "pocket") return;
    if (fsDisabled && (act.key === "fullscreen_next" || act.key === "fullscreen_prev")) return;
    const title = t(act.i18nTitle, act.param ? { n: act.param } : null);
    const desc = t(act.i18nDesc, act.param ? { n: act.param } : null);
    const rawAssigned = binds[act.key];
    const assignedBinds = Array.isArray(rawAssigned)
      ? rawAssigned.filter(b => typeof b === "string")
      : (typeof rawAssigned === "string" && rawAssigned.trim() ? [rawAssigned] : []);

    if (currentSearchQuery) {
      const matchTitle = title.toLowerCase().includes(currentSearchQuery);
      const matchDesc = desc.toLowerCase().includes(currentSearchQuery);
      const matchBinds = assignedBinds.some(b => b.toLowerCase().includes(currentSearchQuery));
      if (!matchTitle && !matchDesc && !matchBinds) return;
    }

    groups[act.group].items.push({
      action: act,
      title: title,
      desc: desc,
      assigned: assignedBinds,
      defaults: Array.isArray(defBinds[act.key]) ? defBinds[act.key] : [],
      blockedReason: getPeekerBlockedReason(act.key)
    });
  });

  let html = "";
  if (combos.length > 0) {
    html += `<div class="conflict-banner">
      <span class="conflict-banner-icon">!</span>
      <span>${escapeHtml(t("hotkeyConflictsSummary", { combos: combos.join(", ") }))}</span>
    </div>`;
  }
  for (const gKey in groups) {
    const group = groups[gKey];
    if (group.items.length === 0) continue;

    html += `<div class="settings-group">
      <div class="group-title">${group.title}</div>
      <div class="group-cards">`;

    group.items.forEach(item => {
      const isModified = JSON.stringify(item.assigned) !== JSON.stringify(item.defaults);
      const isRecording = recordingTarget && recordingTarget.actionKey === item.action.key;
      const hasConflict = conflicts.has(item.action.key);
      const isBlocked = !!item.blockedReason;
      const titleHtml = hasConflict
        ? `${item.title} <span class="conflict-badge" title="${escapeHtml(t("hotkeyConflictBadge"))}">!</span>`
        : item.title;

      html += `<div class="keybind-row${isBlocked ? " is-disabled" : ""}" data-action="${item.action.key}">
        <div class="setting-info">
          <div class="setting-title">${titleHtml}</div>
          ${item.desc ? `<div class="setting-desc">${item.desc}</div>` : ''}
        </div>
        <div class="setting-control-group">
          <div class="chips-container" id="chips-${item.action.key}">`;

      if (item.assigned.length === 0 && !isRecording) {
        html += `<span class="empty-bind-placeholder">${t("noKeybinds")}</span>`;
      } else {
        item.assigned.forEach((bindStr, idx) => {
          html += `<div class="key-chip">
            <kbd>${escapeHtml(bindStr)}</kbd>
            <span class="chip-remove" onclick="removeKeybind('${item.action.key}', ${idx})" title="${escapeHtml(t("removeBind"))}">
              <svg viewBox="0 0 24 24"><path d="M19 6.41L17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z"/></svg>
            </span>
          </div>`;
        });
      }

      if (isRecording) {
        html += `<div class="recording-chip">
          <span>${t("pressKeyPrompt")}</span>
          <span class="recording-cancel" onclick="cancelRecording()">${t("cancelKeyRecord")}</span>
        </div>`;
      } else {
        if (isBlocked) {
          html += `<span class="bind-disabled-reason">${escapeHtml(item.blockedReason)}</span>`;
        }
        html += `<button class="btn-add-bind" ${isBlocked ? "disabled" : ""} onclick="startRecording('${item.action.key}')">${t("addKeybindBtn")}</button>`;
      }

      html += `</div>
          <button class="btn-reset ${isModified ? 'is-modified' : ''}" onclick="resetKeybindAction('${item.action.key}')" title="${t('resetFieldTooltip')}">
            <svg viewBox="0 0 24 24"><path d="M17.65 6.35C16.2 4.9 14.21 4 12 4c-4.42 0-7.99 3.58-7.99 8s3.57 8 7.99 8c3.73 0 6.84-2.55 7.73-6h-2.08c-.82 2.33-3.04 4-5.65 4-3.31 0-6-2.69-6-6s2.69-6 6-6c1.66 0 3.14.69 4.22 1.78L13 11h7V4l-2.35 2.35z"/></svg>
          </button>
        </div>
      </div>`;
    });

    html += `</div></div>`;
  }

  container.innerHTML = html;
}

function escapeHtml(str) {
  const div = document.createElement("div");
  div.textContent = str;
  return div.innerHTML;
}

function removeKeybind(actionKey, index) {
  const binds = getActiveProfileBinds();
  if (Array.isArray(binds[actionKey])) {
    binds[actionKey].splice(index, 1);
    saveConfigToStorage();
    renderHotkeysList();
    sendToAhk("SET_SETTING", { key: `hotkeys.profiles.${getActiveProfileName()}.${actionKey}`, value: binds[actionKey] });
  }
}

function resetKeybindAction(actionKey) {
  const defBinds = window.DEFAULT_CONFIG.hotkeys.profiles["default"] || {};
  const binds = getActiveProfileBinds();
  binds[actionKey] = JSON.parse(JSON.stringify(defBinds[actionKey] || []));
  saveConfigToStorage();
  renderHotkeysList();
  sendToAhk("SET_SETTING", { key: `hotkeys.profiles.${getActiveProfileName()}.${actionKey}`, value: binds[actionKey] });
}

function startRecording(actionKey) {
  if (!actionKey || isHotkeyActionBlocked(actionKey)) return;
  resetRecorderState();
  recordingTarget = { actionKey: String(actionKey) };
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("START_KEY_RECORDING", {});
}

function resetRecorderState() {
  cancelPendingPrimaryCtrl();
  recordingTarget = null;
  heldCustomModifier = "";
  recorderHeldTokens = [];
  hostPressedTokens = new Set();
  altGraphKeys = new Set();
  hostAltGraphActive = false;
  recorderDedup = new Map();
  mouseModRecorderTokens = [];
  mouseModAltGrSeen = false;
}

function cancelPendingPrimaryCtrl() {
  if (pendingPrimaryCtrlTimer !== null) {
    clearTimeout(pendingPrimaryCtrlTimer);
    pendingPrimaryCtrlTimer = null;
  }
  pendingPrimaryCtrl = "";
}

function stopRecording() {
  resetRecorderState();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("STOP_KEY_RECORDING", {});
}

function cancelRecording() {
  stopRecording();
}

function commitRecordedKey(shortcutString) {
  if (!recordingTarget) return;
  const actionKey = recordingTarget.actionKey;
  if (actionKey === "__PRIMARY_MODIFIER__") {
    applyPrimaryModifier(shortcutString);
    return;
  }
  const binds = getActiveProfileBinds();

  if (!Array.isArray(binds[actionKey])) binds[actionKey] = [];
  if (!binds[actionKey].includes(shortcutString)) {
    binds[actionKey].push(shortcutString);
  }

  resetRecorderState();
  saveConfigToStorage();
  renderPrimaryModifierBar();
  renderHotkeysList();
  sendToAhk("SET_SETTING", { key: `hotkeys.profiles.${String(getActiveProfileName())}.${actionKey}`, value: binds[actionKey] });
  sendToAhk("STOP_KEY_RECORDING", {});
}

function isIgnoredRecorderKey(keyName) {
  const raw = String(keyName || "").trim();
  return !raw || raw === "Unidentified" || raw === "Process";
}

function isLockKey(keyName) {
  return ["numlock", "capslock", "scrolllock"].includes(normalizeModToken(keyName));
}

function isStandardModifierKey(keyName) {
  const norm = normalizeModToken(keyName);
  return ["ctrl", "lctrl", "rctrl", "alt", "lalt", "ralt", "shift", "lshift", "rshift", "win", "lwin", "rwin"].includes(norm);
}

function canonicalDisplayToken(token) {
  const norm = normalizeModToken(token);
  const names = {
    lalt: "LAlt",
    ralt: "RAlt",
    alt: "Alt",
    lctrl: "LCtrl",
    rctrl: "RCtrl",
    ctrl: "Ctrl",
    lshift: "LShift",
    rshift: "RShift",
    shift: "Shift",
    lwin: "LWin",
    rwin: "RWin",
    win: "Win",
    numlock: "NumLock",
    capslock: "CapsLock",
    scrolllock: "ScrollLock"
  };
  return names[norm] || String(token || "").trim();
}

function normalizeWebKeyToAhk(e) {
  if (!e) return "";
  const rawKey = String(e.key || "").trim();
  const rawCode = String(e.code || "").trim();
  const lowKey = rawKey.toLowerCase();
  const lowCode = rawCode.toLowerCase();

  if (lowKey === "lalt" || lowKey === "leftalt" || lowKey === "altleft") return "LAlt";
  if (lowKey === "ralt" || lowKey === "rightalt" || lowKey === "altright" || lowKey === "altgraph" || lowKey === "altgr") return "RAlt";
  if (lowKey === "lctrl" || lowKey === "leftctrl") return "LCtrl";
  if (lowKey === "rctrl" || lowKey === "rightctrl") return "RCtrl";
  if (lowKey === "lshift" || lowKey === "leftshift") return "LShift";
  if (lowKey === "rshift" || lowKey === "rightshift") return "RShift";
  if (lowKey === "lwin" || lowKey === "leftwin" || lowKey === "winleft") return "LWin";
  if (lowKey === "rwin" || lowKey === "rightwin" || lowKey === "winright") return "RWin";

  if (lowKey === "numlock" || lowCode === "numlock") return "NumLock";
  if (lowKey === "capslock" || lowCode === "capslock") return "CapsLock";
  if (lowKey === "scrolllock" || lowCode === "scrolllock") return "ScrollLock";

  if (lowCode === "altleft") return "LAlt";
  if (lowCode === "altright") return "RAlt";
  if (lowKey === "alt") return "Alt";
  if (lowKey === "control" || lowKey === "ctrl") {
    return lowCode === "controlright" ? "RCtrl" : "Ctrl";
  }
  if (lowKey === "shift") {
    return lowCode === "shiftright" ? "RShift" : "Shift";
  }
  if (lowKey === "meta" || lowKey === "os") {
    if (lowCode === "metaleft" || lowCode === "osleft") return "LWin";
    if (lowCode === "metaright" || lowCode === "osright") return "RWin";
    return "Win";
  }
  if (lowKey === "win" || lowKey === "windows") return "Win";
  if (lowKey === "unidentified" || lowKey === "process") return rawKey;

  const codeMap = {
    ArrowLeft: "Left",
    ArrowRight: "Right",
    ArrowUp: "Up",
    ArrowDown: "Down",
    Space: "Space",
    Tab: "Tab",
    Enter: "Enter",
    Escape: "Escape",
    Backspace: "Backspace",
    Delete: "Delete",
    Insert: "Insert",
    Home: "Home",
    End: "End",
    PageUp: "PageUp",
    PageDown: "PageDown",
    Pause: "Pause"
  };

  const code = rawCode || rawKey;
  if (codeMap[code]) return codeMap[code];
  if (code.startsWith("Key")) return code.substring(3);
  if (code.startsWith("Digit")) return code.substring(5);
  if (code.startsWith("Numpad")) {
    const numSub = code.substring(6);
    if (numSub.length > 0 && !isNaN(numSub)) return numSub;
  }
  if (!rawCode) {
    if (/^[a-z]$/i.test(rawKey)) return rawKey.toUpperCase();
    return rawKey;
  }
  return code;
}

function getEffectiveEventFlags(e) {
  const flags = {
    ctrlKey: !!(e && e.ctrlKey),
    altKey: !!(e && e.altKey),
    shiftKey: !!(e && e.shiftKey),
    metaKey: !!(e && e.metaKey)
  };
  const hostFamilies = new Set();
  hostPressedTokens.forEach(t => hostFamilies.add(getModifierFamily(t)));
  if (hostFamilies.has("ctrl")) flags.ctrlKey = true;
  if (hostFamilies.has("alt")) flags.altKey = true;
  if (hostFamilies.has("shift")) flags.shiftKey = true;
  if (hostFamilies.has("win")) flags.metaKey = true;
  return flags;
}

function isAltGraphEvent(e) {
  if (!e) return false;
  const rawKey = String(e.key || "").toLowerCase();
  if (rawKey === "altgraph" || rawKey === "altgr") return true;
  if (typeof e.getModifierState === "function") {
    try {
      if (e.getModifierState("AltGraph")) return true;
    } catch (err) {}
  }
  return false;
}

function isAltGraphEffective(e, keyName, flags, heldTokens) {
  if (isAltGraphEvent(e)) return true;
  if (altGraphKeys.size > 0 || hostAltGraphActive) return true;
  const keyNorm = normalizeModToken(keyName);
  if (keyNorm === "ralt" && flags.ctrlKey) return true;
  const keyIsModifier = isStandardModifierKey(keyName) || isLockKey(keyName);
  const heldHasCtrl = heldTokens.some(t => getModifierFamily(t) === "ctrl");
  if (!keyIsModifier && flags.ctrlKey && flags.altKey && !heldHasCtrl) return true;
  return false;
}

function modifierSortRank(token) {
  const fam = getModifierFamily(token);
  if (fam === "numlock" || fam === "capslock" || fam === "scrolllock") return 0;
  if (fam === "alt") return 1;
  if (fam === "ctrl") return 2;
  if (fam === "shift") return 3;
  if (fam === "win") return 4;
  return 5;
}

function addHeldToken(token) {
  const display = canonicalDisplayToken(token);
  const norm = normalizeModToken(display);
  if (!norm) return;
  if (recorderHeldTokens.some(t => normalizeModToken(t) === norm)) return;
  const fam = getModifierFamily(display);
  const sameFamilyIdx = recorderHeldTokens.findIndex(t => getModifierFamily(t) === fam);
  if (sameFamilyIdx >= 0 && isStandardModifierKey(display)) {
    const existing = recorderHeldTokens[sameFamilyIdx];
    if (!isSideSpecificModifier(existing) && isSideSpecificModifier(display)) {
      recorderHeldTokens[sameFamilyIdx] = display;
    }
    heldCustomModifier = recorderHeldTokens[0] || "";
    return;
  }
  recorderHeldTokens.push(display);
  heldCustomModifier = recorderHeldTokens[0] || "";
}

function removeHeldToken(keyName) {
  const norm = normalizeModToken(keyName);
  let idx = recorderHeldTokens.findIndex(t => normalizeModToken(t) === norm);
  if (idx < 0) {
    const fam = getModifierFamily(keyName);
    if (["alt", "ctrl", "shift", "win"].includes(fam)) {
      idx = recorderHeldTokens.findIndex(t => getModifierFamily(t) === fam);
    }
  }
  if (idx >= 0) recorderHeldTokens.splice(idx, 1);
  heldCustomModifier = recorderHeldTokens[0] || "";
}

function buildRecorderModifierTokens(e, keyName, includeKeyName) {
  const heldRaw = recorderHeldTokens.slice();
  const flags = getEffectiveEventFlags(e);
  const keyFam = getModifierFamily(keyName);
  const altGraphActive = isAltGraphEffective(e, keyName, flags, heldRaw);
  // AltGraph/AltGr is reported as Ctrl+Alt on Windows; drop any synthetic Ctrl
  // from the held list so the recorded combo never contains a phantom Ctrl.
  const held = altGraphActive
    ? heldRaw.filter(t => getModifierFamily(t) !== "ctrl")
    : heldRaw;
  const heldFamilies = new Set(held.map(t => getModifierFamily(t)));
  const result = [];

  const add = (token) => {
    if (!token) return;
    const norm = normalizeModToken(token);
    if (!norm) return;
    const fam = getModifierFamily(norm);
    const isStdFamily = ["alt", "ctrl", "shift", "win"].includes(fam);
    const idx = result.findIndex(t => {
      const tn = normalizeModToken(t);
      const tf = getModifierFamily(tn);
      if (isStdFamily) return tf === fam;
      return tn === norm;
    });
    if (idx < 0) {
      result.push(canonicalDisplayToken(token));
      return;
    }
    if (isStdFamily) {
      const existing = result[idx];
      if (!isSideSpecificModifier(existing) && isSideSpecificModifier(norm)) {
        result[idx] = canonicalDisplayToken(token);
      }
    }
  };

  for (const t of held) add(t);
  if (includeKeyName && (isStandardModifierKey(keyName) || isLockKey(keyName) || normalizeModToken(keyName) === normalizeModToken(getPrimaryModifier()))) {
    add(keyName);
  }

  if (altGraphActive) {
    if (!heldFamilies.has("alt") && keyFam !== "alt") add("RAlt");
    // AltGraph/AltGr synthesizes Ctrl on Windows; never add a phantom Ctrl here.
  } else {
    if (flags.ctrlKey && !heldFamilies.has("ctrl") && keyFam !== "ctrl") add("Ctrl");
    if (flags.altKey && !heldFamilies.has("alt") && keyFam !== "alt") add("Alt");
    if (flags.shiftKey && !heldFamilies.has("shift") && keyFam !== "shift") add("Shift");
    if (flags.metaKey && !heldFamilies.has("win") && keyFam !== "win") add("Win");
  }

  result.sort((a, b) => modifierSortRank(a) - modifierSortRank(b));
  return result;
}

function buildPureModifierChord(tokens) {
  const chord = [];
  for (const token of tokens) {
    const fam = getModifierFamily(token);
    let display = canonicalDisplayToken(token);
    if (fam === "alt") display = "Alt";
    else if (fam === "ctrl") display = "Ctrl";
    else if (fam === "shift") display = "Shift";
    else if (fam === "win") display = "Win";
    const norm = normalizeModToken(display);
    if (!chord.some(t => normalizeModToken(t) === norm)) {
      chord.push(display);
    }
  }
  chord.sort((a, b) => modifierSortRank(a) - modifierSortRank(b));
  return chord;
}

function isLayerModifierToken(keyName) {
  if (isStandardModifierKey(keyName) || isLockKey(keyName)) return true;
  const primary = getPrimaryModifier();
  return !isStandardModifierKey(primary) && !isLockKey(primary)
    && normalizeModToken(keyName) === normalizeModToken(primary);
}

function addMouseModifierToken(token) {
  const display = canonicalDisplayToken(token);
  const norm = normalizeModToken(display);
  if (!norm) return;
  if (mouseModRecorderTokens.some(t => normalizeModToken(t) === norm)) return;
  const fam = getModifierFamily(display);
  const isStdFamily = ["alt", "ctrl", "shift", "win"].includes(fam);
  const idx = mouseModRecorderTokens.findIndex(t => {
    if (isStdFamily) return getModifierFamily(t) === fam;
    return normalizeModToken(t) === norm;
  });
  if (idx >= 0) {
    const existing = mouseModRecorderTokens[idx];
    if (isStdFamily && !isSideSpecificModifier(existing) && isSideSpecificModifier(norm)) {
      mouseModRecorderTokens[idx] = display;
    }
    return;
  }
  mouseModRecorderTokens.push(display);
}

function isWindowMouseModifierKey(keyName) {
  if (isIgnoredRecorderKey(keyName)) return false;
  if (isStandardModifierKey(keyName) || isLockKey(keyName)) return true;
  return normalizeModToken(keyName) === normalizeModToken(getPrimaryModifier());
}

function shouldHoldAsModifier(keyName) {
  if (isStandardModifierKey(keyName) || isLockKey(keyName)) return true;
  const primary = getPrimaryModifier();
  return !isStandardModifierKey(primary) && !isLockKey(primary)
    && normalizeModToken(keyName) === normalizeModToken(primary);
}

function isDuplicateRecorderEvent(e, eventType, keyName) {
  if (!keyName) return false;
  const now = Date.now();
  const canonical = normalizeModToken(keyName);
  const id = `${eventType}:${canonical}`;
  const source = (e && e.fromHost) ? "host" : "dom";
  const prev = recorderDedup.get(id);
  if (prev && prev.source !== source && (now - prev.time) <= RECORDER_DEDUP_MS) {
    return true;
  }
  recorderDedup.set(id, { time: now, source: source });
  if (recorderDedup.size > 64) {
    for (const [key, entry] of recorderDedup.entries()) {
      if (now - entry.time > 1000) recorderDedup.delete(key);
    }
  }
  return false;
}

function updateHostPressedFromMessage(msg, eventName) {
  const rawKey = String(msg.key || "");
  const rawCode = String(msg.code || "");
  const probe = normalizeWebKeyToAhk({ key: rawKey, code: rawCode });
  if (isStandardModifierKey(probe)) {
    const norm = normalizeModToken(probe);
    if (eventName === "keydown") hostPressedTokens.add(norm);
    else hostPressedTokens.delete(norm);
  }
  const lowKey = rawKey.toLowerCase();
  if (lowKey === "altgraph" || lowKey === "altgr" || (probe === "RAlt" && lowKey === "altgraph")) {
    hostAltGraphActive = eventName === "keydown";
  }
}

function handleHostKeyEvent(msg) {
  if (!msg) return;
  const eventName = msg.event === "keyup" ? "keyup" : (msg.event === "keydown" ? "keydown" : "");
  if (!eventName) return;
  updateHostPressedFromMessage(msg, eventName);
  const hostFamilies = new Set();
  hostPressedTokens.forEach(t => hostFamilies.add(getModifierFamily(t)));
  const ev = {
    key: msg.key !== undefined && msg.key !== null ? String(msg.key) : "",
    code: msg.code !== undefined && msg.code !== null ? String(msg.code) : "",
    ctrlKey: hostFamilies.has("ctrl"),
    altKey: hostFamilies.has("alt"),
    shiftKey: hostFamilies.has("shift"),
    metaKey: hostFamilies.has("win"),
    repeat: false,
    fromHost: true,
    vk: msg.vk,
    preventDefault() {},
    stopPropagation() {},
    getModifierState(type) {
      return String(type).toLowerCase() === "altgraph" ? hostAltGraphActive : false;
    }
  };
  if (eventName === "keydown") handleRecorderKeyDown(ev);
  else handleRecorderKeyUp(ev);
}

function handleRecorderKeyDown(e) {
  if (!recordingTarget || !e) return;
  if (typeof e.preventDefault === "function") e.preventDefault();
  if (typeof e.stopPropagation === "function") e.stopPropagation();
  if (e.repeat) return;

  const keyName = normalizeWebKeyToAhk(e);
  if (!keyName) return;
  if (isDuplicateRecorderEvent(e, "keydown", keyName)) return;

  const actionKey = recordingTarget.actionKey;
  const rawKey = String(e.key || "").toLowerCase();
  const keyNorm = normalizeModToken(keyName);
  // Right Alt is reported as RAlt by the WebView2 host, while Windows also
  // synthesizes Ctrl for AltGr. Treat RAlt like AltGraph so that synthetic Ctrl
  // is never recorded as a separate modifier.
  if (rawKey === "altgraph" || rawKey === "altgr" || keyNorm === "ralt") {
    altGraphKeys.add(String(e.code || "AltGraph"));
    altGraphKeys.add("AltRight");
    altGraphKeys.add("AltGraph");
    if (actionKey !== "__PRIMARY_MODIFIER__") {
      recorderHeldTokens = recorderHeldTokens.filter(t => getModifierFamily(t) !== "ctrl");
      heldCustomModifier = recorderHeldTokens[0] || "";
    }
  }

  if (keyName === "Escape") {
    if (actionKey === "__PRIMARY_MODIFIER__" || actionKey === "layer_peeker") {
      cancelRecording();
      return;
    }
    const flags = getEffectiveEventFlags(e);
    const hasModifiers = flags.ctrlKey || flags.altKey || flags.shiftKey || flags.metaKey || recorderHeldTokens.length > 0;
    if (!hasModifiers) {
      cancelRecording();
      return;
    }
    if (actionKey === "window_mouse_modifier") return;
  }

  if (actionKey === "__PRIMARY_MODIFIER__") {
    if (isIgnoredRecorderKey(keyName)) return;
    const normKey = normalizeModToken(keyName);
    if (rawKey === "altgraph" || rawKey === "altgr" || normKey === "ralt") {
      cancelPendingPrimaryCtrl();
      applyPrimaryModifier("RAlt");
      return;
    }
    if (keyName === "Ctrl" || keyName === "LCtrl") {
      cancelPendingPrimaryCtrl();
      pendingPrimaryCtrl = keyName;
      pendingPrimaryCtrlTimer = setTimeout(() => {
        pendingPrimaryCtrlTimer = null;
        const commit = pendingPrimaryCtrl;
        pendingPrimaryCtrl = "";
        if (commit && recordingTarget && recordingTarget.actionKey === "__PRIMARY_MODIFIER__") {
          applyPrimaryModifier(commit);
        }
      }, 60);
      return;
    }
    cancelPendingPrimaryCtrl();
    applyPrimaryModifier(keyName);
    return;
  }

  if (actionKey === "window_mouse_modifier") {
    if (!isWindowMouseModifierKey(keyName)) return;
    const normKey = normalizeModToken(keyName);
    if (normKey === "ralt" || isAltGraphEvent(e)) {
      mouseModRecorderTokens = mouseModRecorderTokens.filter(t => {
        const norm = normalizeModToken(t);
        return norm !== "ctrl" && norm !== "lctrl" && norm !== "alt";
      });
      if (!mouseModRecorderTokens.some(t => normalizeModToken(t) === "ralt")) {
        mouseModRecorderTokens.push("RAlt");
      }
      mouseModAltGrSeen = true;
    } else if (!(mouseModAltGrSeen && getModifierFamily(keyName) === "ctrl")) {
      addMouseModifierToken(keyName);
    }
    const flags = getEffectiveEventFlags(e);
    if (flags.ctrlKey && !mouseModAltGrSeen) addMouseModifierToken("Ctrl");
    if (flags.altKey && !mouseModAltGrSeen) addMouseModifierToken("Alt");
    if (flags.shiftKey) addMouseModifierToken("Shift");
    if (flags.metaKey) addMouseModifierToken("Win");
    return;
  }

  if (actionKey === "layer_peeker") {
    if (isIgnoredRecorderKey(keyName)) return;
    if (isLayerModifierToken(keyName)) {
      if (normalizeModToken(keyName) === "ctrl" && (altGraphKeys.size > 0 || hostAltGraphActive)) {
        return;
      }
      addHeldToken(keyName);
      return;
    }
    const tokens = buildRecorderModifierTokens(e, keyName, false);
    tokens.push(canonicalDisplayToken(keyName));
    commitRecordedKey(tokens.join(" + "));
    return;
  }

  if (isIgnoredRecorderKey(keyName)) return;
  if (shouldHoldAsModifier(keyName)) {
    if (normalizeModToken(keyName) === "ctrl" && (altGraphKeys.size > 0 || hostAltGraphActive)) {
      return;
    }
    addHeldToken(keyName);
    return;
  }
  const tokens = buildRecorderModifierTokens(e, keyName, false);
  tokens.push(canonicalDisplayToken(keyName));
  commitRecordedKey(tokens.join(" + "));
}

function handleRecorderKeyUp(e) {
  if (!recordingTarget || !e) return;
  if (typeof e.preventDefault === "function") e.preventDefault();
  if (typeof e.stopPropagation === "function") e.stopPropagation();
  if (e.repeat) return;

  const keyName = normalizeWebKeyToAhk(e);
  if (!keyName) return;
  if (isDuplicateRecorderEvent(e, "keyup", keyName)) return;

  const rawKey = String(e.key || "").toLowerCase();
  if (rawKey === "altgraph" || rawKey === "altgr" || normalizeModToken(keyName) === "ralt") {
    altGraphKeys.delete(String(e.code || "AltGraph"));
    altGraphKeys.delete("AltRight");
    altGraphKeys.delete("AltGraph");
    hostAltGraphActive = false;
  }

  if (recordingTarget.actionKey === "layer_peeker") {
    if (isLayerModifierToken(keyName)) {
      const chord = buildPureModifierChord(recorderHeldTokens);
      const specialKey = isLockKey(keyName);
      if (chord.length >= 2 || (specialKey && chord.length >= 1)) {
        commitRecordedKey(chord.join(" + "));
        return;
      }
      removeHeldToken(keyName);
    }
    return;
  }

  if (recordingTarget.actionKey === "window_mouse_modifier") {
    if (!mouseModRecorderTokens.length) return;
    if (!isWindowMouseModifierKey(keyName)) return;
    if (mouseModAltGrSeen && (keyName === "Ctrl" || keyName === "LCtrl")) return;
    const tokens = mouseModRecorderTokens.slice();
    mouseModRecorderTokens = [];
    mouseModAltGrSeen = false;
    commitRecordedKey(tokens.join(" + "));
    return;
  }

  if (recordingTarget.actionKey === "__PRIMARY_MODIFIER__") {
    if (pendingPrimaryCtrl) {
      const normKey = normalizeModToken(keyName);
      if (normKey === "ctrl") {
        const commit = pendingPrimaryCtrl;
        cancelPendingPrimaryCtrl();
        applyPrimaryModifier(commit);
      } else if (normKey === "ralt" || isAltGraphEvent(e)) {
        cancelPendingPrimaryCtrl();
        applyPrimaryModifier("RAlt");
      }
    }
    return;
  }

  if (isStandardModifierKey(keyName) || isLockKey(keyName)
      || normalizeModToken(keyName) === normalizeModToken(getPrimaryModifier())) {
    removeHeldToken(keyName);
  }
}

function handleRecorderMouseDown(e) {
  if (!recordingTarget || !e) return;
  if (e.target && e.target.classList && e.target.classList.contains("recording-cancel")) {
    return;
  }
  if (typeof e.preventDefault === "function") e.preventDefault();
  if (typeof e.stopPropagation === "function") e.stopPropagation();

  const actionKey = recordingTarget.actionKey;
  if (actionKey === "__PRIMARY_MODIFIER__" || actionKey === "window_mouse_modifier" || actionKey === "layer_peeker") {
    return;
  }

  let btnName = "";
  if (e.button === 0) btnName = "LButton";
  else if (e.button === 1) btnName = "MButton";
  else if (e.button === 2) btnName = "RButton";
  else if (e.button === 3) btnName = "XButton1";
  else if (e.button === 4) btnName = "XButton2";
  if (!btnName) return;

  const tokens = buildRecorderModifierTokens(e, btnName, false);
  tokens.push(btnName);
  commitRecordedKey(tokens.join(" + "));
}

function handleRecorderMouseWheel(e) {
  if (!recordingTarget || !e) return;
  if (typeof e.preventDefault === "function") e.preventDefault();
  if (typeof e.stopPropagation === "function") e.stopPropagation();

  const actionKey = recordingTarget.actionKey;
  if (actionKey === "__PRIMARY_MODIFIER__" || actionKey === "window_mouse_modifier" || actionKey === "layer_peeker") {
    return;
  }

  const wheelName = (typeof e.deltaY === "number" && e.deltaY < 0) ? "WheelUp" : "WheelDown";
  const tokens = buildRecorderModifierTokens(e, wheelName, false);
  tokens.push(wheelName);
  commitRecordedKey(tokens.join(" + "));
}

window.addEventListener("blur", () => {
  if (recordingTarget) stopRecording();
});

window.addEventListener("keydown", (e) => handleRecorderKeyDown(e));
window.addEventListener("keyup", (e) => handleRecorderKeyUp(e));
window.addEventListener("mousedown", (e) => handleRecorderMouseDown(e));
window.addEventListener("wheel", (e) => handleRecorderMouseWheel(e), { passive: false });

function handleAhkMessage(msg) {
  if (typeof msg === "string") {
    try { msg = JSON.parse(msg); } catch (e) { return; }
  }
  if (!msg || typeof msg !== "object") return;

  if (msg.type === "HOST_KEY_EVENT") {
    handleHostKeyEvent(msg);
    return;
  }
  if (msg.action === "APP_INFO") {
    const versionEl = document.getElementById("app-version");
    if (versionEl) versionEl.textContent = "v" + msg.version;
  }
  if (msg.action === "THEME") {
    applyTheme(msg);
  }
  if (msg.action === "AUTOSTART_FAILED") {
    alert(t("autostartFailed"));
  }
  if (msg.action === "SETTINGS_EXPORTED") {
    if (msg.ok) alert(t("settingsExported", { path: msg.path }));
    else alert(t("settingsExportFailed"));
  }
  if (msg.action === "SETTINGS_IMPORTED") {
    alert(t("settingsImported"));
  }
  if (msg.action === "SETTINGS_IMPORT_FAILED") {
    alert(t("settingsImportFailed"));
  }
  if (msg.action === "RUNNING_APPS_LIST" && Array.isArray(msg.apps)) {
    runningAppsCache = msg.apps;
    renderRunningAppsSelect();
  }
  if (msg.action === "MONITORS_INFO" && Array.isArray(msg.monitors)) {
    monitorsInfo = msg.monitors;
    const activeMon = Number(msg.activeMonitor);
    if (Number.isFinite(activeMon) && activeMon >= 1 && monitorsInfo.some(m => Number(m.index) === activeMon)) {
      selectedOverviewMonitor = activeMon;
    } else if (!monitorsInfo.some(m => Number(m.index) === Number(selectedOverviewMonitor))) {
      const primary = monitorsInfo.find(m => m.isPrimary) || monitorsInfo[0];
      selectedOverviewMonitor = primary ? (Number(primary.index) || 1) : 1;
    }
    renderOverviewMonitorSelect();
    updateOverviewLayoutSummary();
  }
  if (msg.action === "LOAD_CONFIG" && msg.config) {
    currentConfig = normalizeConfigState(deepMerge(window.DEFAULT_CONFIG || {}, msg.config));
    if (currentConfig.language) {
      currentLang = currentConfig.language;
    }
    saveConfigToStorage();
    applyTheme(lastSystemTheme);
    setLanguage(currentLang, false);
    syncFormValues();
  }
}

if (window.chrome && window.chrome.webview) {
  window.chrome.webview.addEventListener("message", (event) => {
    handleAhkMessage(event.data);
  });
}

document.addEventListener("DOMContentLoaded", () => {
  const prefersDark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
  try {
    applyTheme({
      dark: prefersDark,
      accent: "#0078D7",
      os: document.documentElement.getAttribute("data-os") || "win11"
    });
    renderLanguageOptions();
    syncFormValues();
  } catch (err) {
    if (typeof console !== "undefined" && console.error) {
      console.error("Settings initial render failed:", err);
    }
  } finally {
    sendToAhk("SETTINGS_READY", {});
    requestRunningApps();
  }
});
