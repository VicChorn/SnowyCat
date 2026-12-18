import Foundation
import Combine

/// All user-adjustable options. Add new fields with a default value:
/// older saved settings are merged over the defaults, so nothing breaks.
struct SnowConfig: Codable, Equatable {
    // Master
    var paused = false

    // Falling snow
    var fallingSnow = true
    var intensity: Double = 0.45      // 0…1
    var flakeSize: Double = 0.5       // 0…1
    var wind: Double = 0.15           // -1…1

    // Snow on windows
    var snowOnWindows = true
    var windowSnowDepth: Double = 14  // points
    var accumulation: Double = 0.5    // 0…1 (how fast snow piles up)
    var shakeToKnockOff = true

    // Snow on the ground (bottom of each screen)
    var snowOnGround = true
    var groundDepth: Double = 34      // points

    // Fireplace
    var fireplace = true
    var fireplaceStyle = FireplaceStyle.brick
    var fireplaceSize: Double = 5       // screen points per art pixel
    var fireplaceVolume: Double = 0.35  // 0…1
    var fireplaceOnTop = true           // true: in front of windows; false: on the desktop, behind them
    var fireplaceX: Double? = nil       // bottom-left corner, global screen coordinates
    var fireplaceY: Double? = nil

    // Pets
    var blackCat = true                 // Lana
    var brownCat = true                 // Tory
    var corgi = true                    // Biscuit
    var bear = true                     // Mishytka
    var petsTogether = true             // cuddles when both are out
    var petSize: Double = 2.5           // screen points per art pixel
    var petVolume: Double = 0.4         // 0…1
    var catSleepsByFire = true

    // General
    var pauseInFullScreen = true
    var hideFromScreenCapture = false
    var hideForScreenshots = true                        // needs Accessibility permission
    var screenshotKeys = "shift+cmd+1, shift+cmd+3"      // full-screen shots: hide ~1 s
    var screenshotAreaKeys = "ctrl+\\, shift+cmd+4, shift+cmd+5"  // area shots: hide until the drag ends
    var frameRate = 30                // 20 battery saver, 30 balanced, 60 smooth
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static let key = "SnowyCat.config.v1"

    @Published var config: SnowConfig {
        didSet { if config != oldValue { save() } }
    }

    private init() {
        config = Self.load()
    }

    private static func load() -> SnowConfig {
        let defaults = SnowConfig()
        guard
            let stored = UserDefaults.standard.data(forKey: key),
            let storedDict = try? JSONSerialization.jsonObject(with: stored) as? [String: Any],
            let defaultData = try? JSONEncoder().encode(defaults),
            var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any]
        else { return defaults }
        merged.merge(storedDict) { _, new in new }
        guard
            let data = try? JSONSerialization.data(withJSONObject: merged),
            let config = try? JSONDecoder().decode(SnowConfig.self, from: data)
        else { return defaults }
        return config
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    func resetToDefaults() {
        let paused = config.paused
        config = SnowConfig()
        config.paused = paused
    }
}
