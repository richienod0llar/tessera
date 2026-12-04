import AppKit
import SwiftUI

/// Shortcut cheat sheet: shown once, the first time tiling starts, and from the menu.
enum Guide {
    private static var window: NSWindow?
    private static let shownKey = "guideShown"

    static func showOnce(_ shortcuts: [Shortcut]) {
        guard !UserDefaults.standard.bool(forKey: shownKey),
              ProcessInfo.processInfo.environment["TESSERA_NO_PROMPT"] == nil else { return }
        UserDefaults.standard.set(true, forKey: shownKey)
        show(shortcuts)
    }

    static func show(_ shortcuts: [Shortcut]) {
        if window == nil {
            let host = NSHostingController(rootView: GuideView(shortcuts: shortcuts) { Guide.window?.close() })
            let w = NSWindow(contentViewController: host)
            w.title = "Tessera Shortcuts"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            window = w
        }
        window?.center()
        NSApp.activate()   // menu bar app: bring the window in front of the current app
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct GuideView: View {
    let shortcuts: [Shortcut]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Tessera").font(.title.bold())
                Text("Your windows now tile automatically. Change the layout and window count from the menu bar icon, or with these shortcuts.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 36) {
                column(shortcuts.prefix(half))
                column(shortcuts.dropFirst(half))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("With the mouse: drop a window onto another to swap them, or drag a window's edge to resize.")
                Text("⌃ Control   ⌥ Option   ⇧ Shift   ⌘ Command").foregroundStyle(.secondary)
            }
            .font(.callout)
            HStack {
                Text("Open this again from the menu bar: Shortcut guide…").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Got it", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 680)
    }

    private var half: Int { (shortcuts.count + 1) / 2 }

    private func column(_ items: ArraySlice<Shortcut>) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(Array(items), id: \.keys) { s in
                GridRow {
                    Text(s.keys)
                        .font(.system(.body, design: .monospaced).weight(.medium))
                        .gridColumnAlignment(.trailing)
                    Text(s.available ? s.title : "\(s.title) (in use by another app)")
                        .foregroundStyle(s.available ? .primary : .secondary)
                }
            }
        }
    }
}
