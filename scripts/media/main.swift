// Renders the README animations (docs/media/*.gif) straight from the app's own pixel art,
// on a plain winter background: no screen recording, nothing from your desktop.
// Usage: ./scripts/make_media.sh   (compiles this together with the art sources)
import AppKit
import ImageIO
import UniformTypeIdentifiers

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/media"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

// MARK: - Drawing helpers (y down, pixels)

func rgb(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
}

final class Canvas {
    let w: Int, h: Int
    let ctx: CGContext
    init(_ w: Int, _ h: Int) {
        self.w = w; self.h = h
        ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .none
    }
    func fill(_ r: CGRect, _ c: CGColor) { ctx.setFillColor(c); ctx.fill(r) }
    /// A CGImage, upright, nearest-neighbour scaled.
    func image(_ img: CGImage, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, alpha: CGFloat = 1) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: x, y: y + h); ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }
    func text(_ s: String, centreX: CGFloat, y: CGFloat, size: CGFloat = 20, alpha: CGFloat = 0.95) {
        let ns = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
        let shadow = NSShadow(); shadow.shadowColor = NSColor(white: 0, alpha: 0.55); shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let str = NSAttributedString(string: s, attributes: [.font: rounded, .foregroundColor: NSColor(white: 1, alpha: alpha), .shadow: shadow])
        str.draw(at: CGPoint(x: centreX - str.size().width / 2, y: y))
        NSGraphicsContext.restoreGraphicsState()
    }
    func make() -> CGImage { ctx.makeImage()! }
}

/// Draws a pixel grid pixel by pixel (whole-pixel edges, like the app's fractional scaling).
func drawGrid(_ c: Canvas, _ g: PixelGrid, _ palette: [Character: UInt32], x: CGFloat, bottom: CGFloat, scale s: CGFloat) {
    let top = bottom - CGFloat(g.h) * s
    for yy in 0..<g.h {
        let y0 = (top + CGFloat(yy) * s).rounded(.down), y1 = (top + CGFloat(yy + 1) * s).rounded(.down)
        for xx in 0..<g.w {
            let ch = g[xx, yy]
            guard ch != ".", let v = palette[ch] else { continue }
            let x0 = (x + CGFloat(xx) * s).rounded(.down), x1 = (x + CGFloat(xx + 1) * s).rounded(.down)
            c.fill(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), rgb(v))
        }
    }
}

let lana: PetSpecies = Cat.lana, tory: PetSpecies = Cat.tory, biscuit: PetSpecies = Corgi(), bear: PetSpecies = Bear()

struct Pet {
    let sp: PetSpecies
    let s: CGFloat
    init(_ sp: PetSpecies, base: CGFloat) { self.sp = sp; s = base * CGFloat(sp.sizeFactor) }
    var w: CGFloat { CGFloat(sp.canvasSize.w) * s }
    var h: CGFloat { CGFloat(sp.canvasSize.h) * s }
    func frame(_ a: PetAction, _ t: Double) -> Int {
        let anim = sp.animations[a] ?? PetAnimation(frames: 1, fps: 1)
        return Int(t * anim.fps) % anim.frames
    }
    func draw(_ c: Canvas, _ a: PetAction, t: Double, x: CGFloat, bottom: CGFloat, right: Bool = true,
              frame: Int? = nil, blink: Bool = false) {
        var g = sp.draw(a, frame: frame ?? self.frame(a, t), mods: PetMods(blink: blink))
        if !right && a.isSideView { g = g.flipped() }
        drawGrid(c, g, sp.palette, x: x, bottom: bottom, scale: s)
    }
    /// x of the left edge so that art column `col` (as drawn facing right) lands on `at`.
    func x(col: Int, at: CGFloat, right: Bool) -> CGFloat { at - CGFloat(right ? col : sp.canvasSize.w - col) * s }
}

// MARK: - Particles

let shapes: [Character: [String]] = [
    "h": ["hh.hh", "hhhhh", ".hhh.", "..h.."],
    "z": ["zzzz", "..z.", ".z..", "zzzz"],
    "n": ["..zz", "..z.", "..z.", "zzz.", "zz.."],
    "s": [".z.", "z.z", ".z."],
]
func particle(_ c: Canvas, _ kind: Character, x: CGFloat, y: CGFloat, s: CGFloat, age: Double) {
    guard let shape = shapes[kind], age >= 0, age < 1.8 else { return }
    let rise = kind == "s" ? -CGFloat(age) * 15 * s : CGFloat(age) * (kind == "z" ? 5 : 8) * s
    let wob = CGFloat(sin(age * 3)) * 1.2 * s
    let col: UInt32 = kind == "h" ? 0xff6f9f : 0xe8f0ff
    for (r, row) in shape.enumerated() {
        for (k, ch) in row.enumerated() where ch != "." {
            if age > 1.3 && (r + k) % 2 == 0 { continue }
            c.fill(CGRect(x: (x + wob + CGFloat(k) * s).rounded(), y: (y - rise + CGFloat(r) * s).rounded(),
                          width: s.rounded(.up), height: s.rounded(.up)), rgb(col))
        }
    }
}
/// A stream of particles every `every` seconds, looping cleanly within a scene of length `dur`.
func stream(_ c: Canvas, _ kind: Character, t: Double, every: Double, x: CGFloat, y: CGFloat, s: CGFloat, spread: CGFloat = 0) {
    var k = 0.0
    while k * every <= t {
        let age = t - k * every
        let dx = spread * CGFloat(sin(k * 2.3))
        particle(c, kind, x: x + dx, y: y, s: s, age: age)
        k += 1
    }
}

// MARK: - Background: night sky, falling snow, a snowdrift

struct Flake { let x: CGFloat; let y: CGFloat; let r: CGFloat; let laps: Int; let sway: CGFloat; let ph: Double; let a: CGFloat }
var seed: UInt64 = 42
func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }

final class Scene {
    let c: Canvas
    let ground: CGFloat
    let loop: Double
    var flakes: [Flake] = []
    var stars: [(CGFloat, CGFloat, CGFloat)] = []
    init(_ w: Int, _ h: Int, ground: CGFloat, loop: Double, snow: Int) {
        c = Canvas(w, h); self.ground = ground; self.loop = loop
        for _ in 0..<snow {
            let far = rnd() < 0.55
            flakes.append(Flake(x: rnd() * CGFloat(w), y: rnd() * CGFloat(h + 20), r: far ? 1 + rnd() * 1.2 : 1.8 + rnd() * 1.8,
                                laps: far ? 1 : 2, sway: 4 + rnd() * 10, ph: Double(rnd()) * 6.3, a: far ? 0.55 : 0.9))
        }
        for _ in 0..<40 { stars.append((rnd() * CGFloat(w), rnd() * ground * 0.7, 0.15 + rnd() * 0.35)) }
    }
    func background() {
        let w = CGFloat(c.w), h = CGFloat(c.h)
        // Gentle night-sky gradient in many small steps (GIFs have 256 colours, so no smooth blend).
        let n = 24
        for i in 0..<n {
            let f = CGFloat(i) / CGFloat(n - 1)
            let col = CGColor(red: (13 + f * 26) / 255, green: (21 + f * 39) / 255, blue: (48 + f * 58) / 255, alpha: 1)
            c.fill(CGRect(x: 0, y: (h * CGFloat(i) / CGFloat(n)).rounded(), width: w, height: (h / CGFloat(n)).rounded(.up) + 1), col)
        }
        for (x, y, a) in stars { c.fill(CGRect(x: x, y: y, width: 2, height: 2), rgb(0xffffff, a)) }
    }
    func snow(_ t: Double) {
        let h = CGFloat(c.h) + 20, w = CGFloat(c.w)
        for f in flakes {
            let y = (f.y + CGFloat(Double(f.laps) * Double(h) * t / loop)).truncatingRemainder(dividingBy: h) - 10
            var x = f.x + f.sway * CGFloat(sin(2 * .pi * t / loop * Double(f.laps) + f.ph))
            x = x.truncatingRemainder(dividingBy: w)
            c.ctx.setFillColor(rgb(0xffffff, f.a))
            c.ctx.fillEllipse(in: CGRect(x: x - f.r, y: y - f.r, width: f.r * 2, height: f.r * 2))
        }
    }
    func drift() {
        let w = CGFloat(c.w), h = CGFloat(c.h)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: h))
        var x: CGFloat = 0
        while x <= w + 8 {
            let y = ground - 4 - 5 * sin(x / 37) - 3 * sin(x / 13 + 1)
            p.addLine(to: CGPoint(x: x, y: y)); x += 8
        }
        p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
        c.ctx.addPath(p); c.ctx.setFillColor(rgb(0xf4f8ff)); c.ctx.fillPath()
        c.fill(CGRect(x: 0, y: ground + 10, width: w, height: h - ground), rgb(0xdfe8f7))
    }
    /// A plain app window (no content) with a snow cap on top.
    func window(_ r: CGRect) {
        c.ctx.saveGState()
        c.ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0x000000, 0.45))
        c.ctx.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil))
        c.ctx.setFillColor(rgb(0xf3f5f9)); c.ctx.fillPath()
        c.ctx.restoreGState()
        c.ctx.saveGState()
        c.ctx.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil)); c.ctx.clip()
        c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 30), rgb(0xe2e7ef))
        c.ctx.restoreGState()
        for (i, col) in [UInt32(0xff6159), 0xffbd2e, 0x28c941].enumerated() {
            c.ctx.setFillColor(rgb(col)); c.ctx.fillEllipse(in: CGRect(x: r.minX + 14 + CGFloat(i) * 20, y: r.minY + 9, width: 12, height: 12))
        }
        var y = r.minY + 52
        var k = 0
        while y < r.maxY - 18 {
            let lw = r.width - 48 - CGFloat((k * 53) % 110)
            c.ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 24, y: y, width: lw, height: 9), cornerWidth: 4.5, cornerHeight: 4.5, transform: nil))
            c.ctx.setFillColor(rgb(0xd5dbe5)); c.ctx.fillPath()
            y += 24; k += 1
        }
        // snow cap
        let cap = CGMutablePath()
        cap.move(to: CGPoint(x: r.minX + 2, y: r.minY + 4))
        var x = r.minX + 2
        while x <= r.maxX - 2 {
            let hh = 9 + 4 * sin((x - r.minX) / 23) + 2 * sin((x - r.minX) / 7)
            cap.addLine(to: CGPoint(x: x, y: r.minY - hh)); x += 6
        }
        cap.addLine(to: CGPoint(x: r.maxX - 2, y: r.minY + 4))
        cap.closeSubpath()
        c.ctx.saveGState()
        c.ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 3, color: rgb(0x6b80a8, 0.5))
        c.ctx.addPath(cap); c.ctx.setFillColor(rgb(0xf9fbff)); c.ctx.fillPath()
        c.ctx.restoreGState()
    }
    func fireplace(_ style: FireplaceStyle, x: CGFloat, scale: CGFloat, t: Double) {
        let sp = FireplaceArt.sprite(style)
        let w = CGFloat(sp.width) * scale, h = CGFloat(sp.height) * scale
        let y = ground - h + 6
        let f = Int(t * 9) % sp.frames.count
        let cx = x + sp.fireCenter.x * scale, cy = y + sp.fireCenter.y * scale
        let flicker = 0.85 + 0.15 * CGFloat(sin(t * 11) * sin(t * 7.3))
        let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [rgb(0xffa040, 0.42 * flicker), rgb(0xff7a20, 0.12 * flicker), rgb(0xff7a20, 0)] as CFArray,
                              locations: [0, 0.45, 1])!
        c.ctx.drawRadialGradient(glow, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                                 endCenter: CGPoint(x: cx, y: cy), endRadius: w * 1.25, options: [])
        c.image(sp.frames[f], x: x, y: y, w: w, h: h)
    }
}

// MARK: - GIF writer

func writeGIF(_ name: String, frames: [CGImage], fps: Double) {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    let delay = 1 / fps
    for f in frames {
        CGImageDestinationAddImage(dest, f, [kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary)
    }
    CGImageDestinationFinalize(dest)
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print("\(name): \(frames.count) frames, \(size / 1024) KB")
}

func writePNG(_ name: String, _ img: CGImage) {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
    print("\(name)")
}

/// A GIF made of captioned segments; snow loops over the whole thing.
func render(_ name: String, w: Int, h: Int, ground: CGFloat, fps: Double, snow: Int,
            segments: [(caption: String, dur: Double, draw: (Scene, Double) -> Void)],
            windows: [CGRect] = [], still: String? = nil, stillAt: Double = 0.3) {
    let total = segments.reduce(0) { $0 + $1.dur }
    let sc = Scene(w, h, ground: ground, loop: total, snow: snow)
    var frames: [CGImage] = []
    let n = Int((total * fps).rounded())
    for i in 0..<n {
        let t = Double(i) / fps
        var start = 0.0
        var seg = segments[0]
        for s in segments { if t < start + s.dur { seg = s; break }; start += s.dur }
        sc.background()
        windows.forEach { sc.window($0) }
        sc.drift()
        seg.draw(sc, t - start)
        sc.snow(t)
        if !seg.caption.isEmpty { sc.c.text(seg.caption, centreX: CGFloat(w) / 2, y: 14) }
        frames.append(sc.c.make())
    }
    writeGIF(name, frames: frames, fps: fps)
    if let still { writePNG(still, frames[Int(Double(n) * stillAt)]) }
}

if CommandLine.arguments.contains("--desktop-only") { renderDesktop(); exit(0) }
if CommandLine.arguments.contains("--lights-only") { renderLights(); exit(0) }
if CommandLine.arguments.contains("--play-only") { renderPlay(); exit(0) }

// MARK: - 1. Hero: a snowy desktop with everyone

do {
    let W = 960, H = 460
    let ground: CGFloat = 418
    let L = Pet(lana, base: 3), T = Pet(tory, base: 3), B = Pet(biscuit, base: 3), M = Pet(bear, base: 3)
    render("hero.gif", w: W, h: H, ground: ground, fps: 12, snow: 150, segments: [
        ("", 6, { sc, t in
            sc.fireplace(.brick, x: 40, scale: 4, t: t)
            L.draw(sc.c, .sit, t: t, x: 205, bottom: ground, blink: Int(t * 3.5) % 9 == 8)
            M.draw(sc.c, .honey, t: t, x: 480, bottom: ground)
            T.draw(sc.c, .purr, t: t, x: 735, bottom: ground)
            stream(sc.c, "h", t: t, every: 0.9, x: 735 + T.w * 0.45, y: ground - T.h * 0.75, s: T.s, spread: 12)
            // Biscuit trots across the whole screen and wraps round
            let span = CGFloat(W) + B.w
            let bx = CGFloat(t / 6) * span - B.w
            B.draw(sc.c, .walk, t: t, x: bx, bottom: ground, frame: Int(t * 8) % 4)
        }),
    ], windows: [CGRect(x: 60, y: 70, width: 400, height: 200), CGRect(x: 530, y: 120, width: 360, height: 180)],
       still: "hero.png", stillAt: 0.43)
}

// MARK: - 2. Mishytka on his own

do {
    let W = 520, H = 330
    let ground: CGFloat = 300
    let M = Pet(bear, base: 4)
    let x = (CGFloat(W) - M.w) / 2
    render("mishytka.gif", w: W, h: H, ground: ground, fps: 10, snow: 70, segments: [
        ("Hi, I'm Mishytka!", 2.4, { sc, t in M.draw(sc.c, .wave, t: t, x: x, bottom: ground) }),
        ("Honey time", 3.6, { sc, t in M.draw(sc.c, .honey, t: t, x: x, bottom: ground) }),
        ("Catching snowflakes", 3.2, { sc, t in
            M.draw(sc.c, .lookUp, t: t, x: x, bottom: ground)
            stream(sc.c, "s", t: t, every: 0.55, x: x + M.w * 0.47, y: ground - M.h * 1.12, s: M.s, spread: 18)
        }),
        ("Belly up!", 2.4, { sc, t in M.draw(sc.c, .roll, t: t, x: x, bottom: ground) }),
        ("Rawr (a very small one)", 1.8, { sc, t in M.draw(sc.c, .meow, t: t, x: x, bottom: ground) }),
        ("Nap", 3.0, { sc, t in
            M.draw(sc.c, .sleep, t: t, x: x, bottom: ground)
            stream(sc.c, "z", t: t, every: 1.0, x: x + M.w * 0.78, y: ground - M.h * 0.5, s: M.s * 0.8)
        }),
    ])
}

// MARK: - 3. Mishytka with friends

do {
    let W = 760, H = 330
    let ground: CGFloat = 305
    let base: CGFloat = 3.4
    let L = Pet(lana, base: base), T = Pet(tory, base: base), B = Pet(biscuit, base: base), M = Pet(bear, base: base)
    render("friends.gif", w: W, h: H, ground: ground, fps: 10, snow: 90, segments: [
        ("Bear hug", 3.4, { sc, t in
            let lx: CGFloat = 400
            let lc = lx + L.w / 2
            let mx = M.x(col: 38, at: lc, right: true)
            L.draw(sc.c, t < 1 ? .sit : .purr, t: t, x: lx, bottom: ground)
            M.draw(sc.c, t < 1 ? .wave : .hug, t: t, x: mx, bottom: ground)
            if t > 1 {
                stream(sc.c, "h", t: t - 1, every: 0.7, x: lc - 10, y: ground - L.h * 0.9, s: L.s, spread: 22)
            }
        }),
        ("Sharing honey", 3.8, { sc, t in
            let mx: CGFloat = 220
            let pot = mx + 41 * M.s
            let tx = T.x(col: 34, at: pot + T.s, right: false)
            M.draw(sc.c, t < 1.2 ? .honey : .offer, t: t, x: mx, bottom: ground)
            T.draw(sc.c, t < 1.2 ? .stand : (t < 3 ? .nibble : .purr), t: t, x: tx, bottom: ground, right: false)
            if t > 3 { stream(sc.c, "h", t: t - 3, every: 0.4, x: tx + T.w * 0.4, y: ground - T.h * 0.8, s: T.s, spread: 10) }
        }),
        ("Catching snowflakes together", 3.6, { sc, t in
            let mx = (CGFloat(W) - M.w) / 2
            let lx = mx - L.w * 0.95, bx = mx + M.w - B.w * 0.02
            L.draw(sc.c, .lookUp, t: t, x: lx, bottom: ground)
            M.draw(sc.c, .lookUp, t: t, x: mx, bottom: ground)
            B.draw(sc.c, .lookUp, t: t, x: bx, bottom: ground)
            for (i, (px, pw, ph, s)) in [(lx, L.w, L.h, L.s), (mx, M.w, M.h, M.s), (bx, B.w, B.h, B.s)].enumerated() {
                stream(sc.c, "s", t: t + Double(i) * 0.2, every: 0.6, x: px + pw * 0.47, y: ground - ph * 1.12, s: s, spread: 14)
            }
        }),
        ("Cuddle nap", 3.6, { sc, t in
            let mx = (CGFloat(W) - M.w) / 2
            let lx = L.x(col: 34, at: mx + 5 * M.s, right: true)
            let tx = T.x(col: 34, at: mx + 45 * M.s, right: false)
            L.draw(sc.c, .sleep, t: t, x: lx, bottom: ground)
            M.draw(sc.c, .sleep, t: t, x: mx, bottom: ground)
            T.draw(sc.c, .sleep, t: t, x: tx, bottom: ground, right: false)
            stream(sc.c, "z", t: t, every: 1.1, x: mx + M.w * 0.75, y: ground - M.h * 0.5, s: M.s * 0.8)
            stream(sc.c, "h", t: t + 0.5, every: 1.3, x: lx + L.w * 0.5, y: ground - L.h * 0.55, s: L.s * 0.8)
        }),
    ])
}

// MARK: - 4. All four pets

do {
    let W = 900, H = 330
    let ground: CGFloat = 305
    let pets = [Pet(lana, base: 3.2), Pet(tory, base: 3.2), Pet(biscuit, base: 3.2), Pet(bear, base: 3.2)]
    let slot = CGFloat(W) / 4
    func xs(_ p: Pet, _ i: Int) -> CGFloat { slot * CGFloat(i) + (slot - p.w) / 2 }
    let names = ["Lana", "Tory", "Biscuit", "Mishytka"]
    render("pets.gif", w: W, h: H, ground: ground, fps: 10, snow: 100, segments: [
        ("Lana, Tory, Biscuit and Mishytka", 2.6, { sc, t in
            for (i, p) in pets.enumerated() {
                p.draw(sc.c, .sit, t: t, x: xs(p, i), bottom: ground, blink: Int(t * 4 + Double(i)) % 9 == 8)
                sc.c.text(names[i], centreX: slot * (CGFloat(i) + 0.5), y: 62, size: 15, alpha: 0.8)
            }
        }),
        ("Stroke them with the cursor: they purr", 2.6, { sc, t in
            for (i, p) in pets.enumerated() {
                p.draw(sc.c, .purr, t: t, x: xs(p, i), bottom: ground)
                stream(sc.c, "h", t: t + Double(i) * 0.3, every: 0.7, x: xs(p, i) + p.w * 0.45, y: ground - p.h * 0.85, s: p.s, spread: 12)
            }
        }),
        ("Click: a mew, a woof or a little rawr", 2.0, { sc, t in
            for (i, p) in pets.enumerated() {
                let hop = t.truncatingRemainder(dividingBy: 1) < 0.34 ? 14 * sin(.pi * t.truncatingRemainder(dividingBy: 1) / 0.34) : 0
                p.draw(sc.c, .meow, t: t, x: xs(p, i), bottom: ground - CGFloat(hop))
            }
        }),
        ("Each has their own tricks", 3.6, { sc, t in
            let p0 = pets[0], p1 = pets[1], p2 = pets[2], p3 = pets[3]
            p0.draw(sc.c, .stretch, t: t, x: xs(p0, 0), bottom: ground)
            let tx = xs(p1, 1) - 20
            p1.draw(sc.c, Int(t * 2) % 3 == 2 ? .swat : .crouch, t: t, x: tx, bottom: ground, frame: Int(t * 6) % 2)
            let ball = YarnBall.frames[Int(t * 4) % 4]
            let bs = CGFloat(YarnBall.size) * p1.s
            sc.c.image(ball, x: tx + 34 * p1.s + p1.s, y: ground - bs, w: bs, h: bs)
            p2.draw(sc.c, .roll, t: t, x: xs(p2, 2), bottom: ground)
            p3.draw(sc.c, .honey, t: t, x: xs(p3, 3), bottom: ground)
        }),
        ("Naps", 2.6, { sc, t in
            for (i, p) in pets.enumerated() {
                p.draw(sc.c, .sleep, t: t, x: xs(p, i), bottom: ground)
                stream(sc.c, "z", t: t + Double(i) * 0.4, every: 1.2, x: xs(p, i) + p.w * 0.72, y: ground - p.h * 0.6, s: p.s * 0.8)
            }
        }),
    ])
}

// MARK: - 5. Fireplaces

do {
    let W = 760, H = 300
    let ground: CGFloat = 262
    let scale: CGFloat = 4
    let styles: [FireplaceStyle] = [.brick, .stone, .stove]
    render("fireplaces.gif", w: W, h: H, ground: ground, fps: 9, snow: 70, segments: [
        ("", 12.0 / 9 * 2, { sc, t in
            let slot = CGFloat(W) / 3
            for (i, st) in styles.enumerated() {
                let sp = FireplaceArt.sprite(st)
                let w = CGFloat(sp.width) * scale
                sc.fireplace(st, x: slot * CGFloat(i) + (slot - w) / 2, scale: scale, t: t)
                sc.c.text(st.title, centreX: slot * (CGFloat(i) + 0.5), y: 22, size: 17, alpha: 0.85)
            }
        }),
    ])
}

// MARK: - 6. Snow only, on a desktop with a Swiss village wallpaper (Desktop.swift)

renderDesktop()

// MARK: - 7. Christmas tree, chasing the pointer, climbing onto windows (Play.swift)

renderPlay()

// MARK: - 8. Christmas lights on windows (Lights.swift)

renderLights()
