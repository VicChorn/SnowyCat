import Foundation

enum LightStyle: String, Codable, CaseIterable, Identifiable {
    case globes, baubles, bulbs, slim, fairy, stars, icicles
    var id: String { rawValue }
    var title: String {
        switch self {
        case .globes: return "Round bulbs"
        case .baubles: return "Baubles"
        case .bulbs: return "Classic bulbs"
        case .slim: return "Slim bulbs"
        case .fairy: return "Fairy lights"
        case .stars: return "Little stars"
        case .icicles: return "Icicles"
        }
    }
}

enum LightPlace: String, Codable, CaseIterable, Identifiable {
    case tuck, dots, corner, row, above, hang, sides
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tuck: return "Tucked in the snow"
        case .dots: return "Pinpricks"
        case .corner: return "Sprig in the corner"
        case .row: return "Tight row"
        case .above: return "Resting on top"
        case .hang: return "Hanging swags"
        case .sides: return "Swags and sides"
        }
    }
    /// What suits each place: swag width, depth, lights on each, light size.
    var suits: (x: Double, y: Double, count: Double, size: Double) {
        switch self {
        case .tuck, .corner: return (64, 3, 1, 1.1)
        case .dots: return (30, 3, 1, 1.1)
        case .row: return (144, 3, 4, 1.25)
        case .above: return (150, 12, 5, 1.75)
        case .hang, .sides: return (200, 36, 7, 2)
        }
    }
    /// How far each slider goes, so that every look stays a garland. The row stays shallow, so it never reaches the tab names.
    var limits: (x: ClosedRange<Double>, y: ClosedRange<Double>, count: ClosedRange<Double>, size: ClosedRange<Double>) {
        switch self {
        case .tuck, .dots, .corner: return (25...200, 0...12, 1...12, 0.75...1.75)
        case .row: return (96...240, 0...12, 1...8, 1...2)
        case .above: return (100...420, 0...40, 1...12, 1...3)
        case .hang, .sides: return (100...420, 0...60, 1...12, 1...3)
        }
    }
    /// The most lights on a swag `x` wide that still leaves a gap between them, whatever their shape.
    static func most(_ x: Double, _ size: Double) -> Double { max(1, (x / (12 * size)).rounded(.down)) }
    /// The deepest a swag `x` wide can hang and still look like one.
    static func deepest(_ x: Double) -> Double { x * 0.4 }
    /// These sit in the snow on top of the window (or on its bare edge) and cover nothing inside it.
    var inSnow: Bool { self == .tuck || self == .dots || self == .corner }
}

enum LightBlink: String, Codable, CaseIterable, Identifiable {
    case twinkle, chase, turns, steady
    var id: String { rawValue }
    var title: String {
        switch self {
        case .twinkle: return "Gentle twinkle"
        case .chase: return "Running along"
        case .turns: return "Taking turns"
        case .steady: return "Always on"
        }
    }
    /// Seconds between looks at the bulbs.
    var interval: Double {
        switch self {
        case .twinkle: return 1.0 / 8
        case .chase: return 1.0 / 6
        case .turns: return 1.0 / 4
        case .steady: return 0
        }
    }
}

/// Everything that decides how a garland is drawn.
struct LightSpec: Equatable {
    var style: LightStyle
    var place: LightPlace
    var x: Double       // width of one swag, pixels
    var y: Double       // how low (or high) it hangs, pixels; in the snow: the most snow there can be
    var count: Int      // lights on each swag
    var size: Double    // pixels per art unit (a light is about 8 units tall)
    var glow: Bool
    var outline: Bool
    var snow = 0xf9fbff // colour of the snow in front of the lights
}

/// One picture of a garland: the row along the top edge, or the strand down one side.
/// Coordinates are in pixels from its own top-left corner, y down.
struct LightStrip {
    let ox: Int, oy: Int            // its corner, measured from the window's top-left corner
    let w: Int, h: Int
    let reach: Double               // how far it hangs, for the swing
    let wire: [(x: Double, y: Double)]
    let bulbs: [(x: Double, y: Double, i: Int)]
    var inSnow = false              // the lights rise with the snow
    var together: Double?           // they all stand on the snow at this x (from the window's left edge)
}

/// Christmas lights as pixel art, drawn into plain pixels (0xAARRGGBB, premultiplied).
final class LightsArt {
    /// Height of each shape in art units (`LightSpec.size` pixels each).
    static func heights(_ s: LightStyle) -> [Double] {
        switch s {
        case .fairy: return [4.6]
        case .icicles: return [6.2, 8, 4.4]
        default: return [8]
        }
    }

    /// What is at (x, y) of a light: 0 nothing, 1 the cap, 2 the glass. x from its middle, y from its top.
    static func part(_ s: LightStyle, _ height: Double, _ x: Double, _ y: Double) -> Int {
        let ax = abs(x)
        func round(_ cy: Double, _ rr: Double) -> Int { x * x + (y - cy) * (y - cy) < rr ? 2 : 0 }
        func cap(_ h: Double, _ w: Double) -> Int { ax < w && y >= 0.1 ? 1 : 0 }
        switch s {
        case .globes: return y < 1.9 ? cap(1.9, 1.2) : round(4.7, 9.4)
        case .baubles: return y < 1.4 ? cap(1.4, 0.95) : round(4.6, 10.8)
        case .fairy: return y < 1.2 ? cap(1.2, 0.6) : round(2.8, 3)
        case .bulbs:
            if y < 2 { return cap(2, 1.3) }
            let t = (y - 1.7) / 6.1
            return t < 1 && ax < 2.65 * pow(sin(.pi * pow(t, 0.7)), 0.75) ? 2 : 0
        case .slim:
            if y < 2.2 { return cap(2.2, 1) }
            let t = (y - 2.2) / 5.7
            return t < 1 && ax < (t < 0.25 ? 1.15 + t : 1.4 * (1 - pow((t - 0.25) / 0.75, 1.6)).squareRoot()) ? 2 : 0
        case .stars:
            let dy = y - 4.3, r = (x * x + dy * dy).squareRoot()
            var a = atan2(x, -dy) / (2 * .pi) * 5
            a = abs(a - a.rounded()) * 2                    // 0 at a point, 1 between two
            return r < 4.1 - 2.15 * pow(a, 0.8) ? 2 : 0
        case .icicles:
            return y >= 0.1 && y < height && ax < 1.55 * pow(1 - y / height, 0.6) ? 2 : 0
        }
    }

    /// Five shades each: highlight, light, the colour itself, shade, dark.
    static func colours(_ s: LightStyle) -> [[Int]] {
        let red = [0xffcdbe, 0xff7a62, 0xf03a30, 0xb21c28, 0x6e1026], gold = [0xfffad0, 0xffde68, 0xfab826, 0xcc7c12, 0x864810]
        let green = [0xceffd6, 0x68e282, 0x2eb45c, 0x167c4a, 0x0c4e3a], blue = [0xd8eeff, 0x7abeff, 0x3a88f6, 0x2054be, 0x18327e]
        let pink = [0xffe4f6, 0xff98d6, 0xf05eb0, 0xb43288, 0x721c60], warm = [0xfffff0, 0xffeeb4, 0xffd06e, 0xd6963a, 0x8c5a24]
        switch s {
        case .fairy: return [warm]
        case .stars: return [gold, warm]
        case .icicles: return [[0xffffff, 0xd6f2ff, 0x96d6fa, 0x5a9ed8, 0x3060a0]]
        default: return [red, gold, green, blue, pink]
        }
    }

    /// The middle of the glass, and how big it is: for the light falling on it and its glow.
    private var glass: (y: Double, r: Double) {
        switch spec.style {
        case .fairy: return (2.8, 1.7)
        case .stars: return (4.3, 2.9)
        case .slim: return (4.6, 1.7)
        case .icicles: return (3, 1.7)
        default: return (4.6, 2.9)
        }
    }

    static let levels = 10
    static let wireColour = 0x2c4a39

    /// Brightness of light `i` at time `t`: 0…levels.
    static func level(_ blink: LightBlink, _ i: Int, _ t: Double) -> Int {
        var l = 1.0
        switch blink {
        case .steady: break
        case .chase: l = (i + 4000000 - Int(t * 3) % 4000000) % 4 == 0 ? 1 : 0.3
        case .turns: l = (i + Int(t * 1.1)) % 2 == 1 ? 1 : 0.25
        case .twinkle: l = 0.62 + 0.38 * sin(t * (1.1 + Double(i * 37 % 10) / 9) + Double(i) * 2.4)
        }
        return Int((l * Double(levels)).rounded())
    }

    let spec: LightSpec
    private let heights: [Double]
    private let unit: Double        // pixels per point
    private let colours: [[Int]]
    private let tallest: Double
    private let reach: Double       // from the middle of a light to the edge of its picture
    private let cell: Int           // pixels per art pixel: as fine as the screen allows
    private var sprites: [Int: (d: Int, px: [UInt32])] = [:]

    /// `unit`: pixels per point. Everything in `spec` is already in pixels.
    init(_ spec: LightSpec, unit: Double = 1) {
        self.spec = spec
        self.unit = unit
        heights = Self.heights(spec.style)
        colours = Self.colours(spec.style)
        let rows = heights.max() ?? 1
        tallest = rows * spec.size
        cell = max(1, Int(spec.size / 2))
        reach = spec.place.inSnow ? 16 * spec.size : (spec.glow ? (spec.style == .fairy ? 5 : 7.4) : 4.4) * spec.size + 2 * Double(cell)
    }

    // MARK: Where the lights go

    func strips(width: Double, height: Double) -> [LightStrip] {
        let s = spec
        if s.place.inSnow { return [snowStrip(width: width)] }
        let side = Int(reach.rounded(.up)) + 2
        let above = s.place == .above
        let sag = min(s.y, height * 0.5)
        // Strung above: the lowest lights rest on the window's top edge, so nothing inside is covered.
        let base = above ? -tallest : 0
        let top = Int((base - (above ? sag : 0) + tallest / 2 - reach).rounded(.down)) - 2
        let bottom = Int((base + (above ? 0 : sag) + tallest / 2 + reach).rounded(.up)) + 2
        let len = width - 8 * unit, swags = max(1, Int((len / s.x).rounded())), swag = len / Double(swags)
        let n = max(1, min(s.count, Int(swag / (9 * s.size))))     // a small window squeezes its swags: never let the lights touch
        func at(_ k: Int, _ u: Double) -> (Double, Double) {
            let b = 4 * u * (1 - u)
            return (4 * unit + (Double(k) + u) * swag, base + (above ? -sag * (1 - b) : sag * b))
        }
        var line: [(Double, Double)] = [], bulbs: [(x: Double, y: Double, i: Int)] = []
        for k in 0..<swags {
            for q in 0...24 { line.append(at(k, Double(q) / 24)) }
            for j in 0..<n {
                let p = at(k, (Double(j) + 0.5) / Double(n))
                bulbs.append((p.0 + Double(side), p.1 - Double(top), bulbs.count))
            }
        }
        var out = [LightStrip(ox: -side, oy: top, w: Int(width) + 2 * side, h: max(1, bottom - top), reach: max(20 * unit, sag),
                              wire: line.map { ($0.0 + Double(side), $0.1 - Double(top)) }, bulbs: bulbs)]
        guard s.place == .sides else { return out }
        let drop = height * 0.72, gap = max(8 * unit, swag / Double(n))
        for right in [false, true] {
            func hang(_ q: Double) -> (Double, Double) { (Double(side) + 3 * unit * sin(q / 17 / unit), Double(side) + q) }
            var line: [(Double, Double)] = [], own: [(x: Double, y: Double, i: Int)] = [], q = 0.0
            while q <= drop { line.append(hang(q)); q += 6 * unit }
            q = gap * 0.8
            while q < drop {
                let p = hang(q)
                own.append((p.0, p.1, bulbs.count + own.count))
                q += gap
            }
            out.append(LightStrip(ox: Int(right ? width - 4 * unit : 4 * unit) - side, oy: -side, w: 2 * side, h: Int(drop + tallest + reach) + 2 * side,
                                  reach: drop, wire: line.map { ($0.0, $0.1) }, bulbs: own))
        }
        return out
    }

    // MARK: In the snow

    /// The sprig's place in `bulbs`: not a light.
    static let sprig = -1
    private var buried: Double { 2.4 * spec.size }      // how much of a bulb is under the snow

    /// Ends exactly at the window's edge. The lights are given as they stand on the bare edge.
    private func snowStrip(width: Double) -> LightStrip {
        let z = spec.size, side = Int((16 * z).rounded(.up)), h = Int((spec.y + 20 * z).rounded(.up))
        var bulbs: [(x: Double, y: Double, i: Int)] = [], together: Double?
        if spec.place == .corner {
            let x = width - 34 * z
            together = x
            bulbs = [(-0.0, 0.0, Self.sprig), (-19, 0, 1), (-9, -5, 0), (2, -1, 3), (12, -5, 4), (21, 0, 2)]
                .map { (x + $0.0 * z + Double(side), $0.1 * z + Double(h), $0.2) }
        } else {
            let len = width - 24 * unit, n = max(1, Int((len / spec.x).rounded()))
            bulbs = (0..<n).map { (12 * unit + len * (Double($0) + 0.5) / Double(n) + Double(side), Double(h), $0) }
        }
        return LightStrip(ox: -side, oy: -h, w: Int(width) + 2 * side, h: h, reach: 60 * unit, wire: [], bulbs: bulbs, inSnow: true, together: together)
    }

    /// How far a light stands above the edge where the snow is `snow` deep (pixels), and whether it's stuck in it.
    func stand(_ snow: Double) -> (up: Int, deep: Bool) {
        if spec.place == .dots { return (Int(snow.rounded()), false) }
        return snow < buried ? (0, false) : (Int((snow - buried).rounded()), true)
    }

    /// Brightness of `b`: the sprig doesn't blink.
    static func level(_ blink: LightBlink, bulb i: Int, _ t: Double) -> Int { i == sprig ? levels : level(blink, i, t) }

    /// Branches of the sprig: where from, where to, in art units.
    private static let branches: [(x0: Double, y0: Double, x1: Double, y1: Double)] = {
        var out: [(x0: Double, y0: Double, x1: Double, y1: Double)] = []
        for (a, len) in [(-2.95, 30.0), (-2.6, 24.0), (-0.2, 27.0), (-0.55, 22.0)] {
            let dx = cos(a), dy = sin(a) * 0.7
            out.append((0, 0, dx * len, dy * len))
            var q = 6.0
            while q < len {
                for u in [-0.65, 0.65] { out.append((dx * q, dy * q, dx * q + cos(a + u) * 7, dy * q + sin(a + u) * 5)) }
                q += 4
            }
        }
        return out
    }()

    /// A light that stands in the snow, or the sprig: a square with its foot in the middle.
    /// `deep`: with the snow that lies in front of its foot.
    func snowSprite(_ i: Int, _ l: Int, deep: Bool) -> (d: Int, px: [UInt32]) {
        let key = 1_000_000 + ((i == Self.sprig ? 900 : i % variety) * 16 + l) * 2 + (deep ? 1 : 0)
        if let s = sprites[key] { return s }
        let z = spec.size, lit = Double(l) / Double(Self.levels), d = square((0, 0, i)).d, mid = d / 2
        var px = [UInt32](repeating: 0, count: d * d)
        func blend(_ x: Int, _ y: Int, _ c: Int, _ a: Double) {
            guard a > 0, x >= 0, y >= 0, x < d, y < d else { return }
            px[y * d + x] = Self.over(Self.pack(c, min(1, a)), px[y * d + x])
        }
        func each(_ f: (Int, Int, Double, Double) -> Void) {      // x, y from the foot, in pixels
            for y in 0..<d { for x in 0..<d { f(x, y, Double(x) + 0.5 - Double(mid), Double(y) + 0.5 - Double(mid)) } }
        }
        func mound(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ glow: Int?) {
            each { x, y, X, Y in
                let ex = (X - cx * z) / (rx * z), ey = (Y - cy * z) / (ry * z), e = (ex * ex + ey * ey).squareRoot()
                let a = min(1, (1 - e) * ry * z + 0.5)
                guard a > 0 else { return }
                let far = (X * X + (Y + 2 * z) * (Y + 2 * z)).squareRoot() / (9 * z)
                blend(x, y, glow.map { Self.mix(spec.snow, $0, max(0, 0.5 * (1 - far)) * lit) } ?? spec.snow, a)
            }
        }
        func shine(_ colour: Int, _ cy: Double, _ r: Double, _ a: Double) {
            guard spec.glow else { return }
            each { x, y, X, Y in blend(x, y, colour, a * lit * (1 - (X * X + (Y + cy) * (Y + cy)).squareRoot() / (r * z))) }
        }
        if i == Self.sprig {
            for (ink, r) in [(0x174d36, 1.5), (0x2f8a57, 0.7)] {
                var cover = [Double](repeating: 0, count: d * d)
                for b in Self.branches {
                    let ax = b.x0 * z, ay = b.y0 * z, vx = (b.x1 - b.x0) * z, vy = (b.y1 - b.y0) * z
                    each { x, y, X, Y in
                        let t = max(0, min(1, ((X - ax) * vx + (Y - ay) * vy) / (vx * vx + vy * vy)))
                        let ex = X - ax - vx * t, ey = Y - ay - vy * t
                        cover[y * d + x] = max(cover[y * d + x], min(1, r * z + 0.5 - (ex * ex + ey * ey).squareRoot()))
                    }
                }
                for y in 0..<d { for x in 0..<d { blend(x, y, ink, cover[y * d + x]) } }
            }
            if deep { for m in [(-24.0, 11.0, 3.0), (-4, 14, 3.6), (18, 12, 3)] { mound(m.0, 1.5, m.1, m.2, nil) } }
        } else if spec.place == .dots {
            let n = max(2, Int((2.9 * z).rounded())), x0 = mid - n / 2
            shine(0xffb63e, Double(n) / 2, 7.6, 0.75)
            for y in (mid - n)..<mid { for x in x0..<(x0 + n) { blend(x, y, Self.mix(0xd99a3c, 0xfff3c4, lit), 1) } }
        } else {
            // Upside down, cap in the snow, but still lit from the upper left.
            let shape = i % heights.count, c = colours[i % colours.count], rows = heights[shape], (gy, gr) = glass
            let cy = rows - gy
            shine(c[2], cy * z, 12, 0.42)
            let n = Int((rows * z / Double(cell)).rounded(.up)) + 1, half = Int((5 * z / Double(cell)).rounded(.up))
            func at(_ x: Int, _ y: Int) -> Int { Self.part(spec.style, rows, (Double(x) + 0.5) * Double(cell) / z, (Double(y) + 0.5) * Double(cell) / z) }
            for y in -1...n {                               // y: up from the foot
                for x in -half..<half {
                    let X = (Double(x) + 0.5) * Double(cell) / z, up = (Double(y) + 0.5) * Double(cell) / z
                    var ink: Int?
                    switch at(x, y) {
                    case 1: ink = spec.style == .baubles ? (X < 0 ? 0xf8dc82 : 0xbe8c32) : (X < -0.35 ? 0x7aa070 : 0x426448)
                    case 2:
                        let Y = gy - up, narrow = spec.style == .icicles || spec.style == .slim   // Y: down from the middle of the glass
                        let hx = X + gr * 0.36, hy = (Y + gr * 0.42) * (narrow ? 0.45 : 1), v = (X * 0.62 + Y * 0.55) / gr
                        let bright = (hx * hx + hy * hy).squareRoot() < gr * 0.27
                        ink = Self.dim(c[bright ? 0 : v < -0.42 ? 1 : v < 0.3 ? 2 : 3], 0.35 + 0.65 * lit)
                    default:
                        if spec.outline, at(x - 1, y) == 2 || at(x + 1, y) == 2 || at(x, y - 1) == 2 || at(x, y + 1) == 2 { ink = Self.scale(c[4], 0.35 + 0.2 * lit) }
                    }
                    guard let ink else { continue }
                    for py in 1...cell { for qx in 0..<cell { blend(mid + x * cell + qx, mid - y * cell - py, ink, 1) } }
                }
            }
            if deep { mound(0, 2, 6.4, 4, spec.glow ? c[2] : nil) }
        }
        sprites[key] = (d, px)
        return (d, px)
    }

    private static func mix(_ a: Int, _ b: Int, _ f: Double) -> Int {
        [16, 8, 0].reduce(0) { let p = Double((a >> $1) & 255), q = Double((b >> $1) & 255); return $0 | Int(p + (q - p) * f) << $1 }
    }

    /// A smooth thin line, as pixels.
    private func dots(_ line: [(x: Double, y: Double)]) -> [(x: Int, y: Int, a: Double)] {
        let r = 0.5 * unit
        var at: [Int: Int] = [:], out: [(x: Int, y: Int, a: Double)] = []
        for k in 1..<max(1, line.count) {
            let a = line[k - 1], b = line[k]
            let m = max(1, Int(max(abs(b.0 - a.0), abs(b.1 - a.1)) * 2))
            for q in 0..<m {
                let f = Double(q) / Double(m)
                let x = a.0 + (b.0 - a.0) * f, y = a.1 + (b.1 - a.1) * f
                for py in Int((y - r - 0.5).rounded(.down))...Int((y + r + 0.5).rounded(.down)) {
                    for px in Int((x - r - 0.5).rounded(.down))...Int((x + r + 0.5).rounded(.down)) {
                        let ex = Double(px) + 0.5 - x, ey = Double(py) + 0.5 - y
                        let c = min(1, r + 0.5 - (ex * ex + ey * ey).squareRoot())
                        guard c > 0 else { continue }
                        let key = (py + 10000) * 100000 + px + 10000
                        if let i = at[key] { out[i].a = max(out[i].a, c) } else { at[key] = out.count; out.append((px, py, c)) }
                    }
                }
            }
        }
        return out
    }

    // MARK: Drawing

    /// `snow`: how deep the snow is at each light, pixels.
    func draw(_ s: LightStrip, levels: [Int], snow: [Double] = [], into px: UnsafeMutablePointer<UInt32>, stride: Int) {
        for y in 0..<s.h { (px + y * stride).update(repeating: 0, count: s.w) }
        for d in dots(s.wire) where d.x >= 0 && d.x < s.w && d.y >= 0 && d.y < s.h { px[d.y * stride + d.x] = Self.pack(Self.wireColour, d.a) }
        for (k, (b, l)) in zip(s.bulbs, levels).enumerated() {
            let stand = s.inSnow ? self.stand(k < snow.count ? snow[k] : 0) : (0, false)
            let sp = s.inSnow ? snowSprite(b.i, l, deep: stand.1) : sprite(b.i, l), d = sp.d, q = square(b), (x0, y0) = (q.x, q.y - stand.0)
            sp.px.withUnsafeBufferPointer { src in
                for y in max(0, -y0)..<max(0, -y0, min(d, s.h - y0)) {
                    for x in max(0, -x0)..<max(0, -x0, min(d, s.w - x0)) {
                        let c = src[y * d + x], a = c >> 24
                        if a == 0 { continue }
                        let at = (y0 + y) * stride + x0 + x
                        px[at] = a == 255 ? c : Self.over(c, px[at])
                    }
                }
            }
        }
    }

    /// Where the picture of a light hanging at (x, y) goes.
    private func corner(_ x: Double, _ y: Double, _ d: Int) -> (Int, Int) {
        if spec.place.inSnow { return (Int(x.rounded(.down)) - d / 2, Int(y.rounded(.down)) - d / 2) }
        return (Int(x.rounded(.down)) - d / 2, Int((y + tallest / 2).rounded(.down)) - d / 2)
    }

    /// The pixels light `b` takes up.
    func square(_ b: (x: Double, y: Double, i: Int)) -> (x: Int, y: Int, d: Int) {
        let d = 2 * Int((b.i == Self.sprig ? 38 * spec.size : reach).rounded(.up)) + 2, c = corner(b.x, b.y, d)
        return (c.0, c.1, d)
    }

    /// The number of lights after which they look the same again.
    var variety: Int { heights.count * colours.count }

    private static func over(_ c: UInt32, _ p: UInt32) -> UInt32 {
        let k = 256 - (c >> 24)
        let rb = (((p & 0xff00ff) * k) >> 8) & 0xff00ff, ag = (((p >> 8) & 0xff00ff) * k) & 0xff00ff00
        return c &+ (rb | ag)
    }

    /// Light `i` at brightness `l` with its glow: a square, with the light hanging from `tallest / 2` above the middle.
    func sprite(_ i: Int, _ l: Int) -> (d: Int, px: [UInt32]) {
        let shape = i % heights.count, colour = i % colours.count
        let key = (shape * 16 + colour) * 16 + l
        if let s = sprites[key] { return s }
        let c = colours[colour], z = spec.size, lit = Double(l) / Double(Self.levels), (gy, gr) = glass
        let d = 2 * Int(reach.rounded(.up)) + 2, mid = d / 2
        var px = [UInt32](repeating: 0, count: d * d)
        let y0 = mid - Int((tallest / 2).rounded())         // where it hangs from
        func fill(_ x: Int, _ y: Int, _ colour: UInt32) {
            for py in max(0, y)..<max(0, y, min(d, y + cell)) { for qx in max(0, x)..<max(0, x, min(d, x + cell)) { px[py * d + qx] = colour } }
        }
        if spec.glow, l > 4 {
            // Three steps of light around it, in the same pixels as the light.
            let rad = (spec.style == .fairy ? 4.5 : 7.1) * z, m = max(2, Int((rad / Double(cell)).rounded(.up))), cy = y0 + Int((gy * z).rounded())
            for a in -m..<m {
                for b in -m..<m {
                    let r = ((Double(a) + 0.5) * (Double(a) + 0.5) + (Double(b) + 0.5) * (Double(b) + 0.5)).squareRoot() / Double(m)
                    if r < 0.92 { fill(mid + b * cell, cy + a * cell, Self.pack(c[2], (r < 0.45 ? 0.34 : r < 0.7 ? 0.2 : 0.09) * lit)) }
                }
            }
        }
        // The light itself, shaded in five steps and lit from the upper left.
        let n = Int((8 * z / Double(cell)).rounded()), w = n + 4, u = 8 / Double(n), rows = heights[shape]
        func at(_ x: Int, _ y: Int) -> Int { Self.part(spec.style, rows, (Double(x) + 0.5 - Double(w) / 2) * u, (Double(y) - 0.5) * u) }
        for y in 0..<(n + 3) {
            for x in 0..<w {
                let X = (Double(x) + 0.5 - Double(w) / 2) * u, Y = (Double(y) - 0.5) * u
                var ink: Int?
                switch at(x, y) {
                case 1: ink = spec.style == .baubles ? (X < 0 ? 0xf8dc82 : 0xbe8c32) : (X < -0.35 ? 0x7aa070 : 0x426448)
                case 2:
                    let narrow = spec.style == .icicles || spec.style == .slim
                    let hx = X + gr * 0.36, hy = (Y - gy + gr * 0.42) * (narrow ? 0.45 : 1)
                    let v = (X * 0.62 + (Y - gy) * 0.55) / gr, shine = (hx * hx + hy * hy).squareRoot() < gr * 0.27
                    var s = shine ? 0 : v < -0.42 ? 1 : v < 0.3 ? 2 : v < 0.74 ? 3 : 4
                    if spec.style == .baubles, !shine, abs(Y - gy - 0.2 - 0.07 * X * X) < 0.36 { s = max(0, s - 1) }     // a band
                    if n < 10, s == 4 { s = 3 }
                    ink = Self.dim(c[s], lit)
                default:
                    if spec.outline, at(x - 1, y) == 2 || at(x + 1, y) == 2 || at(x, y - 1) == 2 || at(x, y + 1) == 2 { ink = Self.scale(c[4], 0.35 + 0.2 * lit) }
                }
                if let ink { fill(mid - w * cell / 2 + x * cell, y0 + (y - 1) * cell, Self.pack(ink, 1)) }
            }
        }
        sprites[key] = (d, px)
        return (d, px)
    }

    private static func pack(_ c: Int, _ a: Double) -> UInt32 {
        func ch(_ s: Int) -> UInt32 { UInt32(Double((c >> s) & 255) * a) }
        return UInt32(255 * a) << 24 | ch(16) << 16 | ch(8) << 8 | ch(0)
    }

    /// The glass of a light that isn't fully lit.
    private static func dim(_ c: Int, _ l: Double) -> Int {
        let k = 0.34 + 0.66 * l
        func ch(_ s: Int, _ off: Double) -> Int { Int(off + (Double((c >> s) & 255) - off) * k) << s }
        return ch(16, 30) | ch(8, 34) | ch(0, 42)
    }

    private static func scale(_ c: Int, _ k: Double) -> Int {
        [16, 8, 0].reduce(0) { $0 | Int(Double((c >> $1) & 255) * k) << $1 }
    }
}
