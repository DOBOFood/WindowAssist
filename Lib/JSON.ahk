#Requires AutoHotkey v2.0

class JSON {
    static Load(jsonStr) {
        if (jsonStr == "")
            return Map()
        if (Ord(SubStr(jsonStr, 1, 1)) == 0xFEFF)
            jsonStr := SubStr(jsonStr, 2)
        if (Trim(jsonStr) == "")
            return Map()

        try {
            doc := ComObject("htmlfile")
            doc.write("<meta http-equiv='X-UA-Compatible' content='IE=edge'>")
            win := doc.parentWindow
            return this._ParseJS(win.JSON.parse(jsonStr), win)
        } catch {
            return Map()
        }
    }

    static _EscapeString(str) {
        s := String(str)
        s := StrReplace(s, "\", "\\")
        s := StrReplace(s, '"', '\"')
        s := StrReplace(s, "`b", "\b")
        s := StrReplace(s, "`f", "\f")
        s := StrReplace(s, "`n", "\n")
        s := StrReplace(s, "`r", "\r")
        s := StrReplace(s, "`t", "\t")
        if RegExMatch(s, "[\x00-\x1F]") {
            out := ""
            Loop Parse, s {
                code := Ord(A_LoopField)
                out .= (code < 0x20) ? Format("\u{:04x}", code) : A_LoopField
            }
            return out
        }
        return s
    }
    
    static Dump(obj, indent := "") {
        if IsObject(obj) {
            if obj is Array {
                res := "["
                for idx, val in obj {
                    res .= (idx > 1 ? ", " : "") . this.Dump(val, indent)
                }
                return res . "]"
            } else if obj is Map {
                res := "{"
                i := 0
                for k, v in obj {
                    i++
                    res .= (i > 1 ? ", " : "") . '"' . this._EscapeString(k) . '": ' . this.Dump(v, indent)
                }
                return res . "}"
            }
        } else if IsNumber(obj) {
            return String(obj)
        } else {
            return '"' . this._EscapeString(obj) . '"'
        }
        return '""'
    }

    static _ParseJS(jsObj, win := 0) {
        if !IsObject(jsObj)
            return jsObj

        if !win {
            doc := ComObject("htmlfile")
            doc.write("<meta http-equiv='X-UA-Compatible' content='IE=edge'>")
            win := doc.parentWindow
        }

        isArr := false
        try isArr := !!win.Array.isArray(jsObj)
        if (isArr) {
            arr := []
            len := jsObj.length
            Loop len {
                arr.Push(this._ParseJS(jsObj.%A_Index - 1%, win))
            }
            return arr
        }

        m := Map()
        try {
            keys := win.Object.keys(jsObj)
            Loop keys.length {
                k := keys.%A_Index - 1%
                m[k] := this._ParseJS(jsObj.%k%, win)
            }
        }
        return m
    }
}
