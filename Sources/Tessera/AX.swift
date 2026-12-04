import AppKit
import ApplicationServices

// Private but long-stable API used by every macOS window manager: maps an
// accessibility window element to its CGWindowID, which gives windows a stable identity.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

extension AXUIElement {
    private func raw(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    func string(_ name: String) -> String? { raw(name) as? String }
    func bool(_ name: String) -> Bool? { raw(name) as? Bool }
    func elements(_ name: String) -> [AXUIElement] { (raw(name) as? [AXUIElement]) ?? [] }

    func element(_ name: String) -> AXUIElement? {
        guard let value = raw(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func isSettable(_ name: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(self, name as CFString, &settable) == .success && settable.boolValue
    }

    var windowID: CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(self, &id) == .success && id != 0 ? id : nil
    }

    /// Window frame in global top-left coordinates.
    var frame: CGRect? {
        guard let p = raw(kAXPositionAttribute), let s = raw(kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    func setBool(_ name: String, _ value: Bool) {
        _ = AXUIElementSetAttributeValue(self, name as CFString, value ? kCFBooleanTrue : kCFBooleanFalse)
    }

    /// `quick` skips the repeated resize, for the in-between steps of an animation.
    func setFrame(_ rect: CGRect, quick: Bool = false) {
        var origin = rect.origin, size = rect.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return }
        if quick {
            _ = AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, p)
            _ = AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, s)
            return
        }
        // Size, position, size: the first resize can be clipped by the screen the
        // window is leaving, so it is repeated once the window is in place.
        _ = AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, s)
        _ = AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, p)
        _ = AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, s)
    }

    /// An ordinary, resizable, visible app window: the only kind that gets tiled.
    var isTileable: Bool {
        string(kAXRoleAttribute) == kAXWindowRole
            && string(kAXSubroleAttribute) == kAXStandardWindowSubrole
            && bool(kAXMinimizedAttribute) != true
            && bool("AXFullScreen") != true
            && isSettable(kAXSizeAttribute)
            && isSettable(kAXPositionAttribute)
    }

    func raise() {
        _ = AXUIElementPerformAction(self, kAXRaiseAction as CFString)
        _ = AXUIElementSetAttributeValue(self, kAXMainAttribute as CFString, kCFBooleanTrue)
    }
}

enum WindowServer {
    /// IDs of normal-layer windows. `onScreenOnly` limits it to the current Space, unhidden.
    static func windowIDs(onScreenOnly: Bool) -> Set<CGWindowID> {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.optionAll]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        var ids = Set<CGWindowID>()
        for info in list where (info[kCGWindowLayer as String] as? Int) == 0 {
            if let id = info[kCGWindowNumber as String] as? CGWindowID { ids.insert(id) }
        }
        return ids
    }
}

struct ScreenInfo {
    let uuid: String
    let name: String
    /// Whole screen, global top-left coordinates.
    let frame: CGRect
    /// Area clear of the menu bar and Dock, global top-left coordinates.
    let usable: CGRect

    static func all() -> [ScreenInfo] {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        func flip(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        }
        return NSScreen.screens.map { screen in
            var uuid = screen.localizedName
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
               let cf = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() {
                uuid = CFUUIDCreateString(nil, cf) as String
            }
            return ScreenInfo(uuid: uuid, name: screen.localizedName,
                              frame: flip(screen.frame), usable: flip(screen.visibleFrame))
        }
    }

    /// Mouse pointer in global top-left coordinates.
    static var pointer: CGPoint {
        let p = NSEvent.mouseLocation
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: p.x, y: h - p.y)
    }

    static var underPointer: ScreenInfo? {
        let all = ScreenInfo.all(), p = pointer
        return all.first { $0.frame.contains(p) } ?? all.first
    }
}
