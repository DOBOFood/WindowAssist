#Requires AutoHotkey v2.0

class WebViewManager {
    static instances := Map()
    static sharedEnv := 0
    static sharedEnvPromise := 0
    static _sharedEnvState := 0
    static _creatingCount := 0
    static _msgQueue := []
    static _drainTimerFn := 0
    static envTimeoutMs := 15000
    static controllerTimeoutMs := 12000

    static IsCreating() => (this._creatingCount > 0)

    /**
     * Initializes or retrieves the shared WebView2 environment across all application windows.
     * Sharing a single environment prevents COM E_ABORT (0x80004004) crashes.
     */
    static GetSharedEnv() {
        if this.sharedEnv
            return this.sharedEnv

        if (this.sharedEnvPromise) {
            envPromise := this.sharedEnvPromise
            envState := (IsObject(this._sharedEnvState) && this._sharedEnvState.promise == envPromise)
                ? this._sharedEnvState
                : { promise: envPromise, timedOut: false }
        } else {
            userDataDir := A_Temp "\WindowAssist_WebView2"
            if !DirExist(userDataDir)
                DirCreate(userDataDir)

            envPromise := WebView2.CreateEnvironmentAsync(, userDataDir)
            envState := { promise: envPromise, timedOut: false }
            this.sharedEnvPromise := envPromise
            this._sharedEnvState := envState
            ; Populate sharedEnv only if this attempt was not invalidated by timeout/failure,
            ; and swallow late rejections so Promise does not raise unhandledRejection.
            OnEnvLate(resolvedEnv) {
                if (!envState.timedOut && !this.sharedEnv && IsObject(resolvedEnv))
                    this.sharedEnv := resolvedEnv
            }
            envPromise.then(OnEnvLate, (*) => 0)
        }

        try {
            env := envPromise.await(this.envTimeoutMs)
        } catch as err {
            if (err is TimeoutError)
                envState.timedOut := true
            if (this.sharedEnvPromise == envPromise) {
                this.sharedEnvPromise := 0
                this._sharedEnvState := 0
                this.sharedEnv := 0
            }
            throw err
        }

        if (this.sharedEnvPromise == envPromise) {
            this.sharedEnvPromise := 0
            this._sharedEnvState := 0
        }
        if (envState.timedOut)
            throw TimeoutError()
        if !IsObject(env) {
            if (!this.sharedEnv)
                this.sharedEnv := 0
            throw Error("CreateEnvironmentAsync returned non-object")
        }
        this.sharedEnv := env
        return this.sharedEnv
    }

    /**
     * Creates and attaches a WebView2 controller to a designated window.
     * @param guiHwnd Parent window handle.
     * @param htmlPath Path to target HTML document.
     * @param onMessageCallback Callback invoked when a JSON message is received from WebView2.
     * @param isSettings Whether this is the interactive settings window.
     * @param silent When true, log errors without showing a modal MsgBox.
     * @returns {Object|Integer} Controller instance wrapper or 0 on failure.
     */
    static Create(guiHwnd, htmlPath, onMessageCallback, isSettings := false, silent := false) {
        if !FileExist(htmlPath) {
            ErrorLogger.Record("WebViewManager.Create missing file: " htmlPath)
            try ErrorLogger.Write("[" FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "] WebViewManager.Create missing file (hwnd=" guiHwnd ", path=" htmlPath ")`n")
            if (!silent)
                MsgBox("File not found:`n" htmlPath, "WindowAssist Error", 0x10)
            return 0
        }

        uri := "file:///" . StrReplace(StrReplace(htmlPath, "\", "/"), " ", "%20")
        
        userDataDir := A_Temp "\WindowAssist_WebView2"
        if !DirExist(userDataDir)
            DirCreate(userDataDir)

        wvc := 0
        this._creatingCount += 1
        try {
            try {
                env := this.GetSharedEnv()
            } catch as envErr {
                ErrorLogger.Record("WebViewManager.GetSharedEnv failed: " envErr.Message)
                throw envErr
            }
            if !IsObject(env)
                throw Error("Shared WebView2 environment is unavailable")

            ctrlPromise := env.CreateCoreWebView2ControllerAsync(guiHwnd)
            ; Close late controllers if this call timed out before WebView2 replied,
            ; so orphaned WebView2 instances cannot accumulate inside the shared runtime.
            ; Remember timeout state on an object so the nested closure updates it cleanly.
            lateState := { timedOut: false }
            ctrlPromise.then(OnLateController, (*) => 0)
            OnLateController(lateWvc) {
                if (lateState.timedOut && IsObject(lateWvc)) {
                    try lateWvc.Close()
                }
            }
            try {
                wvc := ctrlPromise.await(this.controllerTimeoutMs)
            } catch as awaitErr {
                lateState.timedOut := true
                if (awaitErr is TimeoutError && this.instances.Count == 0)
                    this.sharedEnv := 0
                throw awaitErr
            }
            if !IsObject(wvc) {
                ErrorLogger.Record("WebViewManager.Create returned non-object (hwnd=" guiHwnd ")")
                return 0
            }

            wvc.Fill()
            wvc.IsVisible := true

            ; Set background to transparent (0x00000000) for custom glass / alpha styling
            try wvc.DefaultBackgroundColor := 0x00000000

            wv := wvc.CoreWebView2

            try {
                settings := wv.Settings
                settings.AreDefaultContextMenusEnabled := false
                settings.AreDevToolsEnabled := true
                settings.IsZoomControlEnabled := false
                if (isSettings) {
                    try settings.AreBrowserAcceleratorKeysEnabled := false
                }
            }

            webMsgToken := wv.add_WebMessageReceived((wvObj, args) => this._HandleWebMessage(args, onMessageCallback))
            accelToken := 0
            if (isSettings) {
                try accelToken := wvc.add_AcceleratorKeyPressed((sender, args) => this._HandleAcceleratorKeyPressed(guiHwnd, args))
            }
            wv.Navigate(uri)
            
            instance := {
                wvc: wvc,
                wv: wv,
                hwnd: guiHwnd,
                isSettings: !!isSettings,
                webMsgToken: webMsgToken,
                accelToken: accelToken
            }
            this.instances[guiHwnd] := instance
            return instance
        } catch as err {
            if IsObject(wvc) {
                try wvc.Close()
            }
            if (this.instances.Has(guiHwnd))
                this.instances.Delete(guiHwnd)
            ErrorLogger.Record("WebViewManager.Create failed (hwnd=" guiHwnd "): " err.Message)
            try ErrorLogger.Write("[" FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") "] WebViewManager.Create failed (hwnd=" guiHwnd ", path=" htmlPath "): " Type(err) " - " err.Message "`n")
            if (!silent) {
                msg := InStr(err.Message, "0x80070002")
                    ? "Microsoft Edge WebView2 Runtime is not installed.`nPlease install the Evergreen Bootstrapper from Microsoft."
                    : ("Failed to initialize WebView2:`n" err.Message)
                MsgBox(msg, "WindowAssist Error", 0x10)
            }
            return 0
        } finally {
            this._creatingCount := Max(0, this._creatingCount - 1)
        }
    }

    static _MapHostKey(vk, isExtended, scanCode, evName := "") {
        switch vk {
            case 0x12, 0xA4, 0xA5: ; VK_MENU, VK_LMENU, VK_RMENU
                if (vk == 0xA5)
                    isRight := true
                else if (vk == 0xA4)
                    isRight := false
                else if (isExtended)
                    isRight := true
                else if (evName == "keydown" && GetKeyState("RAlt", "P") && !GetKeyState("LAlt", "P"))
                    isRight := true
                else
                    isRight := false
                return Map("key", isRight ? "RAlt" : "LAlt", "code", isRight ? "AltRight" : "AltLeft", "forceHandle", true)
            case 0x79: ; VK_F10
                return Map("key", "F10", "code", "F10", "forceHandle", true)
            case 0x5B: ; VK_LWIN
                return Map("key", "LWin", "code", "MetaLeft", "forceHandle", true)
            case 0x5C: ; VK_RWIN
                return Map("key", "RWin", "code", "MetaRight", "forceHandle", true)
            case 0x90: ; VK_NUMLOCK
                return Map("key", "NumLock", "code", "NumLock", "forceHandle", true)
            case 0x14: ; VK_CAPITAL
                return Map("key", "CapsLock", "code", "CapsLock", "forceHandle", false)
            case 0x91: ; VK_SCROLL
                return Map("key", "ScrollLock", "code", "ScrollLock", "forceHandle", false)
            case 0x1B: ; VK_ESCAPE
                return Map("key", "Escape", "code", "Escape", "forceHandle", false)
            case 0x11, 0xA2, 0xA3: ; VK_CONTROL, VK_LCONTROL, VK_RCONTROL
                isRight := (vk == 0xA3) || (vk == 0x11 && isExtended)
                return Map("key", isRight ? "RCtrl" : "Ctrl", "code", isRight ? "ControlRight" : "ControlLeft", "forceHandle", false)
            case 0x10, 0xA0, 0xA1: ; VK_SHIFT, VK_LSHIFT, VK_RSHIFT
                isRight := (vk == 0xA1) || (vk == 0x10 && scanCode == 0x36)
                return Map("key", isRight ? "RShift" : "Shift", "code", isRight ? "ShiftRight" : "ShiftLeft", "forceHandle", false)
        }
        return 0
    }

    static _HandleAcceleratorKeyPressed(guiHwnd, args) {
        try {
            isRec := false
            try isRec := !!HotkeyManager.isRecording
            if (!isRec)
                return

            kind := args.KeyEventKind
            if (kind == 0 || kind == 2)
                evName := "keydown"
            else if (kind == 1 || kind == 3)
                evName := "keyup"
            else
                return

            vk := args.VirtualKey
            phys := args.PhysicalKeyStatus
            isExtended := !!phys.IsExtendedKey
            scanCode := phys.ScanCode
            wasKeyDown := !!phys.WasKeyDown

            mapped := this._MapHostKey(vk, isExtended, scanCode, evName)
            if !(mapped is Map)
                return

            if (mapped["forceHandle"])
                try args.Handled := true

            ; Suppress OS auto-repeat events while still swallowing system menu / Win keys above
            if (evName == "keydown" && wasKeyDown)
                return

            if (!this.instances.Has(guiHwnd))
                return
            inst := this.instances[guiHwnd]
            this.Send(inst, Map(
                "type", "HOST_KEY_EVENT",
                "event", evName,
                "key", mapped["key"],
                "code", mapped["code"],
                "vk", Integer(vk)
            ))
        }
    }

    static Send(instance, payloadObj) {
        if (!instance || !instance.HasOwnProp("wv") || !instance.wv)
            return
        try {
            jsonStr := JSON.Dump(payloadObj)
            instance.wv.PostWebMessageAsJson(jsonStr)
        }
    }

    static _HandleWebMessage(args, callback) {
        try {
            rawJson := ""
            try rawJson := args.WebMessageAsJson
            if (rawJson == "")
                try rawJson := args.TryGetWebMessageAsString()
            
            if (rawJson != "") {
                data := JSON.Load(rawJson)
                ; Handle nested serialized JSON string payloads
                if (data is String) {
                    try data := JSON.Load(data)
                }
                if (data is Map) {
                    this._msgQueue.Push({ cb: callback, data: data })
                    if (!this._drainTimerFn)
                        this._drainTimerFn := ObjBindMethod(this, "_DrainMsgQueue")
                    SetTimer(this._drainTimerFn, -1)
                }
            }
        }
    }

    static _DrainMsgQueue() {
        while (this._msgQueue.Length > 0) {
            item := this._msgQueue.RemoveAt(1)
            try {
                cb := item.cb
                cb(item.data)
            }
        }
    }

    static Resize(instance, w, h) {
        if (!instance || !instance.HasOwnProp("wvc") || !instance.wvc)
            return
        try {
            instance.wvc.Fill()
        }
    }

    static Destroy(guiHwnd) {
        if this.instances.Has(guiHwnd) {
            inst := this.instances[guiHwnd]
            if (inst.HasOwnProp("accelToken") && inst.accelToken && inst.HasOwnProp("wvc") && inst.wvc) {
                try inst.wvc.remove_AcceleratorKeyPressed(inst.accelToken)
                inst.accelToken := 0
            }
            if (inst.HasOwnProp("webMsgToken") && inst.webMsgToken && inst.HasOwnProp("wv") && inst.wv) {
                try inst.wv.remove_WebMessageReceived(inst.webMsgToken)
                inst.webMsgToken := 0
            }
            try inst.wvc.Close()
            this.instances.Delete(guiHwnd)
        }
    }
}
