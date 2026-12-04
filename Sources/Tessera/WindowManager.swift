import AppKit
import ApplicationServices
import TesseraCore

enum Direction { case left, right, up, down }

struct Win {
    let id: CGWindowID
    let element: AXUIElement
    let pid: pid_t
}

/// The windows tiled on one screen, with the frame each one is given.
struct Arrangement {
    let screen: ScreenInfo
    let wins: [Win]
    let frames: [CGRect]
    /// Number of distinct tiles; windows beyond it share the last tile.
    let tiles: Int
}

final class WindowManager {
    static let shared = WindowManager()

    private let settings = Settings.shared
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    /// Tileable windows visible right now (current Space, not hidden or minimized).
    private var windows: [CGWindowID: Win] = [:]
    /// Tiling order across every Space; the first window on a screen is its primary.
    private var order: [CGWindowID] = []
    private var floating: Set<CGWindowID> = []
    private var zoomed: CGWindowID?
    /// The frame each window was last given, to tell user drags and tab switches apart.
    private var lastFrames: [CGWindowID: CGRect] = [:]

    private var observers: [pid_t: AXObserver] = [:]
    private var pending: DispatchWorkItem?
    private var dragTimer: Timer?
    private var dragged: CGWindowID?
    private var started = false
    private var animation: Timer?
    /// Apps whose AXEnhancedUserInterface was switched off for the current move, to switch back on.
    private var enhancedUI: [AXUIElement] = []
    private static let enhancedUIKey = "AXEnhancedUserInterface"
    private static let animationDuration = 0.18

    var onChange: (() -> Void)?
    var tiledCount: Int { windows.keys.filter { !floating.contains($0) }.count }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true

        let ws = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
        ]
        for name in names {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if name == NSWorkspace.didTerminateApplicationNotification,
                   let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self.detach(app.processIdentifier)
                }
                self.schedule()
                // A freshly launched app often has no window yet.
                if name == NSWorkspace.didLaunchApplicationNotification { self.schedule(after: 1.0, extra: true) }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.schedule(after: 0.5)
        }
        schedule(after: 0)
    }

    /// Coalesces bursts of events into one rescan.
    func schedule(after delay: TimeInterval = 0.1, extra: Bool = false) {
        if extra {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.schedule() }
            return
        }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func refresh() {
        guard started, AXIsProcessTrusted(), dragTimer == nil else { return }
        scan()
        if settings.config.enabled { apply() }
        onChange?()
    }

    // MARK: Observing apps

    private func attach(_ app: NSRunningApplication, attempt: Int = 0) {
        let pid = app.processIdentifier
        guard observers[pid] == nil, pid != ownPID else { return }

        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, _ in
            WindowManager.shared.handle(notification as String, element)
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let notifications = [
            kAXWindowCreatedNotification, kAXUIElementDestroyedNotification,
            kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
            kAXFocusedWindowChangedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification,
        ]
        var failed = false
        for name in notifications {
            let result = AXObserverAddNotification(observer, appElement, name as CFString, nil)
            if result != .success && result != .notificationAlreadyRegistered && result != .notificationUnsupported {
                failed = true
            }
        }
        if failed {
            // The app isn't answering yet (still launching): try again shortly.
            if attempt < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard !app.isTerminated else { return }
                    self?.attach(app, attempt: attempt + 1)
                    self?.schedule()
                }
            }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func detach(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func handle(_ notification: String, _ element: AXUIElement) {
        switch notification {
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            // Only a move with the mouse button down is the user's; the rest are our own.
            guard animation == nil, NSEvent.pressedMouseButtons & 1 == 1, settings.config.enabled,
                  let id = element.windowID, windows[id] != nil, !floating.contains(id) else { return }
            beginDrag(id)
        case kAXWindowCreatedNotification:
            schedule()
            schedule(after: 0.5, extra: true)   // some windows aren't on screen yet
        default:
            schedule()
        }
    }

    // MARK: Scanning

    private func scan() {
        let onScreen = WindowServer.windowIDs(onScreenOnly: true)
        let existing = WindowServer.windowIDs(onScreenOnly: false)
        var found: [CGWindowID: Win] = [:]

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard app.activationPolicy == .regular, !app.isHidden, !app.isTerminated, pid != ownPID else { continue }
            attach(app)
            if let bundle = app.bundleIdentifier, settings.config.excluded.contains(bundle) { continue }

            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, 0.3)   // never hang on a frozen app
            for window in appElement.elements(kAXWindowsAttribute) {
                guard let id = window.windowID, onScreen.contains(id), window.isTileable else { continue }
                AXUIElementSetMessagingTimeout(window, 0.3)
                found[id] = Win(id: id, element: window, pid: pid)
            }
        }

        // Place new windows. A new window that sits exactly where a same-app window just
        // vanished is a tab switch: it takes that window's place instead of the end.
        let vanished = windows.values.filter { found[$0.id] == nil }
        for id in found.keys.sorted() where !order.contains(id) {
            let win = found[id]!
            let frame = win.element.frame
            let predecessor = vanished.first { old in
                guard old.pid == win.pid, let was = lastFrames[old.id], let frame else { return false }
                return was.isClose(to: frame)
            }
            if let predecessor, let index = order.firstIndex(of: predecessor.id) {
                order.insert(id, at: index + 1)
                lastFrames[id] = lastFrames[predecessor.id]
            } else {
                order.append(id)
            }
        }

        order.removeAll { !existing.contains($0) }
        floating = floating.filter { existing.contains($0) }
        lastFrames = lastFrames.filter { existing.contains($0.key) }
        if let z = zoomed, found[z] == nil { zoomed = nil }
        windows = found
    }

    // MARK: Layout

    func arrangements() -> [Arrangement] {
        let screens = ScreenInfo.all()
        guard !screens.isEmpty else { return [] }
        var groups = [[Win]](repeating: [], count: screens.count)

        for id in order {
            guard let win = windows[id], !floating.contains(id) else { continue }
            let frame = win.element.frame ?? lastFrames[id] ?? screens[0].usable
            let center = CGPoint(x: frame.midX, y: frame.midY)
            let index = screens.firstIndex { $0.frame.contains(center) }
                ?? screens.indices.max { a, b in
                    screens[a].frame.intersection(frame).area < screens[b].frame.intersection(frame).area
                } ?? 0
            groups[index].append(win)
        }

        let gap = CGFloat(settings.config.gap)
        return zip(screens, groups).compactMap { screen, wins in
            guard !wins.isEmpty else { return nil }
            let tiles = min(wins.count, settings.count(for: screen.uuid))
            let slots = LayoutEngine.frames(layout: settings.layout(for: screen.uuid), count: tiles,
                                            in: screen.usable, ratio: CGFloat(settings.ratio(for: screen.uuid)),
                                            gap: gap)
            let frames = wins.indices.map { i -> CGRect in
                wins[i].id == zoomed ? screen.usable.insetBy(dx: gap, dy: gap) : slots[min(i, tiles - 1)]
            }
            return Arrangement(screen: screen, wins: wins, frames: frames, tiles: tiles)
        }
    }

    private func apply() {
        stopAnimation()
        var moves: [(element: AXUIElement, pid: pid_t, from: CGRect, to: CGRect)] = []
        for arrangement in arrangements() {
            for (win, target) in zip(arrangement.wins, arrangement.frames) {
                lastFrames[win.id] = target
                guard let current = win.element.frame else { win.element.setFrame(target); continue }
                if !current.isClose(to: target) { moves.append((win.element, win.pid, current, target)) }
            }
        }
        guard !moves.isEmpty else { return }

        // With AXEnhancedUserInterface on (VoiceOver, some apps), an app animates every frame
        // change itself: slow and jerky. Off while windows move, back on afterwards.
        for pid in Set(moves.map(\.pid)) {
            let app = AXUIElementCreateApplication(pid)
            if app.bool(Self.enhancedUIKey) == true {
                app.setBool(Self.enhancedUIKey, false)
                enhancedUI.append(app)
            }
        }

        guard settings.animate else {
            for m in moves { m.element.setFrame(m.to) }
            stopAnimation()
            return
        }
        // Progress follows the clock, so a slow app drops steps instead of slowing everything down.
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            let t = min((CACurrentMediaTime() - start) / Self.animationDuration, 1)
            let eased = 1 - pow(1 - t, 3)   // ease-out cubic
            for m in moves {
                if t < 1 { m.element.setFrame(m.from.interpolated(to: m.to, eased), quick: true) }
                else { m.element.setFrame(m.to) }
            }
            if t >= 1 { self?.stopAnimation() }
        }
        RunLoop.main.add(timer, forMode: .common)   // keep animating while a menu is open
        animation = timer
    }

    /// Cancels a running animation (windows stay where it left them) and restores app settings.
    private func stopAnimation() {
        animation?.invalidate()
        animation = nil
        for app in enhancedUI { app.setBool(Self.enhancedUIKey, true) }
        enhancedUI = []
    }

    func toggleAnimate() { settings.animate.toggle() }

    // MARK: Mouse: drag to swap, drag an edge to resize

    private func beginDrag(_ id: CGWindowID) {
        dragged = id
        guard dragTimer == nil else { return }
        pending?.cancel()
        dragTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            self?.dragTimer = nil
            self?.endDrag()
        }
    }

    private func endDrag() {
        defer { dragged = nil; refresh() }
        guard let id = dragged, let win = windows[id], let now = win.element.frame, let was = lastFrames[id],
              let arrangement = arrangements().first(where: { a in a.wins.contains { $0.id == id } }),
              let index = arrangement.wins.firstIndex(where: { $0.id == id }) else { return }

        let resized = abs(now.width - was.width) > 4 || abs(now.height - was.height) > 4
        if resized {
            resizeSplit(arrangement, index: index, from: was, to: now)
        } else if zoomed == id {
            zoomed = nil
        } else {
            // Dropped on another tile of the same screen: trade places.
            let pointer = ScreenInfo.pointer
            let slot = min(index, arrangement.tiles - 1)
            if let target = arrangement.wins.indices.first(where: {
                min($0, arrangement.tiles - 1) != slot && lastFrame(arrangement, $0).contains(pointer)
            }) {
                swapOrder(id, arrangement.wins[target].id)
            }
        }
    }

    private func lastFrame(_ arrangement: Arrangement, _ index: Int) -> CGRect {
        lastFrames[arrangement.wins[index].id] ?? arrangement.frames[index]
    }

    /// Turns a dragged edge into the screen's primary/secondary split ratio.
    private func resizeSplit(_ a: Arrangement, index: Int, from was: CGRect, to now: CGRect) {
        guard a.tiles > 1 else { return }
        let layout = settings.layout(for: a.screen.uuid)
        let horizontal = LayoutEngine.splitIsHorizontal(layout: layout, in: a.screen.usable)
        let length = horizontal ? now.width : now.height
        let before = horizontal ? was.width : was.height
        guard abs(length - before) > 4 else { return }   // dragged across the other axis

        let slot = min(index, a.tiles - 1)
        let primarySide = LayoutEngine.isPrimarySide(layout: layout, tiles: a.tiles, slot: slot)
        // Beside the primary, Columns (and Grid at 5+) share the rest between several windows.
        if !primarySide && ((layout == .columns && a.tiles > 2) || (layout == .grid && a.tiles >= 5)) { return }

        let gap = CGFloat(settings.config.gap)
        let total = (horizontal ? a.screen.usable.width : a.screen.usable.height) - gap
        guard total > 0 else { return }
        let share = (length + gap) / total
        setRatio(primarySide ? share : 1 - share, on: a.screen.uuid)
    }

    private func setRatio(_ ratio: CGFloat, on screen: String) {
        let clamped = min(max(ratio, LayoutEngine.ratioRange.lowerBound), LayoutEngine.ratioRange.upperBound)
        settings.update(screen) { $0.ratio = Double(clamped) }
    }

    // MARK: Actions

    private func focusedID() -> CGWindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return AXUIElementCreateApplication(app.processIdentifier).element(kAXFocusedWindowAttribute)?.windowID
    }

    /// The focused window's arrangement and its index there, if it is tiled.
    private func locateFocused() -> (Arrangement, Int)? {
        guard let id = focusedID() else { return nil }
        for arrangement in arrangements() {
            if let index = arrangement.wins.firstIndex(where: { $0.id == id }) { return (arrangement, index) }
        }
        return nil
    }

    /// Screen the next layout command applies to: the focused window's, else the pointer's.
    private func currentScreen() -> ScreenInfo? {
        locateFocused()?.0.screen ?? ScreenInfo.underPointer
    }

    private func swapOrder(_ a: CGWindowID, _ b: CGWindowID) {
        guard let i = order.firstIndex(of: a), let j = order.firstIndex(of: b) else { return }
        order.swapAt(i, j)
    }

    private func activate(_ win: Win) {
        win.element.raise()
        NSRunningApplication(processIdentifier: win.pid)?.activate()
    }

    /// Swap with the neighbouring tile in a direction, or move to the screen that way.
    func move(_ direction: Direction) {
        guard settings.config.enabled, let (a, index) = locateFocused() else { return }
        let from = a.frames[index]

        func isBeyond(_ rect: CGRect) -> Bool {
            switch direction {
            case .left: return rect.midX < from.midX - 1
            case .right: return rect.midX > from.midX + 1
            case .up: return rect.midY < from.midY - 1
            case .down: return rect.midY > from.midY + 1
            }
        }
        func overlaps(_ rect: CGRect) -> Bool {
            switch direction {
            case .left, .right: return min(rect.maxY, from.maxY) - max(rect.minY, from.minY) > 1
            case .up, .down: return min(rect.maxX, from.maxX) - max(rect.minX, from.minX) > 1
            }
        }
        func distance(_ rect: CGRect) -> CGFloat { abs(rect.midX - from.midX) + abs(rect.midY - from.midY) }

        let neighbour = a.wins.indices
            .filter { a.frames[$0] != from && isBeyond(a.frames[$0]) && overlaps(a.frames[$0]) }
            .min { distance(a.frames[$0]) < distance(a.frames[$1]) }

        if let neighbour {
            swapOrder(a.wins[index].id, a.wins[neighbour].id)
        } else {
            let here = a.screen.frame
            let target = ScreenInfo.all()
                .filter { $0.uuid != a.screen.uuid && isBeyondScreen($0.frame, from: here, direction) }
                .min { hypot($0.frame.midX - here.midX, $0.frame.midY - here.midY)
                     < hypot($1.frame.midX - here.midX, $1.frame.midY - here.midY) }
            guard let target else { return }
            let win = a.wins[index]
            if zoomed == win.id { zoomed = nil }
            // Put it on the other screen; the next layout pass picks it up there as the newest.
            let size = CGSize(width: min(800, target.usable.width / 2), height: min(600, target.usable.height / 2))
            win.element.setFrame(CGRect(x: target.usable.midX - size.width / 2, y: target.usable.midY - size.height / 2,
                                        width: size.width, height: size.height))
            order.removeAll { $0 == win.id }
            order.append(win.id)
        }
        refresh()
    }

    private func isBeyondScreen(_ rect: CGRect, from: CGRect, _ direction: Direction) -> Bool {
        switch direction {
        case .left: return rect.midX < from.minX
        case .right: return rect.midX > from.maxX
        case .up: return rect.midY < from.minY
        case .down: return rect.midY > from.maxY
        }
    }

    func makePrimary() {
        guard settings.config.enabled, let (a, index) = locateFocused(), index > 0 else { return }
        swapOrder(a.wins[index].id, a.wins[0].id)
        refresh()
    }

    func focus(next: Bool) {
        let all = arrangements().flatMap { $0.wins }
        guard !all.isEmpty else { return }
        let current = focusedID().flatMap { id in all.firstIndex { $0.id == id } }
        let index = current.map { ($0 + (next ? 1 : all.count - 1)) % all.count } ?? 0
        if zoomed != nil && zoomed != all[index].id { zoomed = nil; refresh() }
        activate(all[index])
    }

    func adjustRatio(by delta: CGFloat) {
        guard settings.config.enabled, let (a, index) = locateFocused(), a.tiles > 1 else { return }
        let layout = settings.layout(for: a.screen.uuid)
        let slot = min(index, a.tiles - 1)
        let primarySide = LayoutEngine.isPrimarySide(layout: layout, tiles: a.tiles, slot: slot)
        setRatio(CGFloat(settings.ratio(for: a.screen.uuid)) + (primarySide ? delta : -delta), on: a.screen.uuid)
        refresh()
    }

    func resetRatio() {
        guard let screen = currentScreen() else { return }
        settings.update(screen.uuid) { $0.ratio = nil }
        refresh()
    }

    func toggleFloat() {
        guard settings.config.enabled, let id = focusedID(), let win = windows[id] else { return }
        if floating.contains(id) {
            floating.remove(id)
        } else {
            floating.insert(id)
            if zoomed == id { zoomed = nil }
            if let frame = win.element.frame,
               let screen = ScreenInfo.all().first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) {
                let size = CGSize(width: screen.usable.width * 0.6, height: screen.usable.height * 0.7)
                win.element.setFrame(CGRect(x: screen.usable.midX - size.width / 2,
                                            y: screen.usable.midY - size.height / 2,
                                            width: size.width, height: size.height))
            }
            win.element.raise()
        }
        refresh()
    }

    /// Focus mode: the focused window fills its screen until toggled again.
    func toggleZoom() {
        guard settings.config.enabled, let (a, index) = locateFocused() else { return }
        let win = a.wins[index]
        zoomed = zoomed == win.id ? nil : win.id
        refresh()
        if zoomed != nil { win.element.raise() }
    }

    func setCount(_ count: Int, on screen: ScreenInfo? = nil) {
        guard let screen = screen ?? currentScreen() else { return }
        settings.update(screen.uuid) { $0.count = count }
        refresh()
    }

    func setLayout(_ layout: Layout, on screen: ScreenInfo? = nil) {
        guard let screen = screen ?? currentScreen() else { return }
        settings.update(screen.uuid) { $0.layout = layout }
        refresh()
    }

    func toggleEnabled() {
        settings.config.enabled.toggle()
        zoomed = nil
        refresh()
    }

    func setGap(_ gap: Double) {
        settings.config.gap = gap
        refresh()
    }

    func toggleExcluded(_ bundle: String) {
        if settings.config.excluded.contains(bundle) {
            settings.config.excluded.remove(bundle)
        } else {
            settings.config.excluded.insert(bundle)
        }
        refresh()
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }

    func interpolated(to other: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: minX + (other.minX - minX) * t, y: minY + (other.minY - minY) * t,
               width: width + (other.width - width) * t, height: height + (other.height - height) * t)
            .integral
    }

    func isClose(to other: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
