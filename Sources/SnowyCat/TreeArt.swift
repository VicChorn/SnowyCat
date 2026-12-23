import CoreGraphics
import Foundation

/// The Christmas tree's look.
enum TreeStyle: String, CaseIterable, Codable, Identifiable {
    case classic, frosted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .classic: return "Classic"
        case .frosted: return "Frosted fir"
        }
    }
}

/// A pixel-art Christmas tree drawn in code: four layers of branches, twinkling lights that chase
/// round the tree, a glowing star, a garland and baubles. Snow settles on every upward-facing edge
/// of the branches a few pixels at a time (stage 0 = none, 16 = thick), like it does on windows.
enum TreeArt {
    static let width = 36, height = 50
    static let lightFrames = 8

    static func palette(_ style: TreeStyle) -> [Character: UInt32] {
        var p: [Character: UInt32] = [
            "K": 0x13261b,
            "G": 0x2f8a4e, "g": 0x1f6b3d, "H": 0x52b06a, "F": 0x7fdc93,      // branches, shade, highlight, glow
            "k": 0x6b4228, "j": 0x4a2c1a,                                     // trunk
            "T": 0xc8323c, "t": 0x92212b, "U": 0xe8c15a,                     // pot, its shade, gold band
            "Y": 0xffd84a, "y": 0xffa928, "W": 0xffffff,                     // star
            "O": 0xf2c44f, "o": 0xc99a2e,                                     // garland
            "r": 0xe8434f, "b": 0x4a8fe8, "w": 0xffffff,                     // baubles, shine
            "1": 0xff5a5a, "2": 0xffd35a, "3": 0x6ec8ff, "4": 0xff8ad8, "5": 0xfff6d8,  // lights on
            "6": 0x7a2a2a, "7": 0x7a5e1a, "8": 0x244a70, "9": 0x6a2a5c, "0": 0x7a7464,  // lights off
            "S": 0xf6f9ff, "s": 0xcdd9ee,                                     // snow
        ]
        if style == .frosted {
            p["G"] = 0x4f8f86; p["g"] = 0x386c64; p["H"] = 0x8fcabd; p["F"] = 0xb6ecdc
            p["T"] = 0xb07a4a; p["t"] = 0x7e532d; p["U"] = 0xe2c08a
            p["O"] = 0xe6ecf5; p["o"] = 0xa9b6cc
            p["b"] = 0xc0d4f0
        }
        return p
    }

    /// Where the lights hang, and which colour each one is (index into the bright colours).
    private static let lights: [(x: Int, y: Int)] = [
        (16, 9), (20, 11),
        (13, 15), (18, 17), (23, 15), (15, 20),
        (11, 23), (16, 25), (21, 24), (25, 22), (19, 28),
        (9, 31), (14, 33), (20, 34), (25, 32), (29, 35), (12, 38), (23, 38), (17, 37),
    ]

    private static let foliage: Set<Character> = ["G", "g", "H", "F"]

    static let snowStages = 16

    /// Between two of the five drawn snow levels, a scattered quarter of the new pixels at a time.
    static func grid(style: TreeStyle, frame f: Int, stage: Int) -> PixelGrid {
        let level = stage / 4, part = stage % 4
        var g = grid(style: style, frame: f, snow: level)
        guard part > 0 else { return g }
        let next = grid(style: style, frame: f, snow: level + 1)
        for y in 0..<height { for x in 0..<width where (x * 7 + y * 5 + x * y) % 4 < part { g[x, y] = next[x, y] } }
        return g
    }

    static func grid(style: TreeStyle, frame f: Int, snow level: Int) -> PixelGrid {
        var g = PixelGrid(w: width, h: height)
        let cx = 18.0

        // Pot and trunk
        g.rect(16, 40, 19, 43, "k")
        g.rect(19, 40, 19, 43, "j")
        for y in 43...48 {
            let inset = Double(y - 43) * 0.5
            let x0 = Int((cx - 8 + inset).rounded()), x1 = Int((cx + 7 - inset).rounded())
            for x in x0...x1 { g[x, y] = x > Int(cx) + 3 ? "t" : "T" }
        }
        for x in 10...25 { g[x, 43] = "U" }
        for x in 11...24 { g[x, 44] = x > 21 ? "o" : "U" }

        // Branches: four layers, bottom first so each layer's scalloped hem overlaps the one below.
        let tiers: [(apex: Double, base: Double, half: Double)] = [(22, 40, 16.5), (15, 31, 13), (9, 23, 10), (4, 15, 7)]
        for t in tiers {
            for y in Int(t.apex)...Int(t.base) {
                let k = (Double(y) - t.apex) / (t.base - t.apex)
                let half = 0.8 + k * t.half
                let x0 = Int((cx - half).rounded()), x1 = Int((cx + half).rounded()) - 1
                guard x0 <= x1 else { continue }
                for x in x0...x1 {
                    // scalloped hem: drop every third pixel on the bottom row
                    if y == Int(t.base), (x - x0) % 3 == 2 { continue }
                    let rel = Double(x) + 0.5 - cx
                    g[x, y] = rel > half * 0.25 ? "g" : "G"
                }
                if x0 + 1 <= x1 { g[x0, y] = "H" }
            }
        }

        // Snow on every upward-facing branch edge.
        if level > 0 {
            var tops: [(Int, Int)] = []
            for x in 0..<width {
                for y in 1..<height where foliage.contains(g[x, y]) && !foliage.contains(g[x, y - 1]) && g[x, y - 1] != "S" {
                    tops.append((x, y))
                }
            }
            let thick = level >= 3 ? 2 : 1
            for (x, y) in tops {
                if level == 1 && x % 2 == 1 { continue }
                for d in 0..<thick where foliage.contains(g[x, y + d]) {
                    g[x, y + d] = (d == thick - 1 && thick > 1) ? "s" : "S"
                }
            }
            if level >= 4 {
                // a soft extra layer on the flatter stretches
                for (x, y) in tops where tops.contains(where: { $0 == (x - 1, y) }) && tops.contains(where: { $0 == (x + 1, y) }) {
                    if g[x, y - 1] == "." { g[x, y - 1] = "S" }
                }
            }
        }

        // Garland: gold beads sweeping across the lower three layers.
        for (y0, y1, x0, x1) in [(13, 17, 13, 24), (20, 25, 10, 27), (28, 34, 7, 30)] {
            for x in x0...x1 {
                let t = Double(x - x0) / Double(x1 - x0)
                let y = Int((Double(y0) + (Double(y1) - Double(y0)) * t + sin(t * .pi) * 1.5).rounded())
                if foliage.contains(g[x, y]) { g[x, y] = x % 2 == 0 ? "O" : "o" }
            }
        }

        // Baubles
        for (x, y, c) in [(12, 27, Character("r")), (24, 19, "b"), (21, 30, "r"), (10, 36, "b"), (27, 37, "r"), (17, 13, "b")] {
            g.stamp([String(c) + String(c), String(c) + String(c)], at: x, y)
            g[x, y] = "w"
        }

        g.outline(foliage.union(["S", "s", "k", "j", "T", "t", "U", "O", "o"]))

        // Lights: they chase round the tree, two of every three on at a time, and light up the
        // branches around them.
        let on: [Character] = style == .frosted ? ["2", "5"] : ["1", "2", "3", "4", "5"]
        let off: [Character: Character] = ["1": "6", "2": "7", "3": "8", "4": "9", "5": "0"]
        for (i, l) in lights.enumerated() {
            let colour = on[i % on.count]
            let lit = (i + f) % 3 != 0
            if lit {
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] where ["G", "g", "H"].contains(g[l.x + dx, l.y + dy]) {
                    g[l.x + dx, l.y + dy] = "F"
                }
            }
            g[l.x, l.y] = lit ? colour : off[colour]!
        }

        // The star, with a twinkle that comes and goes.
        g.stamp(["..Y..", ".YYY.", "YYyYY", ".YyY.", "Y...Y"], at: 16, 0)
        g.outline(["Y", "y"])
        if f % 4 == 0 { g[15, 1] = "W"; g[21, 1] = "W" }
        if f % 4 == 2 { g[18, 0] = "W" }
        return g
    }
}
