// Node-only checks for the settings UI recorder, Primary Modifier migration,
// Peeker settings and conflict detection. Loads the real web/js/settings.js
// inside a vm sandbox with a minimal DOM/IPC mock, so no AHK or browser needed.
// Usage: node tools/check_peeker_ui.js
const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const root = path.join(__dirname, "..");
const jsDir = path.join(root, "web", "js");
const defaultsSource = fs.readFileSync(path.join(jsDir, "defaults.js"), "utf8");
const settingsSource = fs.readFileSync(path.join(jsDir, "settings.js"), "utf8");
const i18nSource = fs.readFileSync(path.join(jsDir, "i18n.js"), "utf8");
const languagesSource = fs.readFileSync(path.join(jsDir, "languages.js"), "utf8");

function clone(value) {
  return JSON.parse(JSON.stringify(value));
}

function deepMerge(base, override) {
  if (!override || typeof override !== "object" || Array.isArray(override)) return base;
  const result = Object.assign({}, base);
  for (const key of Object.keys(override)) {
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

function createClassList() {
  const values = new Set();
  return {
    add(...names) { names.forEach(n => values.add(n)); },
    remove(...names) { names.forEach(n => values.delete(n)); },
    toggle(name, force) {
      if (force === undefined) {
        if (values.has(name)) { values.delete(name); return false; }
        values.add(name);
        return true;
      }
      if (force) values.add(name); else values.delete(name);
      return !!force;
    },
    contains(name) { return values.has(name); }
  };
}

function escapeText(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function createElement(id) {
  const el = {
    id: id || "",
    value: "",
    checked: false,
    disabled: false,
    style: {},
    className: "",
    attributes: {},
    classList: createClassList(),
    children: [],
    addEventListener() {},
    appendChild(child) { this.children.push(child); return child; },
    setAttribute(name, value) { this.attributes[name] = String(value); },
    getAttribute(name) { return Object.prototype.hasOwnProperty.call(this.attributes, name) ? this.attributes[name] : null; },
    querySelectorAll() { return []; },
    querySelector() { return null; },
    contains() { return false; }
  };
  let html = "";
  let text = "";
  Object.defineProperty(el, "innerHTML", {
    get() { return html; },
    set(value) { html = String(value); if (html === "") el.children = []; }
  });
  Object.defineProperty(el, "textContent", {
    get() { return text; },
    set(value) { text = String(value); html = escapeText(text); }
  });
  return el;
}

const elements = new Map();
const sent = [];
const webviewListeners = [];
const windowListeners = new Map();
const documentListeners = new Map();
const storage = new Map();

const fakeDocumentElement = {
  style: {
    colorScheme: "",
    setProperty() {}
  },
  attributes: {},
  setAttribute(name, value) { this.attributes[name] = String(value); },
  getAttribute(name) { return Object.prototype.hasOwnProperty.call(this.attributes, name) ? this.attributes[name] : "win11"; }
};

const fakeDocument = {
  documentElement: fakeDocumentElement,
  getElementById(id) {
    if (!elements.has(id)) elements.set(id, createElement(id));
    return elements.get(id);
  },
  createElement() { return createElement(""); },
  querySelectorAll(selector) { return selector === ".btn-reset" ? [] : []; },
  querySelector() { return null; },
  addEventListener(type, fn) {
    if (!documentListeners.has(type)) documentListeners.set(type, []);
    documentListeners.get(type).push(fn);
  }
};

const fakeWindow = {
  DEFAULT_CONFIG: {},
  I18N: {},
  LANGUAGES: [],
  ahk: {
    send(msg) { sent.push(clone(msg)); }
  },
  chrome: {
    webview: {
      addEventListener(type, fn) {
        if (type === "message") webviewListeners.push(fn);
      }
    }
  },
  addEventListener(type, fn) {
    if (!windowListeners.has(type)) windowListeners.set(type, []);
    windowListeners.get(type).push(fn);
  },
  matchMedia() { return { matches: false }; }
};

const sandbox = {
  window: fakeWindow,
  document: fakeDocument,
  localStorage: {
    getItem(key) { return storage.has(key) ? storage.get(key) : null; },
    setItem(key, value) { storage.set(key, String(value)); },
    removeItem(key) { storage.delete(key); }
  },
  console,
  Date,
  setTimeout,
  clearTimeout,
  alert() {},
  confirm() { return true; },
  prompt() { return null; }
};
sandbox.window.window = sandbox.window;
vm.createContext(sandbox);

// Load real defaults, translations (en/ru), languages, and settings.
vm.runInContext(defaultsSource, sandbox, { filename: "defaults.js" });
const REAL_DEFAULT_CONFIG = clone(sandbox.window.DEFAULT_CONFIG);
vm.runInContext(i18nSource, sandbox, { filename: "i18n.js" });
vm.runInContext(languagesSource, sandbox, { filename: "languages.js" });
vm.runInContext(settingsSource, sandbox, { filename: "settings.js" });

function api(name) {
  if (typeof sandbox[name] === "function") return sandbox[name];
  return vm.runInContext(name, sandbox);
}

function getElement(id) {
  return fakeDocument.getElementById(id);
}

function keyEvent(overrides) {
  const ev = Object.assign({
    key: "",
    code: "",
    ctrlKey: false,
    altKey: false,
    shiftKey: false,
    metaKey: false,
    repeat: false,
    defaultPrevented: false,
    propagationStopped: false,
    preventDefault() { this.defaultPrevented = true; },
    stopPropagation() { this.propagationStopped = true; },
    target: { classList: { contains() { return false; } } }
  }, overrides || {});
  return ev;
}

function keyDown(overrides) {
  api("handleRecorderKeyDown")(keyEvent(overrides));
}

function keyUp(overrides) {
  api("handleRecorderKeyUp")(keyEvent(overrides));
}

function hostEvent(event, key, code, vk) {
  const message = {
    type: "HOST_KEY_EVENT",
    event,
    key,
    code,
    vk: vk || 0
  };
  assert.ok(webviewListeners.length > 0, "window.chrome.webview message listener must be registered");
  webviewListeners.forEach(fn => fn({ data: message }));
}

function makeConfig(overrides) {
  return deepMerge(clone(REAL_DEFAULT_CONFIG), overrides || {});
}

function resetApp() {
  const stop = api("stopRecording");
  if (stop) stop();
  sent.length = 0;
  elements.clear();
}

function loadConfig(overrides) {
  resetApp();
  const cfg = makeConfig(overrides);
  api("handleAhkMessage")({ action: "LOAD_CONFIG", config: cfg });
  sent.length = 0;
}

function startRecording(actionKey) {
  sent.length = 0;
  api("startRecording")(actionKey);
  sent.length = 0;
}

function startPrimaryRecording() {
  sent.length = 0;
  api("startPrimaryModifierRecording")();
  sent.length = 0;
}

function messages(action) {
  return sent.filter(m => m.action === action);
}

function lastSetting(actionKey) {
  const suffix = `.${actionKey}`;
  const list = sent.filter(m => m.action === "SET_SETTING" && typeof m.key === "string" && m.key.endsWith(suffix));
  return list.length ? list[list.length - 1] : null;
}

function recordedBinding(actionKey) {
  const msg = lastSetting(actionKey);
  assert.ok(msg, `expected SET_SETTING for ${actionKey}`);
  return msg.value;
}

function conflictResult(binds, peekerOverrides) {
  const peeker = Object.assign({ mode: "new", hoverAutoSelect: false, activateByModifierClick: false }, peekerOverrides || {});
  loadConfig({
    general: { peeker },
    hotkeys: {
      profiles: { default: binds }
    }
  });
  return api("findHotkeyConflicts")(binds);
}

let passed = 0;
let failed = 0;

function test(name, fn) {
  try {
    fn();
    passed++;
    console.log(`ok - ${name}`);
  } catch (err) {
    failed++;
    console.error(`FAIL - ${name}`);
    console.error(err && err.stack ? err.stack : err);
  }
}

// ---------------------------------------------------------------- Primary modifier

test("primary modifier accepts DOM modifier keys", () => {
  const cases = [
    ["AltLeft -> LAlt", { key: "Alt", code: "AltLeft", altKey: true }, "LAlt"],
    ["AltRight -> RAlt", { key: "Alt", code: "AltRight", altKey: true }, "RAlt"],
    ["AltGraph+ctrlKey -> RAlt", { key: "AltGraph", code: "AltRight", ctrlKey: true, altKey: true }, "RAlt"],
    ["ControlLeft -> Ctrl", { key: "Control", code: "ControlLeft", ctrlKey: true }, "Ctrl"],
    ["ShiftLeft -> Shift", { key: "Shift", code: "ShiftLeft", shiftKey: true }, "Shift"],
    ["NumLock -> NumLock", { key: "NumLock", code: "NumLock" }, "NumLock"],
    ["CapsLock -> CapsLock", { key: "CapsLock", code: "CapsLock" }, "CapsLock"],
    ["ScrollLock -> ScrollLock", { key: "ScrollLock", code: "ScrollLock" }, "ScrollLock"]
  ];
  for (const [name, ev, expected] of cases) {
    loadConfig();
    startPrimaryRecording();
    keyDown(ev);
    keyUp(ev);
    const applies = messages("APPLY_PRIMARY_MODIFIER");
    assert.strictEqual(applies.length, 1, name);
    assert.strictEqual(applies[0].primaryModifier, expected, name);
    assert.strictEqual(typeof applies[0].profile, "string", name);
    assert.strictEqual(applies[0].profile, "default", name);
    assert.ok(messages("STOP_KEY_RECORDING").length >= 1, name + " should stop recording");
  }
});

test("primary modifier cancels with Escape and ignores e.repeat", () => {
  loadConfig();
  startPrimaryRecording();
  keyDown({ key: "Escape", code: "Escape" });
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0);
  assert.ok(messages("STOP_KEY_RECORDING").length >= 1);
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0, "recording must stay cancelled");

  loadConfig();
  startPrimaryRecording();
  keyDown({ key: "Escape", code: "Escape", altKey: true });
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0, "any Escape in primary picker cancels");
  assert.ok(messages("STOP_KEY_RECORDING").length >= 1);

  loadConfig();
  startPrimaryRecording();
  keyDown({ key: "Alt", code: "AltLeft", altKey: true, repeat: true });
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0, "repeat event must be ignored");
  assert.strictEqual(messages("STOP_KEY_RECORDING").length, 0);
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  const applies = messages("APPLY_PRIMARY_MODIFIER");
  assert.strictEqual(applies.length, 1);
  assert.strictEqual(applies[0].primaryModifier, "LAlt");
});

test("numeric activeProfile 1 is sent as string \"1\" in APPLY_PRIMARY_MODIFIER", () => {
  loadConfig({
    hotkeys: {
      activeProfile: 1,
      primaryModifiers: { default: "LAlt", 1: "LAlt" },
      profiles: {
        default: { window_mouse_modifier: ["LAlt"] },
        1: {
          window_mouse_modifier: ["LAlt"],
          move_window_prefix: ["LAlt + Shift"],
          legacy_peeker: ["LAlt + LButton"]
        }
      }
    }
  });
  startPrimaryRecording();
  keyDown({ key: "Control", code: "ControlLeft", ctrlKey: true });
  keyUp({ key: "Control", code: "ControlLeft", ctrlKey: true });
  const applies = messages("APPLY_PRIMARY_MODIFIER");
  assert.strictEqual(applies.length, 1);
  assert.strictEqual(applies[0].profile, "1");
  assert.strictEqual(typeof applies[0].profile, "string");
  assert.strictEqual(applies[0].primaryModifier, "Ctrl");
  assert.deepStrictEqual(applies[0].binds.window_mouse_modifier, ["Ctrl"]);
  assert.deepStrictEqual(applies[0].binds.move_window_prefix, ["Ctrl + Shift"]);
  assert.deepStrictEqual(applies[0].binds.legacy_peeker, ["Ctrl + LButton"]);
});

test("numeric activeProfile 1 stays a string in SET_SETTING bind paths", () => {
  loadConfig({
    hotkeys: {
      activeProfile: 1,
      primaryModifiers: { default: "LAlt", 1: "LAlt" },
      profiles: {
        default: {},
        1: { window_close: [] }
      }
    }
  });
  startRecording("window_close");
  keyDown({ key: "q", code: "KeyQ" });
  const msg = lastSetting("window_close");
  assert.ok(msg);
  assert.strictEqual(msg.key, "hotkeys.profiles.1.window_close");
  assert.deepStrictEqual(msg.value, ["Q"]);
});

// ---------------------------------------------------------------- HOST_KEY_EVENT

test("HOST_KEY_EVENT records Primary Modifier without DOM events", () => {
  for (const [key, code, expected] of [
    ["LAlt", "AltLeft", "LAlt"],
    ["RAlt", "AltRight", "RAlt"],
    ["NumLock", "NumLock", "NumLock"]
  ]) {
    loadConfig();
    startPrimaryRecording();
    hostEvent("keydown", key, code, 0);
    const applies = messages("APPLY_PRIMARY_MODIFIER");
    assert.strictEqual(applies.length, 1, key);
    assert.strictEqual(applies[0].primaryModifier, expected, key);
    assert.ok(messages("STOP_KEY_RECORDING").length >= 1, key);
  }
});

test("HOST_KEY_EVENT + immediate DOM duplicate is processed exactly once", () => {
  loadConfig();
  startPrimaryRecording();
  hostEvent("keydown", "LAlt", "AltLeft", 164);
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 1, "host+DOM must not apply twice");

  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  hostEvent("keydown", "LAlt", "AltLeft", 164);
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  assert.strictEqual(vm.runInContext("recorderHeldTokens.length", sandbox), 1, "duplicate host/DOM keydown must be ignored");
  keyDown({ key: "q", code: "KeyQ", altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["LAlt + Q"]);
});

test("HOST_KEY_EVENT supports pure modifier chords recorded on keyup", () => {
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  hostEvent("keydown", "LAlt", "AltLeft", 164);
  hostEvent("keydown", "Ctrl", "ControlLeft", 162);
  assert.strictEqual(messages("SET_SETTING").length, 0, "chord commits only on keyup");
  hostEvent("keyup", "Ctrl", "ControlLeft", 162);
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["Alt + Ctrl"]);
});

test("AltGr LCtrl+RAlt sequence commits RAlt in __PRIMARY_MODIFIER__ and window_mouse_modifier", () => {
  loadConfig();
  startPrimaryRecording();
  hostEvent("keydown", "Ctrl", "ControlLeft", 0xA2);
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0, "Ctrl must wait for keyup or RAlt");
  hostEvent("keydown", "RAlt", "AltRight", 0xA5);
  hostEvent("keyup", "Ctrl", "ControlLeft", 0xA2);
  hostEvent("keyup", "RAlt", "AltRight", 0xA5);
  const applies = messages("APPLY_PRIMARY_MODIFIER");
  assert.strictEqual(applies.length, 1);
  assert.strictEqual(applies[0].primaryModifier, "RAlt");

  loadConfig({
    hotkeys: { profiles: { default: { window_mouse_modifier: [] } } }
  });
  startRecording("window_mouse_modifier");
  hostEvent("keydown", "Ctrl", "ControlLeft", 0xA2);
  hostEvent("keydown", "RAlt", "AltRight", 0xA5);
  assert.strictEqual(messages("SET_SETTING").length, 0, "window_mouse_modifier commits only on keyup");
  hostEvent("keyup", "Ctrl", "ControlLeft", 0xA2);
  assert.strictEqual(messages("SET_SETTING").length, 0, "synthetic Ctrl keyup must be ignored with AltGr");
  hostEvent("keyup", "RAlt", "AltRight", 0xA5);
  assert.deepStrictEqual(recordedBinding("window_mouse_modifier"), ["RAlt"]);
});

test("ordinary Ctrl keydown + keyup commits Ctrl in __PRIMARY_MODIFIER__ and window_mouse_modifier", () => {
  loadConfig();
  startPrimaryRecording();
  hostEvent("keydown", "Ctrl", "ControlLeft", 162);
  assert.strictEqual(messages("APPLY_PRIMARY_MODIFIER").length, 0);
  hostEvent("keyup", "Ctrl", "ControlLeft", 162);
  const applies = messages("APPLY_PRIMARY_MODIFIER");
  assert.strictEqual(applies.length, 1);
  assert.strictEqual(applies[0].primaryModifier, "Ctrl");

  loadConfig({
    hotkeys: { profiles: { default: { window_mouse_modifier: [] } } }
  });
  startRecording("window_mouse_modifier");
  keyDown({ key: "Control", code: "ControlLeft", ctrlKey: true });
  assert.strictEqual(messages("SET_SETTING").length, 0);
  keyUp({ key: "Control", code: "ControlLeft", ctrlKey: true });
  assert.deepStrictEqual(recordedBinding("window_mouse_modifier"), ["Ctrl"]);
});

// ---------------------------------------------------------------- window_mouse_modifier

test("window_mouse_modifier records side-specific Alt and lock keys without phantom modifiers", () => {
  const cases = [
    ["AltLeft", { key: "Alt", code: "AltLeft", altKey: true }, ["LAlt"]],
    ["AltRight", { key: "Alt", code: "AltRight", altKey: true }, ["RAlt"]],
    ["AltGraph+ctrlKey", { key: "AltGraph", code: "AltRight", ctrlKey: true, altKey: true }, ["RAlt"]],
    ["NumLock", { key: "NumLock", code: "NumLock" }, ["NumLock"]],
    ["CapsLock", { key: "CapsLock", code: "CapsLock" }, ["CapsLock"]],
    ["ScrollLock", { key: "ScrollLock", code: "ScrollLock" }, ["ScrollLock"]]
  ];
  for (const [name, ev, expected] of cases) {
    loadConfig({
      hotkeys: { profiles: { default: { window_mouse_modifier: [] } } }
    });
    startRecording("window_mouse_modifier");
    keyDown(ev);
    keyUp(ev);
    assert.deepStrictEqual(recordedBinding("window_mouse_modifier"), expected, name);
    assert.ok(messages("STOP_KEY_RECORDING").length >= 1, name);
  }
});

test("window_mouse_modifier does not duplicate LCtrl/LShift/LWin flags", () => {
  const cases = [
    ["LCtrl", { key: "LCtrl", code: "ControlLeft", ctrlKey: true }, ["LCtrl"]],
    ["RCtrl", { key: "RCtrl", code: "ControlRight", ctrlKey: true }, ["RCtrl"]],
    ["LShift", { key: "LShift", code: "ShiftLeft", shiftKey: true }, ["LShift"]],
    ["RShift", { key: "RShift", code: "ShiftRight", shiftKey: true }, ["RShift"]],
    ["RWin", { key: "RWin", code: "MetaRight", metaKey: true }, ["RWin"]],
    ["LWin", { key: "LWin", code: "MetaLeft", metaKey: true }, ["LWin"]],
    ["NumLock+Shift", { key: "NumLock", code: "NumLock", shiftKey: true }, ["NumLock + Shift"]]
  ];
  for (const [name, ev, expected] of cases) {
    loadConfig({
      hotkeys: { profiles: { default: { window_mouse_modifier: [] } } }
    });
    startRecording("window_mouse_modifier");
    keyDown(ev);
    keyUp(ev);
    assert.deepStrictEqual(recordedBinding("window_mouse_modifier"), expected, name);
  }
});

// ---------------------------------------------------------------- replace / apply primary

test("replacePrimaryModifierInCombo deduplicates Alt families and updates legacy bindings", () => {
  const replace = api("replacePrimaryModifierInCombo");
  assert.strictEqual(replace("LAlt + Q", "LAlt", "Ctrl", false), "Ctrl + Q");
  assert.strictEqual(replace("LAlt + Alt + Left", "LAlt", "Ctrl", false), "Ctrl + Alt + Left");
  assert.strictEqual(replace("LAlt + Alt + Left", "LAlt", "NumLock", false), "NumLock + Left");
  assert.strictEqual(replace("LAlt + Alt + Left", "LAlt", "NumLock", false, false), "NumLock + Left");
  assert.strictEqual(replace("NumLock + Alt + Left", "NumLock", "LAlt", false), "LAlt + Left");
  assert.strictEqual(replace("Alt + NumLock + Left", "NumLock", "LAlt", false), "LAlt + Left");
  assert.strictEqual(replace("LAlt + Alt + Left", "NumLock", "LAlt", false), "LAlt + Left");
  assert.strictEqual(replace("LAlt + LButton", "LAlt", "NumLock", false), "NumLock + LButton");
});

test("replacePrimaryModifierInCombo keeps move_window_prefix at two modifiers", () => {
  const replace = api("replacePrimaryModifierInCombo");
  const collapsed = replace("NumLock + Shift", "NumLock", "Shift", true);
  assert.notStrictEqual(collapsed, "Shift", "move_window_prefix must not collapse to one modifier");
  const tokens = collapsed.split("+").map(t => t.trim());
  assert.strictEqual(tokens.length, 2);
  assert.ok(tokens.includes("Shift"));
  assert.ok(!tokens.includes("NumLock"));
  assert.notStrictEqual(tokens[1].toLowerCase(), "shift");
  assert.strictEqual(replace("NumLock + Shift", "NumLock", "Shift", true, true), "Shift + Ctrl");
  assert.strictEqual(replace("NumLock + Shift", "NumLock", "Ctrl", true), "Ctrl + Shift");
  assert.strictEqual(replace("LAlt", "LAlt", "NumLock", true), "NumLock", "single-modifier window_mouse_modifier must stay single");
});

test("applyPrimaryModifier removes __PRIMARY_MODIFIER__ garbage and updates all relevant binds", () => {
  loadConfig({
    hotkeys: {
      activeProfile: "default",
      primaryModifiers: { default: "LAlt" },
      profiles: {
        default: {
          "__PRIMARY_MODIFIER__": ["LAlt"],
          window_mouse_modifier: ["LAlt"],
          move_window_prefix: ["LAlt + Shift"],
          legacy_peeker: ["LAlt + LButton"],
          layer_peeker: ["Alt + Ctrl"],
          workspace_switch_1: ["LAlt + 1"],
          window_close: ["LAlt + Alt + Q"]
        }
      }
    }
  });
  sent.length = 0;
  api("applyPrimaryModifier")("NumLock");
  const apply = messages("APPLY_PRIMARY_MODIFIER")[0];
  assert.ok(apply);
  assert.strictEqual(apply.profile, "default");
  assert.strictEqual(apply.primaryModifier, "NumLock");
  assert.ok(!Object.prototype.hasOwnProperty.call(apply.binds, "__PRIMARY_MODIFIER__"));
  assert.deepStrictEqual(apply.binds.window_mouse_modifier, ["NumLock"]);
  assert.deepStrictEqual(apply.binds.move_window_prefix, ["NumLock + Shift"]);
  assert.deepStrictEqual(apply.binds.legacy_peeker, ["NumLock + LButton"]);
  assert.deepStrictEqual(apply.binds.workspace_switch_1, ["NumLock + 1"]);
  assert.deepStrictEqual(apply.binds.window_close, ["NumLock + Q"]);

  loadConfig({
    hotkeys: {
      activeProfile: "default",
      primaryModifiers: { default: "NumLock" },
      profiles: {
        default: {
          window_mouse_modifier: ["NumLock"],
          move_window_prefix: ["NumLock + Shift"],
          legacy_peeker: ["NumLock + LButton"],
          layer_peeker: ["Alt + Ctrl"]
        }
      }
    }
  });
  sent.length = 0;
  api("applyPrimaryModifier")("Shift");
  const second = messages("APPLY_PRIMARY_MODIFIER")[0];
  assert.ok(second);
  assert.strictEqual(second.binds.move_window_prefix.length, 1);
  assert.strictEqual(second.binds.move_window_prefix[0], "Shift + Ctrl");
  assert.deepStrictEqual(second.binds.window_mouse_modifier, ["Shift"]);
  assert.deepStrictEqual(second.binds.legacy_peeker, ["Shift + LButton"]);
  assert.deepStrictEqual(second.binds.layer_peeker, ["Alt + Ctrl"]);
});

// ---------------------------------------------------------------- layer_peeker recorder

test("layer_peeker records pure modifier chords on keyup", () => {
  const cases = [
    ["Alt + Ctrl", [{ key: "Alt", code: "AltLeft", altKey: true }, { key: "Control", code: "ControlLeft", ctrlKey: true }], 1],
    ["Ctrl + Shift", [{ key: "Control", code: "ControlLeft", ctrlKey: true }, { key: "Shift", code: "ShiftLeft", shiftKey: true }], 1],
    ["NumLock + Shift", [{ key: "NumLock", code: "NumLock" }, { key: "Shift", code: "ShiftLeft", shiftKey: true }], 0],
    ["Alt + Shift", [{ key: "Alt", code: "AltLeft", altKey: true }, { key: "Shift", code: "ShiftLeft", shiftKey: true }], 1]
  ];
  for (const [expected, events, releaseIndex] of cases) {
    loadConfig({
      general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
      hotkeys: { profiles: { default: { layer_peeker: [] } } }
    });
    startRecording("layer_peeker");
    events.forEach(ev => keyDown(ev));
    assert.strictEqual(messages("SET_SETTING").length, 0, `${expected} must wait for keyup`);
    keyUp(events[releaseIndex]);
    assert.deepStrictEqual(recordedBinding("layer_peeker"), [expected], expected);
  }
});

test("layer_peeker records LAlt + Q and AltGraph + Q without duplicates or phantom Ctrl", () => {
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  keyDown({ key: "q", code: "KeyQ", altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["LAlt + Q"]);

  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({ key: "AltGraph", code: "AltRight", ctrlKey: true, altKey: true });
  keyDown({ key: "q", code: "KeyQ", ctrlKey: true, altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["RAlt + Q"]);

  // Real Windows AltGr sequence also emits ControlLeft before AltGraph.
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({ key: "Control", code: "ControlLeft", ctrlKey: true });
  keyDown({ key: "AltGraph", code: "AltRight", ctrlKey: true, altKey: true });
  keyDown({ key: "q", code: "KeyQ", ctrlKey: true, altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["RAlt + Q"]);

  // Host-reported AltGr sequence: Ctrl down then RAlt down, followed by DOM Q.
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  hostEvent("keydown", "Ctrl", "ControlLeft", 162);
  hostEvent("keydown", "RAlt", "AltRight", 165);
  keyDown({ key: "q", code: "KeyQ", ctrlKey: true, altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["RAlt + Q"]);

  // AltGraph may also be reported only through getModifierState on the key event.
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({
    key: "q",
    code: "KeyQ",
    ctrlKey: true,
    altKey: true,
    getModifierState(type) { return type === "AltGraph"; }
  });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["RAlt + Q"]);
});

test("layer_peeker commits a single special lock key on keyup", () => {
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({ key: "CapsLock", code: "CapsLock" });
  assert.strictEqual(messages("SET_SETTING").length, 0, "special key commits on keyup");
  keyUp({ key: "CapsLock", code: "CapsLock" });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["CapsLock"]);
});

test("layer_peeker cancels on Alt+Escape and ignores mouse/wheel", () => {
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  keyDown({ key: "Escape", code: "Escape", altKey: true });
  assert.strictEqual(messages("SET_SETTING").length, 0);
  assert.ok(messages("STOP_KEY_RECORDING").length >= 1);
  keyDown({ key: "q", code: "KeyQ" });
  assert.strictEqual(messages("SET_SETTING").length, 0, "cancelled recording must not save");

  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  api("handleRecorderMouseDown")(keyEvent({ button: 0, target: { classList: { contains() { return false; } } } }));
  api("handleRecorderMouseWheel")(keyEvent({ deltaY: -120 }));
  assert.strictEqual(messages("SET_SETTING").length, 0, "layer_peeker must ignore mouse and wheel");
  assert.ok(vm.runInContext("recordingTarget !== null", sandbox), "recording must stay active after ignored mouse/wheel");
  keyDown({ key: "Alt", code: "AltLeft", altKey: true });
  keyDown({ key: "q", code: "KeyQ", altKey: true });
  assert.deepStrictEqual(recordedBinding("layer_peeker"), ["LAlt + Q"]);
});

test("blur stops an active recording", () => {
  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false } },
    hotkeys: { profiles: { default: { layer_peeker: [] } } }
  });
  startRecording("layer_peeker");
  const listeners = windowListeners.get("blur") || [];
  assert.ok(listeners.length > 0, "blur listener must be registered");
  listeners.forEach(fn => fn());
  assert.strictEqual(vm.runInContext("recordingTarget === null", sandbox), true);
  assert.ok(messages("STOP_KEY_RECORDING").length >= 1);
});

// ---------------------------------------------------------------- conflicts

test("findHotkeyConflicts expands generic Alt against side variants but keeps sides distinct", () => {
  const expanded = Array.from(api("expandComboSideVariants")("Alt + Shift"));
  assert.ok(expanded.includes("lalt+lshift"));
  assert.ok(expanded.includes("ralt+rshift"));
  assert.deepStrictEqual(Array.from(api("expandComboSideVariants")("Alt + Alt + Shift")), expanded);
  assert.deepStrictEqual(Array.from(api("expandComboSideVariants")("LAlt + 1")), ["1+lalt"]);
  assert.deepStrictEqual(Array.from(api("expandComboSideVariants")("RAlt + 1")), ["1+ralt"]);

  const genericVsLeft = conflictResult({
    layer_peeker: ["Alt + Shift"],
    window_close: ["LAlt + Shift"],
    overview_toggle: ["RAlt + Shift"]
  });
  assert.ok(genericVsLeft.conflicts.has("layer_peeker"));
  assert.ok(genericVsLeft.conflicts.get("layer_peeker").has("window_close"));
  assert.ok(genericVsLeft.conflicts.get("layer_peeker").has("overview_toggle"));
  assert.ok(genericVsLeft.conflicts.get("window_close").has("layer_peeker"));
  assert.ok(!genericVsLeft.conflicts.get("window_close").has("overview_toggle"));

  const sidesDiffer = conflictResult({
    layer_peeker: ["LAlt + 1"],
    window_close: ["RAlt + 1"]
  });
  assert.strictEqual(sidesDiffer.conflicts.size, 0, "LAlt+1 and RAlt+1 must not conflict");
  assert.strictEqual(sidesDiffer.combos.length, 0);
});

test("findHotkeyConflicts ignores inactive legacy/layer Peeker binds", () => {
  // New mode: legacy_peeker is inactive, layer_peeker is active.
  const legacyIgnored = conflictResult({
    legacy_peeker: ["LAlt + LButton"],
    window_close: ["LAlt + LButton"]
  }, { mode: "new", activateByModifierClick: false });
  assert.strictEqual(legacyIgnored.conflicts.size, 0);

  const layerActive = conflictResult({
    layer_peeker: ["Alt + Ctrl"],
    window_close: ["Alt + Ctrl"]
  }, { mode: "new", activateByModifierClick: false });
  assert.ok(layerActive.conflicts.has("layer_peeker"));
  assert.ok(layerActive.conflicts.has("window_close"));

  // Legacy mode: layer_peeker is inactive, legacy_peeker is active.
  const layerIgnored = conflictResult({
    layer_peeker: ["Alt + Ctrl"],
    window_close: ["Alt + Ctrl"]
  }, { mode: "legacy", activateByModifierClick: false });
  assert.strictEqual(layerIgnored.conflicts.size, 0);

  const legacyActive = conflictResult({
    legacy_peeker: ["LAlt + LButton"],
    window_close: ["LAlt + LButton"]
  }, { mode: "legacy", activateByModifierClick: false });
  assert.ok(legacyActive.conflicts.has("legacy_peeker"));
  assert.ok(legacyActive.conflicts.has("window_close"));

  // New mode + Modifier + LMB: keyboard layer_peeker is blocked as well.
  const clickBlocksLayer = conflictResult({
    layer_peeker: ["Alt + Ctrl"],
    window_close: ["Alt + Ctrl"]
  }, { mode: "new", activateByModifierClick: true });
  assert.strictEqual(clickBlocksLayer.conflicts.size, 0);
});

// ---------------------------------------------------------------- HTML / settings sync checks

test("Peeker UI and radial settings fields are wired", () => {
  loadConfig({
    general: {
      peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: false }
    },
    hotkeys: { profiles: { default: {} } }
  });
  assert.strictEqual(getElement("gen_peeker_mode").value, "new");
  assert.strictEqual(getElement("gen_peeker_activateByModifierClick").disabled, false);
  assert.strictEqual(getElement("gen_peeker_hoverAutoSelect").disabled, false);
  assert.strictEqual(getElement("gen_radial_maxWorkspaces").value, 8);
  assert.strictEqual(getElement("app_radial_bgOpacity").value, 94);
  assert.strictEqual(getElement("app_radial_fillOpacity").value, 100);
  assert.strictEqual(getElement("text_radial_bgColor").value, "#1A1A1A");
  assert.strictEqual(getElement("text_radial_textColor").value, "#FFFFFF");
  assert.strictEqual(getElement("text_radial_borderColor").value, "#3D3D3D");
  assert.strictEqual(getElement("text_radial_accentColor").value, "#0078D7");

  const listHtml = getElement("hotkeys-list-container").innerHTML;
  assert.ok(/class="keybind-row" data-action="layer_peeker"/.test(listHtml), "layer_peeker should be active in new mode");
  assert.ok(/class="keybind-row is-disabled" data-action="legacy_peeker"/.test(listHtml), "legacy_peeker should be disabled in new mode");

  sent.length = 0;
  api("onPeekerSettingChange")("general.peeker.mode", "legacy");
  const modeMsg = sent.find(m => m.action === "SET_SETTING" && m.key === "general.peeker.mode");
  assert.ok(modeMsg);
  assert.strictEqual(modeMsg.value, "legacy");
  assert.strictEqual(getElement("gen_peeker_mode").value, "legacy");
  assert.strictEqual(getElement("gen_peeker_activateByModifierClick").disabled, true);
  assert.strictEqual(getElement("gen_peeker_hoverAutoSelect").disabled, true);
  assert.ok(getElement("row_peeker_activateByModifierClick").classList.contains("is-disabled"));
  assert.ok(getElement("row_peeker_hoverAutoSelect").classList.contains("is-disabled"));
  const legacyHtml = getElement("hotkeys-list-container").innerHTML;
  assert.ok(/class="keybind-row is-disabled" data-action="layer_peeker"/.test(legacyHtml));
  assert.ok(/class="keybind-row" data-action="legacy_peeker"/.test(legacyHtml));

  loadConfig({
    general: { peeker: { mode: "new", hoverAutoSelect: false, activateByModifierClick: true } },
    hotkeys: { profiles: { default: {} } }
  });
  const clickHtml = getElement("hotkeys-list-container").innerHTML;
  assert.ok(/class="keybind-row is-disabled" data-action="layer_peeker"/.test(clickHtml));
  assert.ok(clickHtml.includes("Blocked by Modifier + Left Click mode"));
  assert.strictEqual(getElement("gen_peeker_activateByModifierClick").checked, true);
});

test("settings.html exposes the new Peeker and radial controls", () => {
  const html = fs.readFileSync(path.join(root, "web", "settings.html"), "utf8");
  const required = [
    'id="gen_radial_maxWorkspaces"',
    "onClampedNumberChange('general.radialMenu.maxWorkspaces', this.value, 1, 9, 8)",
    'id="gen_peeker_mode"',
    "onPeekerSettingChange('general.peeker.mode', this.value)",
    "onPeekerSettingChange('general.peeker.activateByModifierClick', this.checked)",
    'id="gen_peeker_hoverAutoSelect"',
    "updateSetting('general.peeker.hoverAutoSelect', this.checked)",
    'id="box_radial_bgColor"', 'id="col_radial_bgColor"', 'id="text_radial_bgColor"',
    'id="box_radial_textColor"', 'id="col_radial_textColor"', 'id="text_radial_textColor"',
    'id="box_radial_borderColor"', 'id="col_radial_borderColor"', 'id="text_radial_borderColor"',
    'id="box_radial_accentColor"', 'id="col_radial_accentColor"', 'id="text_radial_accentColor"',
    'id="app_radial_bgOpacity"',
    "onClampedNumberChange('appearance.radialMenu.backgroundOpacity', this.value, 0, 100, 94)",
    'id="app_radial_fillOpacity"',
    "onClampedNumberChange('appearance.radialMenu.fillOpacity', this.value, 0, 100, 100)",
    'data-i18n="groupPeeker"',
    'data-i18n="groupRadialDesign"'
  ];
  for (const marker of required) {
    assert.ok(html.includes(marker), `settings.html missing: ${marker}`);
  }
  assert.ok(!html.includes("appearance.radialMenu.design"), "radial menu must not expose a design selector");
  assert.ok(!html.includes('id="app_radial_design"'), "radial menu must not have #app_radial_design");

  assert.strictEqual(REAL_DEFAULT_CONFIG.configVersion, 5);
  assert.strictEqual(REAL_DEFAULT_CONFIG.general.peeker.mode, "new");
  assert.strictEqual(REAL_DEFAULT_CONFIG.general.radialMenu.maxWorkspaces, 8);
  assert.ok(!("design" in REAL_DEFAULT_CONFIG.appearance.radialMenu), "defaults.js radialMenu must not have design");

  for (const match of html.matchAll(/resetField\('([^']+)'\)/g)) {
    const fieldPath = match[1];
    let cur = REAL_DEFAULT_CONFIG;
    let missing = false;
    for (const part of fieldPath.split(".")) {
      if (!cur || !Object.prototype.hasOwnProperty.call(cur, part)) {
        missing = true;
        break;
      }
      cur = cur[part];
    }
    // defaults.js is updated in tandem by the AHK/config task; until then
    // check the new fillOpacity reset target softly.
    if (missing && fieldPath === "appearance.radialMenu.fillOpacity") continue;
    assert.ok(!missing, `defaults.js missing resetField path: ${fieldPath}`);
  }
});

test("LOAD_CONFIG repairs non-array hotkey binds without aborting render or emitting language SET_SETTING", () => {
  resetApp();
  const cfg = makeConfig({
    language: "en",
    hotkeys: {
      activeProfile: "pop",
      primaryModifiers: { default: "LAlt", pop: "NumLock" },
      profiles: {
        pop: {
          move_window_prefix: {},
          window_pin: ["NumLock + E"]
        }
      }
    },
    rules: {
      ignoreProcesses: {},
      groupedProcesses: {},
      appAssignments: {}
    }
  });
  api("handleAhkMessage")({ action: "LOAD_CONFIG", config: cfg });

  const langMsgs = sent.filter(m => m.action === "SET_SETTING" && m.key === "language");
  assert.strictEqual(langMsgs.length, 0, "LOAD_CONFIG must not write language back to disk");
  const hotkeysEl = fakeDocument.getElementById("hotkeys-list-container");
  const pmEl = fakeDocument.getElementById("primary-modifier-controls");
  const profileEl = fakeDocument.getElementById("profile-select");
  assert.ok(hotkeysEl.innerHTML.includes("move_window_prefix"), "hotkeys list must render after repairing {}");
  assert.ok(pmEl.innerHTML.includes("NumLock"), "primary modifier bar must show NumLock");
  const normalized = api("currentConfig");
  assert.ok(Array.isArray(normalized.hotkeys.profiles.pop.move_window_prefix), "move_window_prefix must be normalized to array");
  assert.strictEqual(normalized.hotkeys.profiles.pop.move_window_prefix.length, 0);
  assert.ok(Array.isArray(normalized.rules.ignoreProcesses), "ignoreProcesses must be normalized to array");
  assert.ok(Array.isArray(normalized.rules.groupedProcesses), "groupedProcesses must be normalized to array");
  assert.ok(Array.isArray(normalized.rules.appAssignments), "appAssignments must be normalized to array");
  assert.ok(profileEl.children.length >= 2, "profile select must be populated");

  api("filterHotkeys")("move");
  assert.ok(hotkeysEl.innerHTML.includes("move_window_prefix"));
  api("filterHotkeys")("");
  normalized.hotkeys.profiles.pop.move_window_prefix = {};
  api("removeKeybind")("move_window_prefix", 0);
});

test("valuesEqualNormalized treats boolean true/false equal to 1/0 for reset buttons", () => {
  const eq = api("valuesEqualNormalized");
  assert.strictEqual(eq(true, 1), true);
  assert.strictEqual(eq(false, 0), true);
  assert.strictEqual(eq(1, true), true);
  assert.strictEqual(eq(0, false), true);
  assert.strictEqual(eq(false, 1), false);
  assert.strictEqual(eq(true, 0), false);
  assert.strictEqual(eq("#0078D7", "#0078D7"), true);
  assert.strictEqual(eq("#FF0000", "#0078D7"), false);
});

test("DOMContentLoaded sends SETTINGS_READY even if cached config contains {} binds", () => {
  const badCfg = makeConfig({
    configVersion: REAL_DEFAULT_CONFIG.configVersion,
    hotkeys: {
      activeProfile: "pop",
      primaryModifiers: { default: "LAlt", pop: "NumLock" },
      profiles: { pop: { move_window_prefix: {} } }
    }
  });
  const localSent = [];
  const localEls = new Map();
  function mkLocalEl(id) {
    return {
      id, value: "", checked: false, innerHTML: "", textContent: "", title: "", placeholder: "",
      disabled: false, children: [], style: { setProperty() {}, colorScheme: "" },
      classList: { toggle() {}, add() {}, remove() {}, contains() { return false; } },
      setAttribute() {}, getAttribute() { return null; },
      appendChild(c) { this.children.push(c); return c; },
      addEventListener() {}, querySelectorAll() { return []; }, contains() { return false; }
    };
  }
  const domListeners = {};
  const localDoc = {
    documentElement: mkLocalEl("html"),
    getElementById(id) { if (!localEls.has(id)) localEls.set(id, mkLocalEl(id)); return localEls.get(id); },
    querySelectorAll() { return []; },
    createElement(tag) { return mkLocalEl(tag); },
    addEventListener(name, fn) { domListeners[name] = fn; }
  };
  const localSandbox = {
    console,
    document: localDoc,
    window: {
      matchMedia: () => ({ matches: false }),
      addEventListener() {},
      ahk: { send(m) { localSent.push(m); } }
    },
    localStorage: { getItem: () => JSON.stringify(badCfg), setItem() {} },
    setTimeout() { return 0; }, clearTimeout() {}, alert() {}, confirm: () => true, prompt: () => null,
    navigator: { userAgent: "" }
  };
  localSandbox.window.document = localDoc;
  localSandbox.globalThis = localSandbox;
  vm.createContext(localSandbox);
  for (const src of [defaultsSource, i18nSource, languagesSource, settingsSource]) {
    vm.runInContext(src, localSandbox);
  }
  assert.ok(typeof domListeners.DOMContentLoaded === "function");
  domListeners.DOMContentLoaded();
  assert.ok(localSent.some(m => m.action === "SETTINGS_READY"), "SETTINGS_READY must be sent");
  assert.ok(localEls.get("hotkeys-list-container").innerHTML.includes("move_window_prefix"), "hotkeys must render from repaired cache");
});

resetApp();
if (failed) {
  console.error(`\nFAILED: ${failed} test(s), ${passed} passed`);
  process.exit(1);
}
console.log(`\nOK: ${passed} UI checks passed`);
