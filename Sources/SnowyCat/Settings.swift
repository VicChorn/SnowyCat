import Foundation
import Combine

/// All user-adjustable options. Add new fields with a default value:
/// older saved settings are merged over the defaults, so nothing breaks.
struct SnowConfig: Codable, Equatable {
    // Master
    var paused = false

    // Falling snow
    var fallingSnow = true
    var intensity: Double = 1         // 0…1 (plenty of fine flakes)
    var flakeSize: Double = 0.06      // 0…1 (small flakes)
    var wind: Double = 0.15           // -1…1

    var flakeLook = FlakeLook.powder
    var flakeStrength: Double = 0.5   // 0…1 (how well they show on white)

    // Snow on windows
    var snowOnWindows = true
    var windowSnowDepth: Double = 14  // points
    var accumulation: Double = 1      // 0…1 (how fast snow piles up)
    var shakeToKnockOff = true
    var shakeStyle = ShakeStyle.chunks   // how it falls

    var snowTint = SnowTint.white
    var snowEdge = SnowEdge.halo      // what sets settled snow apart from a white window

    // Snow on the ground (bottom of each screen)
    var snowOnGround = true
    var groundDepth: Double = 20      // points

    // Fireplace
    var fireplace = true
    var fireplaceStyle = FireplaceStyle.brick
    var fireplaceSize: Double = 5       // screen points per art pixel
    var fireplaceVolume: Double = 0.35  // 0…1
    var fireplaceOnTop = true           // true: in front of windows; false: on the desktop, behind them
    var fireplaceX: Double? = nil       // bottom-left corner, global screen coordinates
    var fireplaceY: Double? = nil

    // Christmas tree
    var christmasTree = true
    var treeStyle = TreeStyle.classic
    var treeSize: Double = 4            // screen points per art pixel
    var treeOnTop = true
    var treeX: Double? = nil            // bottom-left corner, global screen coordinates
    var treeY: Double? = nil

    // Christmas lights on windows
    var windowLights = true
    var lightsString = false            // one string for the whole screen, in the snow along the bottom
    var lightsStyle = LightStyle.globes
    var lightsPlace = LightPlace.tuck
    var lightsActiveOnly = true         // only on the window in use
    var lightsBlink = LightBlink.twinkle
    var lightsX: Double = 64            // width of one swag, or the space between lights in the snow, points
    var lightsY: Double = 3             // how low they hang, points
    var lightsCount: Double = 1         // lights on each swag
    var lightsSize: Double = 1.1        // screen points per art unit (a light is 8 tall)
    var lightsGlow = true
    var lightsOutline = false
    var lightsFade = true               // fade while the pointer is near

    // Pets
    var blackCat = true                 // Lana
    var brownCat = true                 // Tory
    var corgi = false                   // Biscuit
    var bear = false                    // Mishytka
    var petsTogether = true             // cuddles when both are out
    var petSize: Double = 2.5           // screen points per art pixel
    var petVolume: Double = 0.4         // 0…1
    var catSleepsByFire = true
    var petsChasePointer = true         // run after the mouse pointer when it comes down near them
    var petsNudgeWindows = false        // gently push windows that reach the ground (needs Accessibility)
    var petsClimbWindows = false        // demo: jump up onto low windows and walk along their tops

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
            var storedDict = try? JSONSerialization.jsonObject(with: stored) as? [String: Any],
            let defaultData = try? JSONEncoder().encode(defaults),
            var merged = try? JSONSerialization.jsonObject(with: defaultData) as? [String: Any]
        else { return defaults }
        // The lights were redrawn and moved off the tabs: start from their new look.
        if storedDict["lightsGlow"] == nil { storedDict = storedDict.filter { !$0.key.hasPrefix("lights") } }
        // Then they moved into the snow.
        if storedDict["lightsActiveOnly"] == nil { for k in ["lightsPlace", "lightsX", "lightsY", "lightsCount", "lightsSize"] { storedDict[k] = nil } }
        // Same for the snow, when its edges became a choice.
        if storedDict["snowEdge"] == nil { for k in ["flakeLook", "flakeStrength", "snowTint"] { storedDict[k] = nil } }
        merged.merge(storedDict) { _, new in new }
        // The drift used to be 34 points by default, which was too much: bring untouched settings along.
        if (merged["groundDepth"] as? Double) == 34 { merged["groundDepth"] = defaults.groundDepth }
        guard
            let data = try? JSONSerialization.data(withJSONObject: merged),
            var config = try? JSONDecoder().decode(SnowConfig.self, from: data)
        else { return defaults }
        config.limitLights()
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
