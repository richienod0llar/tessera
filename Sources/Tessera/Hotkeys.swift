import Carbon.HIToolbox
import TesseraCore

/// Global shortcuts through Carbon hot keys: macOS reports only these combinations,
/// so nothing else that is typed ever reaches the app.
enum Hotkeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerInstalled = false

    @discardableResult
    static func register(key: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        installHandler()
        let id = UInt32(actions.count + 1)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: 0x5453_5241 /* 'TSRA' */, id: id)
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else { return false }
        actions[id] = action
        return true
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr { Hotkeys.actions[hotKeyID.id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

struct Shortcut {
    let keys: String
    let title: String
    let key: Int
    let modifiers: Int
    let action: () -> Void
    var available = true

    /// Every shortcut, in the order the menu lists them. Edit here to rebind.
    static func all() -> [Shortcut] {
        let wm = WindowManager.shared
        let base = controlKey | optionKey
        let count = base | cmdKey
        let layout = base | shiftKey

        var list = [
            Shortcut(keys: "⌃⌥←", title: "Swap left", key: kVK_LeftArrow, modifiers: base) { wm.move(.left) },
            Shortcut(keys: "⌃⌥→", title: "Swap right", key: kVK_RightArrow, modifiers: base) { wm.move(.right) },
            Shortcut(keys: "⌃⌥↑", title: "Swap up", key: kVK_UpArrow, modifiers: base) { wm.move(.up) },
            Shortcut(keys: "⌃⌥↓", title: "Swap down", key: kVK_DownArrow, modifiers: base) { wm.move(.down) },
            Shortcut(keys: "⌃⌥↩", title: "Make primary", key: kVK_Return, modifiers: base) { wm.makePrimary() },
            Shortcut(keys: "⌃⌥]", title: "Next window", key: kVK_ANSI_RightBracket, modifiers: base) { wm.focus(next: true) },
            Shortcut(keys: "⌃⌥[", title: "Previous window", key: kVK_ANSI_LeftBracket, modifiers: base) { wm.focus(next: false) },
            Shortcut(keys: "⌃⌥=", title: "Bigger", key: kVK_ANSI_Equal, modifiers: base) { wm.adjustRatio(by: 0.05) },
            Shortcut(keys: "⌃⌥-", title: "Smaller", key: kVK_ANSI_Minus, modifiers: base) { wm.adjustRatio(by: -0.05) },
            Shortcut(keys: "⌃⌥0", title: "Reset sizes", key: kVK_ANSI_0, modifiers: base) { wm.resetRatio() },
            Shortcut(keys: "⌃⌥F", title: "Float / tile", key: kVK_ANSI_F, modifiers: base) { wm.toggleFloat() },
            Shortcut(keys: "⌃⌥Z", title: "Focus mode", key: kVK_ANSI_Z, modifiers: base) { wm.toggleZoom() },
            Shortcut(keys: "⌃⌥R", title: "Retile", key: kVK_ANSI_R, modifiers: base) { wm.refresh() },
            Shortcut(keys: "⌃⌥T", title: "Tiling on / off", key: kVK_ANSI_T, modifiers: base) { wm.toggleEnabled() },
        ]
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6]
        for (i, l) in Layout.allCases.enumerated() {
            list.append(Shortcut(keys: "⌃⌥⇧\(i + 1)", title: "\(l.title) layout", key: digits[i], modifiers: layout) {
                wm.setLayout(l)
            })
        }
        for n in 1...LayoutEngine.maxTiles {
            list.append(Shortcut(keys: "⌃⌥⌘\(n)", title: "\(n) window\(n == 1 ? "" : "s") on this screen",
                                 key: digits[n - 1], modifiers: count) { wm.setCount(n) })
        }
        return list
    }
}
