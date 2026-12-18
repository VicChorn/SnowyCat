// Draws a comparison sheet: fireplace + black cat, in pixel-art and smooth-vector styles.
// Usage: swift scripts/style_samples.swift out.png
import AppKit

let W = 1600, H = 1040
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "style-samples.png"

func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ns = NSGraphicsContext(bitmapImageRep: rep)!
let cg = ns.cgContext
cg.translateBy(x: 0, y: CGFloat(H)); cg.scaleBy(x: 1, y: -1)        // y-down from here on
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

// MARK: Background
let space = CGColorSpaceCreateDeviceRGB()
let bg = CGGradient(colorsSpace: space, colors: [hex(0x0b1226), hex(0x1b2748)] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(bg, start: .zero, end: CGPoint(x: 0, y: H), options: [])
var seed: UInt64 = 7
func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
for _ in 0..<160 {
    let r = 1 + rnd() * 3
    cg.setFillColor(hex(0xffffff, 0.25 + rnd() * 0.5))
    cg.fillEllipse(in: CGRect(x: rnd() * CGFloat(W), y: rnd() * CGFloat(H), width: r, height: r))
}
cg.setStrokeColor(hex(0xffffff, 0.12)); cg.setLineWidth(2)
cg.move(to: CGPoint(x: 800, y: 110)); cg.addLine(to: CGPoint(x: 800, y: 1000)); cg.strokePath()

func label(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, alpha: CGFloat = 1, center: Bool = true) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: .semibold),
                                                .foregroundColor: NSColor(white: 1, alpha: alpha)]
    let str = NSAttributedString(string: s, attributes: attrs)
    let w = str.size().width
    str.draw(at: CGPoint(x: center ? x - w / 2 : x, y: y))
}
label("A · Pixel art", 400, 40, size: 34)
label("B · Smooth vector", 1200, 40, size: 34)
label("Crisp retro pixels, scaled up. Easy to animate frame by frame.", 400, 88, size: 16, alpha: 0.6)
label("Soft gradients and curves. Closer to the video's painted look.", 1200, 88, size: 16, alpha: 0.6)

// MARK: Pixel art helpers
func drawGrid(_ rows: [String], palette: [Character: CGColor], x: CGFloat, y: CGFloat, px: CGFloat) {
    for (r, row) in rows.enumerated() {
        for (c, ch) in row.enumerated() {
            guard let col = palette[ch] else { continue }
            cg.setFillColor(col)
            cg.fill(CGRect(x: x + CGFloat(c) * px, y: y + CGFloat(r) * px, width: px, height: px))
        }
    }
}

// MARK: A1 · Pixel fireplace (36 × 30)
func pixelFireplace() -> [String] {
    let w = 36, h = 30
    var g = Array(repeating: Array(repeating: Character("."), count: w), count: h)
    for y in 0..<h { for x in 0..<w {
        if y <= 2 { g[y][x] = y == 0 ? "m" : "M" }                         // mantel
        else if y >= 28 { g[y][x] = y == 28 ? "S" : "s" }                  // hearth
        else if x >= 2 && x < w - 2 {                                       // brick body
            let row = (y - 3) / 3, inRow = (y - 3) % 3
            let off = row % 2 == 0 ? 0 : 3
            g[y][x] = (inRow == 2 || (x + off) % 6 == 0) ? "q" : "r"
        }
    }}
    // outline mantel ends
    for y in 0...2 { g[y][0] = "K"; g[y][w - 1] = "K" }
    // opening with an arched top
    for y in 9...27 {
        let (a, b) = y == 9 ? (12, 23) : (y == 10 ? (10, 25) : (8, 27))
        for x in a...b { g[y][x] = y > 22 ? "d" : "D" }
        if y >= 11 { g[y][7] = "K"; g[y][28] = "K" }
    }
    // flames: three tongues, three nested colours
    let tongues: [(c: Double, h: Double, w: Double)] = [(13.5, 7, 3.6), (18, 11, 4.2), (22.5, 6.5, 3.4)]
    func height(_ x: Double, _ hs: Double, _ ws: Double) -> Double {
        tongues.map { t in let d = abs(x - t.c) / (t.w * ws); return d < 1 ? t.h * hs * (1 - d * d) : 0 }.max()!
    }
    for x in 9...26 {
        let xd = Double(x)
        for y in 10...24 {
            let d = Double(24 - y)
            if d < height(xd, 0.42, 0.4) { g[y][x] = "W" }
            else if d < height(xd, 0.7, 0.68) { g[y][x] = "Y" }
            else if d < height(xd, 1, 1) { g[y][x] = "F" }
        }
    }
    // logs
    for x in 10...25 { g[25][x] = "L"; g[26][x] = "L" }
    for x in 12...23 { g[24][x] = "L" }
    g[25][10] = "l"; g[26][10] = "l"; g[25][25] = "l"; g[26][25] = "l"; g[24][12] = "l"; g[24][23] = "l"
    for x in 9...26 { g[27][x] = "e" }                                     // embers
    for x in stride(from: 10, through: 25, by: 3) { g[27][x] = "Y" }
    // stockings
    for (sx, col) in [(9, "R"), (24, "G")] as [(Int, Character)] {
        for y in 3...6 { for x in sx...(sx + 2) { g[y][x] = col == "R" ? "R" : "g" } }
        g[3][sx] = "w"; g[3][sx + 1] = "w"; g[3][sx + 2] = "w"
        for x in sx...(sx + 4) { g[7][x] = col == "R" ? "R" : "g" }
        for x in (sx + 1)...(sx + 4) { g[8][x] = col == "R" ? "R" : "g" }
    }
    return g.map { String($0) }
}
let firePalette: [Character: CGColor] = [
    "K": hex(0x1a0f0c), "m": hex(0x9a6a40), "M": hex(0x6b4226), "S": hex(0x9a94a2), "s": hex(0x6e6878),
    "r": hex(0xa24c3a), "q": hex(0x5e2e26), "D": hex(0x1c1012), "d": hex(0x3e1c14),
    "F": hex(0xf07a20), "Y": hex(0xffc43a), "W": hex(0xfff3c0), "L": hex(0x5a3820), "l": hex(0xc89a64),
    "e": hex(0xb8401c), "R": hex(0xc8323a), "g": hex(0x2f8a4a), "w": hex(0xf4f4f4),
]
// glow behind the pixel fire
let glow = CGGradient(colorsSpace: space, colors: [hex(0xff9a40, 0.35), hex(0xff9a40, 0)] as CFArray, locations: [0, 1])!
cg.drawRadialGradient(glow, startCenter: CGPoint(x: 400, y: 420), startRadius: 0, endCenter: CGPoint(x: 400, y: 420), endRadius: 300, options: [])
drawGrid(pixelFireplace(), palette: firePalette, x: 400 - 18 * 10, y: 150, px: 10)

// MARK: A2 · Pixel black cat (mirrored half + tail)
let catHalf = [
    "...KK.......",
    "...KBK......",
    "..KBIBK.....",
    "..KBIIBK....",
    "..KBIIBBKKKK",
    ".KBBBBBBBBBB",
    ".KBBBBBBBBBB",
    ".KBBHHBBBBBB",
    "KBBBKKKBBBBB",
    "KBBKEWEKBBBB",
    "KBBKEPEKBBBB",
    "KBBKEPEKBBBN",
    ".KBBKEKBBBBK",
    ".KBBBBBBBBKB",
    "..KBBBBBBBBB",
    "...KRRRRRRRR",
    "...KBBBBBBBG",
    "..KBBBBBBBBB",
    "..KBHBBBBBBB",
    ".KBHBBBBBBBB",
    ".KBHBBBBBBBB",
    ".KBBBBBBBBBB",
    "KBBBBBBBBBBB",
    "KBBBBBKBBBBB",
    "KBBBBBKBBBBB",
    "KBHHBBKBBBBB",
    ".KKKKKKKKKKK",
]
var catRows = catHalf.map { half -> String in
    let right = String(half.reversed().map { $0 == "W" ? "E" : $0 })
    return half.replacingOccurrences(of: "W", with: "E") + right + "......"
}
// eye shine on the upper-left of each eye
func setPx(_ r: Int, _ c: Int, _ ch: Character) {
    var a = Array(catRows[r]); a[c] = ch; catRows[r] = String(a)
}
setPx(9, 4, "W"); setPx(9, 19, "W")
// tail curling up the right side
let tail: [(Int, [Int])] = [(13, [26, 27]), (14, [25, 28]), (15, [25, 28]), (16, [25, 28]), (17, [25, 28]),
                            (18, [24, 27]), (19, [24, 27]), (20, [24, 27]), (21, [24, 27]), (22, [24, 27]),
                            (23, [24, 27]), (24, [24, 27]), (25, [24, 27])]
for (r, edges) in tail {
    for c in edges[0]...edges[1] { setPx(r, c, (c == edges[0] || c == edges[1]) ? "K" : "B") }
}
setPx(26, 24, "K"); setPx(26, 25, "K"); setPx(26, 26, "K"); setPx(13, 26, "K"); setPx(13, 27, "K")
setPx(14, 26, "B"); setPx(14, 27, "B")
let catPalette: [Character: CGColor] = [
    "K": hex(0x0b0a10), "B": hex(0x2a2833), "H": hex(0x45424f), "I": hex(0x6a3e52), "E": hex(0xb6dc4e),
    "P": hex(0x0b0a10), "W": hex(0xffffff), "N": hex(0xe68aa2), "R": hex(0xc8323a), "G": hex(0xf2c14e),
]
// little snow ground for both cats
cg.setFillColor(hex(0xeef3ff, 0.9))
cg.fillEllipse(in: CGRect(x: 180, y: 922, width: 440, height: 46))
cg.fillEllipse(in: CGRect(x: 980, y: 922, width: 440, height: 46))
drawGrid(catRows, palette: catPalette, x: 400 - 12 * 10, y: 940 - 27 * 10, px: 10)
label("Black cat (she)", 400, 985, size: 18, alpha: 0.75)
label("Black cat (she)", 1200, 985, size: 18, alpha: 0.75)
label("Fireplace", 400, 470, size: 18, alpha: 0.75)
label("Fireplace", 1200, 470, size: 18, alpha: 0.75)

// MARK: B1 · Vector fireplace
func vectorFireplace(ox: CGFloat, oy: CGFloat) {
    cg.saveGState(); cg.translateBy(x: ox, y: oy)
    // warm glow
    cg.drawRadialGradient(glow, startCenter: CGPoint(x: 0, y: 220), startRadius: 0, endCenter: CGPoint(x: 0, y: 220), endRadius: 320, options: [])
    // stone surround
    let body = CGPath(roundedRect: CGRect(x: -165, y: 30, width: 330, height: 250), cornerWidth: 14, cornerHeight: 14, transform: nil)
    cg.addPath(body); cg.clip()
    let stone = CGGradient(colorsSpace: space, colors: [hex(0x8c8494), hex(0x5c5664)] as CFArray, locations: [0, 1])!
    cg.drawLinearGradient(stone, start: CGPoint(x: 0, y: 30), end: CGPoint(x: 0, y: 280), options: [])
    // soft stones
    var s2: UInt64 = 3
    func r2() -> CGFloat { s2 = s2 &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(s2 >> 33) / CGFloat(1 << 31) }
    for row in 0..<6 { for col in 0..<6 {
        let x = -165 + CGFloat(col) * 60 + (row % 2 == 0 ? 0 : -30) + r2() * 6
        let y = 32 + CGFloat(row) * 42 + r2() * 4
        cg.setFillColor(hex(0xffffff, 0.04 + r2() * 0.05))
        cg.addPath(CGPath(roundedRect: CGRect(x: x + 3, y: y + 3, width: 54, height: 36), cornerWidth: 12, cornerHeight: 12, transform: nil))
        cg.fillPath()
    }}
    cg.resetClip()
    // opening (arched)
    let open = CGMutablePath()
    open.move(to: CGPoint(x: -105, y: 270)); open.addLine(to: CGPoint(x: -105, y: 150))
    open.addCurve(to: CGPoint(x: 105, y: 150), control1: CGPoint(x: -105, y: 70), control2: CGPoint(x: 105, y: 70))
    open.addLine(to: CGPoint(x: 105, y: 270)); open.closeSubpath()
    cg.saveGState(); cg.addPath(open); cg.clip()
    let inside = CGGradient(colorsSpace: space, colors: [hex(0x7a2e14), hex(0x2a1210), hex(0x140a0c)] as CFArray, locations: [0, 0.55, 1])!
    cg.drawRadialGradient(inside, startCenter: CGPoint(x: 0, y: 260), startRadius: 0, endCenter: CGPoint(x: 0, y: 260), endRadius: 190, options: [])
    // flames
    func flame(_ cx: CGFloat, _ h: CGFloat, _ w: CGFloat, _ colors: [CGColor]) {
        let p = CGMutablePath(); let base: CGFloat = 248
        p.move(to: CGPoint(x: cx - w, y: base))
        p.addCurve(to: CGPoint(x: cx + w * 0.1, y: base - h), control1: CGPoint(x: cx - w * 1.2, y: base - h * 0.45), control2: CGPoint(x: cx - w * 0.3, y: base - h * 0.7))
        p.addCurve(to: CGPoint(x: cx + w, y: base), control1: CGPoint(x: cx + w * 0.5, y: base - h * 0.65), control2: CGPoint(x: cx + w * 1.25, y: base - h * 0.4))
        p.closeSubpath()
        cg.saveGState(); cg.addPath(p); cg.clip()
        let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.5, 1])!
        cg.drawLinearGradient(g, start: CGPoint(x: 0, y: base), end: CGPoint(x: 0, y: base - h), options: [])
        cg.restoreGState()
    }
    let outer = [hex(0xff6a10), hex(0xff8a20), hex(0xff5a10, 0.0)]
    let mid = [hex(0xffd04a), hex(0xffb030), hex(0xff9020, 0.0)]
    let core = [hex(0xfffbe0), hex(0xfff0a0), hex(0xffe080, 0.0)]
    flame(-42, 95, 34, outer); flame(8, 140, 44, outer); flame(52, 90, 32, outer)
    flame(-38, 62, 22, mid); flame(8, 100, 30, mid); flame(48, 58, 20, mid)
    flame(-34, 34, 12, core); flame(8, 58, 16, core); flame(44, 30, 11, core)
    // logs
    for (x, y, w, a) in [(-80.0, 246.0, 150.0, -0.08), (-60.0, 250.0, 150.0, 0.09)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        cg.saveGState(); cg.translateBy(x: x + w / 2, y: y + 9); cg.rotate(by: a)
        cg.setFillColor(hex(0x5a3820))
        cg.addPath(CGPath(roundedRect: CGRect(x: -w / 2, y: -9, width: w, height: 18), cornerWidth: 9, cornerHeight: 9, transform: nil)); cg.fillPath()
        cg.setFillColor(hex(0xc89a64)); cg.fillEllipse(in: CGRect(x: w / 2 - 12, y: -8, width: 13, height: 16))
        cg.setFillColor(hex(0x7a4c2c, 0.6)); cg.fill(CGRect(x: -w / 2 + 14, y: -2, width: w - 40, height: 2))
        cg.restoreGState()
    }
    cg.setFillColor(hex(0xff7a20, 0.8)); cg.fill(CGRect(x: -105, y: 262, width: 210, height: 8))
    cg.restoreGState()
    // mantel
    let mantel = CGGradient(colorsSpace: space, colors: [hex(0xa87448), hex(0x6b4226)] as CFArray, locations: [0, 1])!
    cg.saveGState()
    cg.addPath(CGPath(roundedRect: CGRect(x: -185, y: 6, width: 370, height: 30), cornerWidth: 8, cornerHeight: 8, transform: nil)); cg.clip()
    cg.drawLinearGradient(mantel, start: CGPoint(x: 0, y: 6), end: CGPoint(x: 0, y: 36), options: [])
    cg.restoreGState()
    cg.setFillColor(hex(0x000000, 0.25)); cg.fill(CGRect(x: -165, y: 36, width: 330, height: 6))
    // hearth
    cg.setFillColor(hex(0x9a94a2))
    cg.addPath(CGPath(roundedRect: CGRect(x: -190, y: 276, width: 380, height: 22), cornerWidth: 6, cornerHeight: 6, transform: nil)); cg.fillPath()
    // stockings
    func stocking(_ x: CGFloat, _ col: CGColor) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x, y: 40)); p.addLine(to: CGPoint(x: x + 26, y: 40)); p.addLine(to: CGPoint(x: x + 26, y: 82))
        p.addCurve(to: CGPoint(x: x + 8, y: 100), control1: CGPoint(x: x + 44, y: 86), control2: CGPoint(x: x + 30, y: 104))
        p.addCurve(to: CGPoint(x: x, y: 82), control1: CGPoint(x: x - 2, y: 98), control2: CGPoint(x: x, y: 90))
        p.closeSubpath()
        cg.setFillColor(col); cg.addPath(p); cg.fillPath()
        cg.setFillColor(hex(0xf6f6f6))
        cg.addPath(CGPath(roundedRect: CGRect(x: x - 3, y: 36, width: 32, height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil)); cg.fillPath()
    }
    stocking(-120, hex(0xc8323a)); stocking(92, hex(0x2f8a4a))
    cg.restoreGState()
}
vectorFireplace(ox: 1200, oy: 150)

// MARK: B2 · Vector black cat (box 380 × 420, centre x = 190)
func vectorCat(ox: CGFloat, oy: CGFloat) {
    cg.saveGState(); cg.translateBy(x: ox, y: oy)
    let fur = hex(0x24222c), rim = hex(0x4a4858)
    // tail
    cg.setLineCap(.round); cg.setLineWidth(26); cg.setStrokeColor(fur)
    cg.move(to: CGPoint(x: 240, y: 395))
    cg.addCurve(to: CGPoint(x: 315, y: 250), control1: CGPoint(x: 330, y: 395), control2: CGPoint(x: 345, y: 300))
    cg.strokePath()
    // body
    let bodyPath = CGMutablePath()
    bodyPath.move(to: CGPoint(x: 135, y: 215))
    bodyPath.addCurve(to: CGPoint(x: 112, y: 405), control1: CGPoint(x: 95, y: 270), control2: CGPoint(x: 92, y: 380))
    bodyPath.addLine(to: CGPoint(x: 268, y: 405))
    bodyPath.addCurve(to: CGPoint(x: 245, y: 215), control1: CGPoint(x: 288, y: 380), control2: CGPoint(x: 285, y: 270))
    bodyPath.closeSubpath()
    cg.addPath(bodyPath); cg.setFillColor(fur); cg.fillPath()
    // rim light on the body (moonlight from the left)
    cg.saveGState(); cg.addPath(bodyPath); cg.clip()
    let rimG = CGGradient(colorsSpace: space, colors: [rim, hex(0x24222c, 0)] as CFArray, locations: [0, 1])!
    cg.drawLinearGradient(rimG, start: CGPoint(x: 100, y: 0), end: CGPoint(x: 150, y: 0), options: [])
    cg.restoreGState()
    // paws
    cg.setFillColor(hex(0x2c2a35))
    cg.fillEllipse(in: CGRect(x: 138, y: 385, width: 48, height: 28))
    cg.fillEllipse(in: CGRect(x: 194, y: 385, width: 48, height: 28))
    cg.setStrokeColor(hex(0x16151c)); cg.setLineWidth(2)
    for px in [150.0, 162.0, 206.0, 218.0] as [CGFloat] { cg.move(to: CGPoint(x: px + 4, y: 400)); cg.addLine(to: CGPoint(x: px + 4, y: 410)) }
    cg.strokePath()
    // ears
    func ear(_ pts: [CGPoint], _ inner: [CGPoint]) {
        cg.setFillColor(fur); cg.setStrokeColor(fur); cg.setLineWidth(12); cg.setLineJoin(.round)
        cg.addLines(between: pts); cg.closePath(); cg.drawPath(using: .fillStroke)
        cg.setFillColor(hex(0x6a3e52)); cg.addLines(between: inner); cg.closePath(); cg.fillPath()
    }
    ear([CGPoint(x: 105, y: 130), CGPoint(x: 118, y: 38), CGPoint(x: 172, y: 82)],
        [CGPoint(x: 120, y: 112), CGPoint(x: 126, y: 60), CGPoint(x: 156, y: 86)])
    ear([CGPoint(x: 275, y: 130), CGPoint(x: 262, y: 38), CGPoint(x: 208, y: 82)],
        [CGPoint(x: 260, y: 112), CGPoint(x: 254, y: 60), CGPoint(x: 224, y: 86)])
    // head
    let head = CGPath(ellipseIn: CGRect(x: 92, y: 68, width: 196, height: 160), transform: nil)
    cg.addPath(head); cg.setFillColor(fur); cg.fillPath()
    cg.saveGState(); cg.addPath(head); cg.clip()
    cg.drawRadialGradient(CGGradient(colorsSpace: space, colors: [hex(0x55526a, 0.55), hex(0x24222c, 0)] as CFArray, locations: [0, 1])!,
                          startCenter: CGPoint(x: 150, y: 95), startRadius: 0, endCenter: CGPoint(x: 150, y: 95), endRadius: 110, options: [])
    cg.restoreGState()
    // eyes
    for ex in [132.0, 206.0] as [CGFloat] {
        let eye = CGPath(ellipseIn: CGRect(x: ex, y: 130, width: 42, height: 32), transform: nil)
        cg.saveGState(); cg.addPath(eye); cg.clip()
        cg.drawLinearGradient(CGGradient(colorsSpace: space, colors: [hex(0xd8f070), hex(0x8cbc30)] as CFArray, locations: [0, 1])!,
                              start: CGPoint(x: 0, y: 130), end: CGPoint(x: 0, y: 162), options: [])
        cg.restoreGState()
        cg.setFillColor(hex(0x0b0a10)); cg.fillEllipse(in: CGRect(x: ex + 16, y: 132, width: 10, height: 28))
        cg.setFillColor(hex(0xffffff, 0.9)); cg.fillEllipse(in: CGRect(x: ex + 9, y: 136, width: 7, height: 7))
    }
    // nose + mouth
    cg.setFillColor(hex(0xe68aa2))
    cg.addLines(between: [CGPoint(x: 182, y: 176), CGPoint(x: 198, y: 176), CGPoint(x: 190, y: 186)]); cg.closePath(); cg.fillPath()
    cg.setStrokeColor(hex(0x0e0d14)); cg.setLineWidth(2.5); cg.setLineCap(.round)
    cg.move(to: CGPoint(x: 190, y: 186)); cg.addLine(to: CGPoint(x: 190, y: 192))
    cg.addQuadCurve(to: CGPoint(x: 178, y: 196), control: CGPoint(x: 185, y: 199))
    cg.move(to: CGPoint(x: 190, y: 192)); cg.addQuadCurve(to: CGPoint(x: 202, y: 196), control: CGPoint(x: 195, y: 199))
    cg.strokePath()
    // whiskers
    cg.setStrokeColor(hex(0xd0d4e0, 0.55)); cg.setLineWidth(1.5)
    for (dy, ty) in [(0.0, -8.0), (6.0, 2.0), (12.0, 12.0)] as [(CGFloat, CGFloat)] {
        cg.move(to: CGPoint(x: 160, y: 182 + dy)); cg.addQuadCurve(to: CGPoint(x: 92, y: 180 + ty), control: CGPoint(x: 125, y: 178 + dy))
        cg.move(to: CGPoint(x: 220, y: 182 + dy)); cg.addQuadCurve(to: CGPoint(x: 288, y: 180 + ty), control: CGPoint(x: 255, y: 178 + dy))
    }
    cg.strokePath()
    // collar + bell
    cg.setStrokeColor(hex(0xc8323a)); cg.setLineWidth(11)
    cg.move(to: CGPoint(x: 130, y: 218)); cg.addQuadCurve(to: CGPoint(x: 250, y: 218), control: CGPoint(x: 190, y: 246)); cg.strokePath()
    cg.drawRadialGradient(CGGradient(colorsSpace: space, colors: [hex(0xfff0b0), hex(0xf2c14e), hex(0xb8862a)] as CFArray, locations: [0, 0.5, 1])!,
                          startCenter: CGPoint(x: 186, y: 238), startRadius: 0, endCenter: CGPoint(x: 190, y: 242), endRadius: 12, options: [])
    cg.setFillColor(hex(0x6a4a14)); cg.fill(CGRect(x: 184, y: 245, width: 12, height: 2))
    cg.restoreGState()
}
vectorCat(ox: 1010, oy: 520)

let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
