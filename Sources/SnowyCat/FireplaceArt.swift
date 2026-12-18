import CoreGraphics
import Foundation

/// Pixel-art fireplaces, drawn in code. Each style yields a looping set of small frames
/// (one image pixel per art pixel); the view scales them up with nearest-neighbour filtering.
enum FireplaceStyle: String, CaseIterable, Codable, Identifiable {
    case brick, stone, stove
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brick: return "Red brick"
        case .stone: return "Stone cottage"
        case .stove: return "Iron stove"
        }
    }
}

struct FireplaceSprite {
    let frames: [CGImage]
    let width: Int, height: Int
    /// Centre of the fire, in art pixels from the top-left (for the glow).
    let fireCenter: CGPoint
}

enum FireplaceArt {
    static let frameCount = 12

    private static var cache: [FireplaceStyle: FireplaceSprite] = [:]

    static func sprite(_ style: FireplaceStyle) -> FireplaceSprite {
        if let s = cache[style] { return s }
        let s: FireplaceSprite
        switch style {
        case .brick: s = make(w: 36, h: 30, fire: CGPoint(x: 18, y: 20)) { brick(&$0, $1) }
        case .stone: s = make(w: 40, h: 32, fire: CGPoint(x: 20, y: 22)) { stone(&$0, $1) }
        case .stove: s = make(w: 28, h: 36, fire: CGPoint(x: 14, y: 22)) { stove(&$0, $1) }
        }
        cache[style] = s
        return s
    }

    private static func make(w: Int, h: Int, fire: CGPoint, draw: (inout Canvas, Int) -> Void) -> FireplaceSprite {
        let frames = (0..<frameCount).map { f -> CGImage in
            var c = Canvas(w: w, h: h)
            draw(&c, f)
            return c.image()
        }
        return FireplaceSprite(frames: frames, width: w, height: h, fireCenter: fire)
    }

    // MARK: Canvas

    struct Canvas {
        let w: Int, h: Int
        var px: [Character]
        init(w: Int, h: Int) { self.w = w; self.h = h; px = Array(repeating: ".", count: w * h) }
        subscript(x: Int, y: Int) -> Character {
            get { (x >= 0 && y >= 0 && x < w && y < h) ? px[y * w + x] : "." }
            set { if x >= 0 && y >= 0 && x < w && y < h { px[y * w + x] = newValue } }
        }
        mutating func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ ch: Character) {
            for y in y0...y1 { for x in x0...x1 { self[x, y] = ch } }
        }
        func image() -> CGImage {
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            for i in 0..<(w * h) {
                guard let c = palette[px[i]] else { continue }
                bytes[i * 4] = UInt8(c.r * c.a); bytes[i * 4 + 1] = UInt8(c.g * c.a)
                bytes[i * 4 + 2] = UInt8(c.b * c.a); bytes[i * 4 + 3] = UInt8(255 * c.a)
            }
            let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return ctx.makeImage()!
        }
    }

    private struct RGBA { let r: Double, g: Double, b: Double, a: Double }
    private static func c(_ v: UInt32, _ a: Double = 1) -> RGBA {
        RGBA(r: Double((v >> 16) & 255), g: Double((v >> 8) & 255), b: Double(v & 255), a: a)
    }
    private static let palette: [Character: RGBA] = [
        "K": c(0x1a0f0c),                                  // outline
        "m": c(0x9a6a40), "M": c(0x6b4226), "n": c(0x4a2e1c), "N": c(0x33200f), // wood
        "r": c(0xa24c3a), "u": c(0x8e4232), "q": c(0x5e2e26),                    // brick, mortar
        "1": c(0x8a8494), "2": c(0x9c97a6), "3": c(0x76707f), "Q": c(0x4a4552), // stones, mortar
        "S": c(0x9a94a2), "s": c(0x6e6878),                                      // hearth
        "D": c(0x1c1012), "d": c(0x3e1c14),                                      // firebox
        "F": c(0xf07a20), "f": c(0xd0501a), "Y": c(0xffc43a), "W": c(0xfff3c0), // fire
        "L": c(0x5a3820), "l": c(0xc89a64), "e": c(0xb8401c),                    // logs, embers
        "R": c(0xc8323a), "g": c(0x2f8a4a), "G": c(0x1f6a36), "w": c(0xf4f4f4), // stockings, garland
        "B": c(0x4a8cff), "P": c(0xff6ab0), "O": c(0xffd24a),                    // fairy lights
        "i": c(0x2c2c34), "h": c(0x4a4a56), "j": c(0x1c1c22), "o": c(0xb08a3a), "x": c(0xe0b860), // iron, brass
        "z": c(0xff9a40, 0.55),                                                  // glow through glass
    ]

    // MARK: Fire

    /// Flames between x0…x1 standing on baseY, at most maxH tall. Loops over frameCount.
    private static func fire(_ g: inout Canvas, _ x0: Int, _ x1: Int, baseY: Int, maxH: Double, frame f: Int,
                             sparks: Bool = true) {
        let t = Double(f) / Double(frameCount) * 2 * .pi
        let span = Double(x1 - x0)
        let n = max(2, Int(span / 5))
        var tongues: [(c: Double, h: Double, w: Double)] = []
        for i in 0..<n {
            let u = (Double(i) + 0.5) / Double(n)
            let centre = Double(x0) + span * u + 0.6 * sin(t + Double(i) * 1.7)
            let tall = 1 - 0.55 * pow(abs(u - 0.5) * 2, 1.5)           // tallest in the middle
            let k = Double(1 + i % 2)                                  // whole cycles: seamless loop
            let flick = 0.78 + 0.22 * sin(k * t + Double(i) * 2.3)
            tongues.append((centre, maxH * tall * flick, span / Double(n) * 0.9 + 1))
        }
        func height(_ x: Double, _ hs: Double, _ ws: Double) -> Double {
            tongues.map { tg in let d = abs(x - tg.c) / (tg.w * ws); return d < 1 ? tg.h * hs * (1 - d * d) : 0 }.max()!
        }
        for x in x0...x1 {
            let xd = Double(x)
            for y in max(0, baseY - Int(maxH) - 1)...baseY {
                let d = Double(baseY - y)
                if d < height(xd, 0.42, 0.38) { g[x, y] = "W" }
                else if d < height(xd, 0.7, 0.66) { g[x, y] = "Y" }
                else if d < height(xd, 1, 1) { g[x, y] = (d > height(xd, 1, 1) - 1.2 && (x + f) % 3 == 0) ? "f" : "F" }
            }
        }
        guard sparks else { return }
        for s in 0..<2 {
            let phase = (Double(f) / Double(frameCount) + Double(s) * 0.5).truncatingRemainder(dividingBy: 1)
            let sx = Int(Double(x0) + span * (s == 0 ? 0.38 : 0.64) + 1.2 * sin(phase * 6))
            let sy = baseY - Int(maxH * 0.75) - Int(phase * 5)
            if phase < 0.85 { g[sx, sy] = phase < 0.4 ? "W" : "Y" }
        }
    }

    private static func logs(_ g: inout Canvas, _ x0: Int, _ x1: Int, baseY: Int, frame f: Int) {
        for x in (x0 + 1)...(x1 - 1) { g[x, baseY - 1] = "L"; g[x, baseY] = "L" }
        for x in (x0 + 3)...(x1 - 3) { g[x, baseY - 2] = "L" }
        g[x0 + 1, baseY - 1] = "l"; g[x0 + 1, baseY] = "l"; g[x1 - 1, baseY - 1] = "l"; g[x1 - 1, baseY] = "l"
        g[x0 + 3, baseY - 2] = "l"; g[x1 - 3, baseY - 2] = "l"
        for x in x0...x1 { g[x, baseY + 1] = ((x + f / 2) % 3 == 0) ? "Y" : "e" }   // glowing embers
    }

    private static func stocking(_ g: inout Canvas, x: Int, y: Int, _ col: Character) {
        g.fill(x, y, x + 2, y + 3, col)
        g[x, y] = "w"; g[x + 1, y] = "w"; g[x + 2, y] = "w"
        for i in 0...4 { g[x + i, y + 4] = col }
        for i in 1...4 { g[x + i, y + 5] = col }
    }

    // MARK: Styles

    private static func brick(_ g: inout Canvas, _ f: Int) {
        let w = g.w
        for y in 0..<g.h { for x in 0..<w {
            if y <= 2 { g[x, y] = y == 0 ? "m" : "M" }
            else if y >= 28 { g[x, y] = y == 28 ? "S" : "s" }
            else if x >= 2 && x < w - 2 {
                let row = (y - 3) / 3, inRow = (y - 3) % 3, off = row % 2 == 0 ? 0 : 3
                let mortar = inRow == 2 || (x + off) % 6 == 0
                g[x, y] = mortar ? "q" : (((x + off) / 6 + row) % 4 == 0 ? "u" : "r")
            }
        }}
        for y in 0...2 { g[0, y] = "K"; g[w - 1, y] = "K" }
        for y in 9...27 {
            let (a, b) = y == 9 ? (12, 23) : (y == 10 ? (10, 25) : (8, 27))
            for x in a...b { g[x, y] = y > 22 ? "d" : "D" }
            if y >= 11 { g[7, y] = "K"; g[28, y] = "K" }
        }
        fire(&g, 9, 26, baseY: 23, maxH: 12, frame: f)
        logs(&g, 9, 26, baseY: 25, frame: f)
        stocking(&g, x: 9, y: 3, "R")
        stocking(&g, x: 24, y: 3, "g")
    }

    private static func stone(_ g: inout Canvas, _ f: Int) {
        let w = g.w, h = g.h
        // irregular stones in bands, fixed seed so every frame matches
        var seed: UInt64 = 11
        func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for y in 5..<(h - 3) { for x in 1..<(w - 1) { g[x, y] = "Q" } }
        var y = 5
        while y < h - 3 {
            let bandH = 3 + rnd(2)
            var x = 1 + rnd(3)
            while x < w - 1 {
                let sw = 4 + rnd(4)
                let col: Character = ["1", "2", "3"][rnd(3)]
                for yy in y..<min(y + bandH - 1, h - 3) {
                    for xx in x..<min(x + sw - 1, w - 1) {
                        let corner = (yy == y || yy == y + bandH - 2) && (xx == x || xx == x + sw - 2)
                        if !corner { g[xx, yy] = col }
                    }
                }
                x += sw
            }
            y += bandH
        }
        // beam mantel + garland with twinkling lights
        g.fill(0, 0, w - 1, 3, "n"); for x in 0..<w { g[x, 0] = "m"; g[x, 3] = "N" }
        for x in 2..<(w - 2) {
            let sag = Int((1 - pow(Double((x - 2) % 12 - 6) / 6, 2)) * 1.5)
            g[x, 4 + sag] = (x % 2 == 0) ? "g" : "G"
            if x % 4 == 2 {
                let lights: [Character] = ["R", "O", "B", "P"]
                let on = (x / 4 + f / 3) % 3 != 0
                g[x, 5 + sag] = on ? lights[(x / 4) % 4] : "G"
            }
        }
        // opening: wide arch
        for y in 10...(h - 4) {
            let (a, b) = y == 10 ? (14, 25) : (y == 11 ? (11, 28) : (y == 12 ? (10, 29) : (9, 30)))
            for x in a...b { g[x, y] = y > h - 9 ? "d" : "D" }
        }
        fire(&g, 11, 28, baseY: h - 7, maxH: 13, frame: f)
        logs(&g, 11, 28, baseY: h - 5, frame: f)
        // flagstone hearth
        for x in 0..<w { g[x, h - 3] = "S"; g[x, h - 2] = (x % 7 == 0) ? "Q" : "s"; g[x, h - 1] = "s" }
    }

    private static func stove(_ g: inout Canvas, _ f: Int) {
        let w = g.w
        // chimney pipe
        for y in 0...10 { for x in 11...16 { g[x, y] = x == 11 || x == 16 ? "K" : (x == 12 ? "h" : "i") } }
        for x in 10...17 { g[x, 4] = "j" }
        // top plate
        g.fill(1, 11, w - 2, 12, "j"); for x in 1...(w - 2) { g[x, 11] = "h" }
        g[0, 12] = "K"; g[w - 1, 12] = "K"
        // body
        for y in 13...30 { for x in 3...(w - 4) {
            g[x, y] = (x == 3 || x == w - 4) ? "K" : (x == 4 ? "h" : "i")
        }}
        for x in 3...(w - 4) { g[x, 13] = "j"; g[x, 30] = "j" }
        for (rx, ry) in [(6, 15), (w - 7, 15), (6, 28), (w - 7, 28)] { g[rx, ry] = "h" }   // rivets
        // brass-framed window with fire behind glass
        for y in 16...26 { for x in 7...(w - 8) {
            g[x, y] = (y == 16 || y == 26 || x == 7 || x == w - 8) ? "o" : (y > 23 ? "d" : "D")
        }}
        for x in 8...(w - 9) { g[x, 16] = "x" }
        fire(&g, 8, w - 9, baseY: 23, maxH: 6.5, frame: f, sparks: false)
        logs(&g, 8, w - 9, baseY: 24, frame: f)
        g[13, 26] = "o"; g[14, 26] = "o"
        // ash drawer + handle
        for x in 8...(w - 9) { g[x, 28] = "j" }
        g[13, 29] = "x"; g[14, 29] = "x"
        // legs
        for y in 31...33 { g[4, y] = "j"; g[5, y] = "i"; g[w - 6, y] = "i"; g[w - 5, y] = "j" }
        for x in 3...6 { g[x, 34] = "j" }; for x in (w - 7)...(w - 4) { g[x, 34] = "j" }
        // warm light spilling under the stove
        for x in 6...(w - 7) where g[x, 35] == "." { g[x, 35] = "z" }
    }
}
