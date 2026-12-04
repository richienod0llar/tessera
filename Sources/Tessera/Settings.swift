import Foundation
import TesseraCore

struct ScreenConfig: Codable {
    var layout: Layout?
    var count: Int?
    var ratio: Double?
}

struct Config: Codable {
    var enabled = true
    var gap: Double = 8
    var layout: Layout = .grid
    var count = 3
    var screens: [String: ScreenConfig] = [:]
    /// Bundle identifiers that are never tiled.
    var excluded: Set<String> = [
        "com.apple.systempreferences", "com.apple.calculator", "com.apple.Stickies",
        "com.apple.PhotoBooth", "com.apple.QuickTimePlayerX", "com.apple.clock",
        "com.apple.DigitalColorMeter", "com.apple.archiveutility",
        "com.apple.ScreenContinuity", "com.apple.iphonesimulator",
    ]
}

final class Settings {
    static let shared = Settings()
    private let key = "config"

    var config: Config {
        didSet { save() }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let stored = try? JSONDecoder().decode(Config.self, from: data) {
            config = stored
        } else {
            config = Config()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Kept out of `config`: a new key there would fail to decode existing saved configs.
    var animate: Bool {
        get { UserDefaults.standard.object(forKey: "animate") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "animate") }
    }

    func layout(for screen: String) -> Layout { config.screens[screen]?.layout ?? config.layout }
    func count(for screen: String) -> Int {
        min(max(config.screens[screen]?.count ?? config.count, 1), LayoutEngine.maxTiles)
    }
    func ratio(for screen: String) -> Double { config.screens[screen]?.ratio ?? 0.5 }

    func update(_ screen: String, _ change: (inout ScreenConfig) -> Void) {
        var entry = config.screens[screen] ?? ScreenConfig()
        change(&entry)
        config.screens[screen] = entry
    }
}
