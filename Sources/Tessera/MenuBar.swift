import AppKit
import ServiceManagement
import TesseraCore

private final class ActionItem: NSMenuItem {
    private var handler: (() -> Void)?

    convenience init(_ title: String, checked: Bool = false, _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.handler = handler
        target = self
        state = checked ? .on : .off
    }

    @objc private func fire() { handler?() }
}

final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let settings = Settings.shared
    private let wm = WindowManager.shared
    var shortcuts: [Shortcut] = []

    override init() {
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        updateIcon()
    }

    func updateIcon() {
        let active = AXIsProcessTrusted() && settings.config.enabled
        let name = active ? "rectangle.split.2x2.fill" : "rectangle.split.2x2"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Tessera")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func label(_ text: String) {
            let entry = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            entry.isEnabled = false
            menu.addItem(entry)
        }

        guard AXIsProcessTrusted() else {
            label("Needs Accessibility access")
            menu.addItem(ActionItem("Open Accessibility Settings…") {
                let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                NSWorkspace.shared.open(URL(string: url)!)
            })
            menu.addItem(.separator())
            menu.addItem(ActionItem("Quit Tessera") { NSApp.terminate(nil) })
            return
        }

        let enabled = settings.config.enabled
        let n = wm.tiledCount
        label(enabled ? "Tiling \(n) window\(n == 1 ? "" : "s")" : "Tiling is off")
        menu.addItem(ActionItem("Automatic tiling", checked: enabled) { [wm] in wm.toggleEnabled() })
        menu.addItem(ActionItem("Retile now") { [wm] in wm.refresh() })

        if let screen = ScreenInfo.underPointer {
            menu.addItem(.separator())
            label("Layout on \(screen.name)")
            for layout in Layout.allCases {
                menu.addItem(ActionItem(layout.title, checked: settings.layout(for: screen.uuid) == layout) { [wm] in
                    wm.setLayout(layout, on: screen)
                })
            }
            label("Windows on \(screen.name)")
            for count in 1...LayoutEngine.maxTiles {
                menu.addItem(ActionItem("\(count)", checked: settings.count(for: screen.uuid) == count) { [wm] in
                    wm.setCount(count, on: screen)
                })
            }
        }

        menu.addItem(.separator())
        let gaps = NSMenu()
        for gap in [0.0, 4, 8, 12, 16, 24] {
            gaps.addItem(ActionItem("\(Int(gap)) pt", checked: settings.config.gap == gap) { [wm] in wm.setGap(gap) })
        }
        let gapItem = NSMenuItem(title: "Space between windows", action: nil, keyEquivalent: "")
        gapItem.submenu = gaps
        menu.addItem(gapItem)
        menu.addItem(ActionItem("Animate windows", checked: settings.animate) { [wm] in wm.toggleAnimate() })

        if let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let tiled = !settings.config.excluded.contains(bundle)
            menu.addItem(ActionItem("Tile \(app.localizedName ?? bundle)", checked: tiled) { [wm] in
                wm.toggleExcluded(bundle)
            })
        }

        let keys = NSMenu()
        for shortcut in shortcuts {
            let entry = NSMenuItem(title: "\(shortcut.keys)   \(shortcut.title)"
                                   + (shortcut.available ? "" : "  (in use by another app)"),
                                   action: nil, keyEquivalent: "")
            entry.isEnabled = false
            keys.addItem(entry)
        }
        let keysItem = NSMenuItem(title: "Shortcuts", action: nil, keyEquivalent: "")
        keysItem.submenu = keys
        menu.addItem(keysItem)
        menu.addItem(ActionItem("Shortcut guide…") { [shortcuts] in Guide.show(shortcuts) })

        menu.addItem(.separator())
        let login = SMAppService.mainApp
        menu.addItem(ActionItem("Open at login", checked: login.status == .enabled) {
            do {
                if login.status == .enabled { try login.unregister() } else { try login.register() }
            } catch {
                NSLog("Tessera: open at login failed: \(error.localizedDescription)")
            }
        })
        menu.addItem(ActionItem("Quit Tessera") { NSApp.terminate(nil) })
    }
}
