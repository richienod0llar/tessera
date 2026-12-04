import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBar!
    private var trustTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBar()
        WindowManager.shared.onChange = { [weak self] in self?.menuBar.updateIcon() }

        var shortcuts = Shortcut.all()
        for i in shortcuts.indices {
            shortcuts[i].available = Hotkeys.register(key: shortcuts[i].key, modifiers: shortcuts[i].modifiers,
                                                      action: shortcuts[i].action)
        }
        menuBar.shortcuts = shortcuts
        enableOpenAtLoginOnce()

        if AXIsProcessTrusted() {
            WindowManager.shared.start()
            Guide.showOnce(shortcuts)
            return
        }
        // TESSERA_NO_PROMPT skips the system dialog, for launching in a smoke test.
        if ProcessInfo.processInfo.environment["TESSERA_NO_PROMPT"] == nil {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        // Start as soon as access is granted; no relaunch needed.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.trustTimer = nil
            WindowManager.shared.start()
            self?.menuBar.updateIcon()
            Guide.showOnce(shortcuts)
        }
    }

    /// Open at login is on by default, set once on the first launch from /Applications,
    /// so turning it off in the menu sticks and a test build elsewhere doesn't claim the login item.
    private func enableOpenAtLoginOnce() {
        let key = "openAtLoginDefaultApplied"
        guard !UserDefaults.standard.bool(forKey: key), Bundle.main.bundlePath.hasPrefix("/Applications/"),
              ProcessInfo.processInfo.environment["TESSERA_NO_PROMPT"] == nil else { return }
        UserDefaults.standard.set(true, forKey: key)
        do {
            try SMAppService.mainApp.register()
        } catch {
            NSLog("Tessera: open at login failed: \(error.localizedDescription)")
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
