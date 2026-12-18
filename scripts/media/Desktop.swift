// "Snow only" demo: a generic desktop with a Swiss mountain village wallpaper at dusk before
// Christmas, gentle snow (the low default amount), snow building up on two plain windows and
// along the bottom of the screen, and one window shaken clean. Drawn in code: nothing recorded.
import AppKit
import AVFoundation

private let DW = 960, DH = 600

// MARK: Wallpaper (drawn once)

private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
private func mix(_ a: (CGFloat, CGFloat, CGFloat), _ b: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> CGColor {
    CGColor(red: lerp(a.0, b.0, t) / 255, green: lerp(a.1, b.1, t) / 255, blue: lerp(a.2, b.2, t) / 255, alpha: 1)
}

private struct Rng {
    var s: UInt64
    mutating func next() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(s >> 33) / CGFloat(1 << 31) }
    mutating func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * next() }
}

private func wallpaper() -> CGImage {
    let c = Canvas(DW, DH)
    let ctx = c.ctx
    let W = CGFloat(DW), H = CGFloat(DH)
    var rng = Rng(s: 2024)

    // Sky: night blue at the top, lilac, then a warm glow behind the mountains.
    let stops: [(CGFloat, (CGFloat, CGFloat, CGFloat))] = [
        (0, (12, 22, 54)), (0.28, (34, 46, 98)), (0.45, (92, 82, 140)), (0.55, (196, 128, 140)), (0.62, (244, 170, 126)), (1, (244, 170, 126)),
    ]
    let bands = 70
    for i in 0..<bands {
        let f = CGFloat(i) / CGFloat(bands - 1)
        var k = 0
        while k < stops.count - 2 && f > stops[k + 1].0 { k += 1 }
        let t = (f - stops[k].0) / max(0.001, stops[k + 1].0 - stops[k].0)
        c.fill(CGRect(x: 0, y: (H * CGFloat(i) / CGFloat(bands)).rounded(.down), width: W, height: H / CGFloat(bands) + 2),
               mix(stops[k].1, stops[k + 1].1, min(1, max(0, t))))
    }
    // stars
    for _ in 0..<90 {
        let y = rng.r(0, 210), a = 0.25 + 0.6 * rng.next() * (1 - y / 230)
        let r = rng.r(0.6, 1.4)
        ctx.setFillColor(rgb(0xffffff, a)); ctx.fillEllipse(in: CGRect(x: rng.r(0, W), y: y, width: r * 2, height: r * 2))
    }
    // crescent moon with a soft halo
    let moon = CGPoint(x: 492, y: 78)
    let halo = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xfff3d6, 0.28), rgb(0xfff3d6, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(halo, startCenter: moon, startRadius: 0, endCenter: moon, endRadius: 70, options: [])
    ctx.saveGState()
    let clip = CGMutablePath()
    clip.addRect(CGRect(x: 0, y: 0, width: W, height: H))
    clip.addEllipse(in: CGRect(x: moon.x - 13, y: moon.y - 24, width: 40, height: 40))
    ctx.addPath(clip); ctx.clip(using: .evenOdd)
    ctx.setFillColor(rgb(0xfbf1d2)); ctx.fillEllipse(in: CGRect(x: moon.x - 20, y: moon.y - 20, width: 40, height: 40))
    ctx.restoreGState()

    /// A mountain range: apexes joined by valleys, snow above a ragged snowline, shaded right faces,
    /// pink alpenglow on the lit faces.
    func range(_ apexes: [(CGFloat, CGFloat)], base: CGFloat, rock: UInt32, snow: UInt32, snowDepth: CGFloat, glow: CGFloat) {
        var pts: [CGPoint] = [CGPoint(x: -20, y: base)]
        var valleys: [CGPoint] = []
        for (i, a) in apexes.enumerated() {
            if i > 0 {
                let p = apexes[i - 1]
                let v = CGPoint(x: (p.0 + a.0) / 2 + rng.r(-15, 15), y: max(p.1, a.1) + rng.r(35, 70))
                valleys.append(v); pts.append(v)
            }
            pts.append(CGPoint(x: a.0, y: a.1))
        }
        pts.append(CGPoint(x: W + 20, y: base))
        let path = CGMutablePath(); path.addLines(between: pts); path.addLine(to: CGPoint(x: W + 20, y: H)); path.addLine(to: CGPoint(x: -20, y: H)); path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path); ctx.setFillColor(rgb(rock)); ctx.fillPath()
        ctx.addPath(path); ctx.clip()
        // snow on each peak: a jagged cap below the apex
        for a in apexes {
            let cap = CGMutablePath()
            let d = snowDepth * rng.r(0.8, 1.25)
            cap.move(to: CGPoint(x: a.0, y: a.1 - 2))
            var x = a.0 + d * 1.6
            cap.addLine(to: CGPoint(x: x, y: a.1 + d))
            while x > a.0 - d * 1.6 {
                x -= rng.r(5, 11)
                cap.addLine(to: CGPoint(x: x, y: a.1 + d * rng.r(0.55, 1.15)))
            }
            cap.addLine(to: CGPoint(x: a.0 - d * 1.6, y: a.1 + d))
            cap.closeSubpath()
            ctx.addPath(cap); ctx.setFillColor(rgb(snow)); ctx.fillPath()
        }
        // alpenglow on the left (sunlit) faces, shade on the right faces
        for a in apexes {
            let lit = CGMutablePath()
            let down = H - a.1
            lit.move(to: CGPoint(x: a.0, y: a.1)); lit.addLine(to: CGPoint(x: a.0 - down * 0.82, y: H)); lit.addLine(to: CGPoint(x: a.0 - down * 0.06, y: H)); lit.closeSubpath()
            ctx.addPath(lit); ctx.setFillColor(rgb(0xff9aa8, glow)); ctx.fillPath()
            let sh = CGMutablePath()
            sh.move(to: CGPoint(x: a.0, y: a.1)); sh.addLine(to: CGPoint(x: a.0 + down * 0.88, y: H)); sh.addLine(to: CGPoint(x: a.0 + down * 0.02, y: H)); sh.closeSubpath()
            ctx.addPath(sh); ctx.setFillColor(rgb(0x101a40, 0.22)); ctx.fillPath()
        }
        ctx.restoreGState()
    }
    range([(40, 228), (150, 196), (275, 222), (395, 182), (520, 214), (640, 118), (760, 206), (870, 176), (990, 214)],
          base: 330, rock: 0x6a6aa4, snow: 0xf4e6f0, snowDepth: 30, glow: 0.28)
    range([(-10, 282), (120, 262), (250, 290), (360, 268), (470, 296), (600, 274), (720, 292), (840, 258), (960, 284)],
          base: 360, rock: 0x3b4682, snow: 0xcdd4f0, snowDepth: 16, glow: 0.12)

    /// A snow-dusted fir tree.
    func fir(_ x: CGFloat, _ yBase: CGFloat, _ h: CGFloat, _ col: UInt32) {
        let tiers = 3
        for k in 0..<tiers {
            let ty = yBase - h * CGFloat(k) / CGFloat(tiers) * 0.8
            let tw = h * 0.36 * (1 - CGFloat(k) * 0.22)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: ty - h * 0.48)); p.addLine(to: CGPoint(x: x + tw, y: ty)); p.addLine(to: CGPoint(x: x - tw, y: ty)); p.closeSubpath()
            ctx.addPath(p); ctx.setFillColor(rgb(col)); ctx.fillPath()
            let s = CGMutablePath()
            s.move(to: CGPoint(x: x, y: ty - h * 0.48)); s.addLine(to: CGPoint(x: x + tw * 0.45, y: ty - h * 0.26)); s.addLine(to: CGPoint(x: x - tw * 0.45, y: ty - h * 0.26)); s.closeSubpath()
            ctx.addPath(s); ctx.setFillColor(rgb(0xdfe5f7, 0.85)); ctx.fillPath()
        }
    }
    // forest band
    let hill = CGMutablePath()
    hill.move(to: CGPoint(x: -10, y: 372))
    var hx: CGFloat = -10
    while hx < W + 20 { hx += 20; hill.addLine(to: CGPoint(x: hx, y: 368 + 8 * sin(hx / 90) + 4 * sin(hx / 31))) }
    hill.addLine(to: CGPoint(x: W + 20, y: H)); hill.addLine(to: CGPoint(x: -10, y: H)); hill.closeSubpath()
    ctx.addPath(hill); ctx.setFillColor(rgb(0x26305e)); ctx.fillPath()
    for _ in 0..<70 { let x = rng.r(-10, W + 10); fir(x, 380 + rng.r(-4, 10), rng.r(26, 46), 0x1b2450) }

    // snowy village slope
    let slope = CGMutablePath()
    slope.move(to: CGPoint(x: -10, y: 410))
    hx = -10
    while hx < W + 20 { hx += 16; slope.addLine(to: CGPoint(x: hx, y: 404 + 14 * sin(hx / 140 + 0.5) + 3 * sin(hx / 23))) }
    slope.addLine(to: CGPoint(x: W + 20, y: H)); slope.addLine(to: CGPoint(x: -10, y: H)); slope.closeSubpath()
    ctx.saveGState()
    ctx.addPath(slope); ctx.clip()
    for i in 0..<20 {
        let f = CGFloat(i) / 19
        c.fill(CGRect(x: 0, y: 390 + CGFloat(i) * 11, width: W, height: 12), mix((214, 210, 236), (150, 162, 206), f))
    }
    ctx.restoreGState()

    /// Warm light spill around a lit window.
    func glowAt(_ p: CGPoint, _ r: CGFloat, _ a: CGFloat = 0.45) {
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xffc46a, a), rgb(0xffb050, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }
    /// A chalet: wooden or plaster walls, deep snow-covered roof, glowing windows.
    func chalet(_ x: CGFloat, _ yBase: CGFloat, _ w: CGFloat, wood: Bool) {
        let h = w * 0.62
        let wall = CGRect(x: x - w / 2, y: yBase - h, width: w, height: h)
        glowAt(CGPoint(x: x, y: yBase - h * 0.4), w * 1.1, 0.25)
        c.fill(wall, rgb(wood ? 0x6b4632 : 0xe9dcc6))
        if wood { for k in stride(from: wall.minY + 4, to: wall.maxY, by: 5) { c.fill(CGRect(x: wall.minX, y: k, width: w, height: 1), rgb(0x55372a)) } }
        // roof with snow
        let roof = CGMutablePath()
        roof.move(to: CGPoint(x: x, y: yBase - h - w * 0.42))
        roof.addLine(to: CGPoint(x: x + w * 0.68, y: yBase - h + 3)); roof.addLine(to: CGPoint(x: x - w * 0.68, y: yBase - h + 3)); roof.closeSubpath()
        ctx.addPath(roof); ctx.setFillColor(rgb(0x4a2f24)); ctx.fillPath()
        let snow = CGMutablePath()
        snow.move(to: CGPoint(x: x, y: yBase - h - w * 0.46))
        snow.addLine(to: CGPoint(x: x + w * 0.70, y: yBase - h - 1)); snow.addLine(to: CGPoint(x: x + w * 0.62, y: yBase - h + 2))
        snow.addLine(to: CGPoint(x: x - w * 0.62, y: yBase - h + 2)); snow.addLine(to: CGPoint(x: x - w * 0.70, y: yBase - h - 1)); snow.closeSubpath()
        ctx.addPath(snow); ctx.setFillColor(rgb(0xf6f6ff)); ctx.fillPath()
        // windows
        let ww = max(4, w * 0.16), wh = ww * 1.15
        let cols = w > 36 ? 3 : 2
        for k in 0..<cols {
            let wx = x - w / 2 + (w / CGFloat(cols)) * (CGFloat(k) + 0.5) - ww / 2
            for row in 0..<(h > 22 ? 2 : 1) {
                let wy = yBase - h + 5 + CGFloat(row) * (wh + 5)
                let lit = rng.next() < 0.8
                c.fill(CGRect(x: wx, y: wy, width: ww, height: wh), rgb(lit ? 0xffd27e : 0x3a2a30))
                if lit { glowAt(CGPoint(x: wx + ww / 2, y: wy + wh / 2), ww * 2.2, 0.35) }
                c.fill(CGRect(x: wx + ww / 2 - 0.5, y: wy, width: 1, height: wh), rgb(0x4a2f24, 0.7))
            }
        }
        // a snowdrift at the foot of the wall
        ctx.setFillColor(rgb(0xe6e9f8)); ctx.fillEllipse(in: CGRect(x: x - w * 0.6, y: yBase - 4, width: w * 1.2, height: 9))
    }
    func church(_ x: CGFloat, _ yBase: CGFloat) {
        glowAt(CGPoint(x: x, y: yBase - 40), 90, 0.2)
        c.fill(CGRect(x: x - 34, y: yBase - 38, width: 56, height: 38), rgb(0xf1e9da))          // nave
        let roof = CGMutablePath()
        roof.move(to: CGPoint(x: x - 40, y: yBase - 36)); roof.addLine(to: CGPoint(x: x - 6, y: yBase - 62)); roof.addLine(to: CGPoint(x: x + 28, y: yBase - 36)); roof.closeSubpath()
        ctx.addPath(roof); ctx.setFillColor(rgb(0xf8f8ff)); ctx.fillPath()
        c.fill(CGRect(x: x + 16, y: yBase - 96, width: 20, height: 96), rgb(0xf4ede0))           // tower
        let spire = CGMutablePath()
        spire.move(to: CGPoint(x: x + 26, y: yBase - 150)); spire.addLine(to: CGPoint(x: x + 39, y: yBase - 94)); spire.addLine(to: CGPoint(x: x + 13, y: yBase - 94)); spire.closeSubpath()
        ctx.addPath(spire); ctx.setFillColor(rgb(0x5f3a2c)); ctx.fillPath()
        let spireSnow = CGMutablePath()
        spireSnow.move(to: CGPoint(x: x + 26, y: yBase - 150)); spireSnow.addLine(to: CGPoint(x: x + 30, y: yBase - 128)); spireSnow.addLine(to: CGPoint(x: x + 22, y: yBase - 128)); spireSnow.closeSubpath()
        ctx.addPath(spireSnow); ctx.setFillColor(rgb(0xf8f8ff)); ctx.fillPath()
        c.fill(CGRect(x: x + 25, y: yBase - 160, width: 2, height: 11), rgb(0xd9b24a))            // cross
        c.fill(CGRect(x: x + 22, y: yBase - 157, width: 8, height: 2), rgb(0xd9b24a))
        ctx.setFillColor(rgb(0xf6e7b8)); ctx.fillEllipse(in: CGRect(x: x + 19, y: yBase - 88, width: 14, height: 14))  // clock
        ctx.setStrokeColor(rgb(0x3a2a20)); ctx.setLineWidth(1.2)
        ctx.move(to: CGPoint(x: x + 26, y: yBase - 81)); ctx.addLine(to: CGPoint(x: x + 26, y: yBase - 86)); ctx.strokePath()
        ctx.move(to: CGPoint(x: x + 26, y: yBase - 81)); ctx.addLine(to: CGPoint(x: x + 29, y: yBase - 80)); ctx.strokePath()
        for k in 0..<3 {                                                                          // arched windows
            let wx = x - 28 + CGFloat(k) * 15
            c.fill(CGRect(x: wx, y: yBase - 26, width: 7, height: 14), rgb(0xffcf78))
            glowAt(CGPoint(x: wx + 3.5, y: yBase - 19), 18, 0.4)
        }
        c.fill(CGRect(x: x + 22, y: yBase - 60, width: 8, height: 14), rgb(0xffcf78))
    }
    func christmasTree(_ x: CGFloat, _ yBase: CGFloat) {
        glowAt(CGPoint(x: x, y: yBase - 34), 70, 0.35)
        c.fill(CGRect(x: x - 3, y: yBase - 8, width: 6, height: 8), rgb(0x4a2f24))
        for k in 0..<4 {
            let ty = yBase - 6 - CGFloat(k) * 15, tw = 26 - CGFloat(k) * 5
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: ty - 26)); p.addLine(to: CGPoint(x: x + tw, y: ty)); p.addLine(to: CGPoint(x: x - tw, y: ty)); p.closeSubpath()
            ctx.addPath(p); ctx.setFillColor(rgb(0x1f6b4a)); ctx.fillPath()
        }
        let lights: [UInt32] = [0xffd35a, 0xff6b6b, 0x7fd0ff, 0xfff4c8]
        for k in 0..<34 {
            let t = CGFloat(k) / 34
            let y = yBase - 10 - t * 62
            let half = (1 - t) * 24
            let x0 = x + half * sin(CGFloat(k) * 2.4) * 0.9
            let col = lights[k % lights.count]
            glowAt(CGPoint(x: x0, y: y), 4, 0.5)
            ctx.setFillColor(rgb(col)); ctx.fillEllipse(in: CGRect(x: x0 - 1.4, y: y - 1.4, width: 2.8, height: 2.8))
        }
        // star
        let star = CGMutablePath()
        for k in 0..<10 {
            let a = CGFloat(k) * .pi / 5 - .pi / 2, r: CGFloat = k % 2 == 0 ? 7 : 3
            let p = CGPoint(x: x + r * cos(a), y: yBase - 76 + r * sin(a))
            if k == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        glowAt(CGPoint(x: x, y: yBase - 76), 16, 0.7)
        ctx.addPath(star); ctx.setFillColor(rgb(0xffe27a)); ctx.fillPath()
    }
    /// A sagging string of fairy lights between two points.
    func lightString(_ a: CGPoint, _ b: CGPoint, sag: CGFloat) {
        let lights: [UInt32] = [0xffd35a, 0xff6b6b, 0x7fe0a0, 0x7fd0ff]
        ctx.setStrokeColor(rgb(0x1a1426, 0.7)); ctx.setLineWidth(0.8)
        ctx.move(to: a)
        for k in 1...20 {
            let t = CGFloat(k) / 20
            ctx.addLine(to: CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t) + sag * 4 * t * (1 - t)))
        }
        ctx.strokePath()
        for k in 1..<12 {
            let t = CGFloat(k) / 12
            let p = CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t) + sag * 4 * t * (1 - t) + 2)
            glowAt(p, 5, 0.55)
            ctx.setFillColor(rgb(lights[k % 4])); ctx.fillEllipse(in: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3))
        }
    }
    func lamp(_ x: CGFloat, _ yBase: CGFloat) {
        c.fill(CGRect(x: x - 1, y: yBase - 30, width: 2, height: 30), rgb(0x2a2236))
        glowAt(CGPoint(x: x, y: yBase - 31), 26, 0.55)
        ctx.setFillColor(rgb(0xffe2a0)); ctx.fillEllipse(in: CGRect(x: x - 3, y: yBase - 34, width: 6, height: 6))
    }

    // back row of chalets, up the hill
    for (x, y, w, wood) in [(70.0, 422.0, 30.0, true), (150, 418, 26, false), (232, 426, 34, true), (330, 420, 28, true),
                            (640, 424, 30, false), (720, 418, 26, true), (800, 426, 34, true), (890, 420, 28, false)] as [(CGFloat, CGFloat, CGFloat, Bool)] {
        chalet(x, y, w, wood: wood)
    }
    church(470, 448)
    // front row
    for (x, y, w, wood) in [(40.0, 486.0, 46.0, true), (140, 494, 40, false), (250, 482, 50, true), (360, 496, 42, true),
                            (600, 494, 44, true), (700, 484, 50, false), (810, 496, 42, true), (915, 486, 46, true)] as [(CGFloat, CGFloat, CGFloat, Bool)] {
        chalet(x, y, w, wood: wood)
    }
    christmasTree(530, 520)
    lightString(CGPoint(x: 272, y: 452), CGPoint(x: 382, y: 466), sag: 10)
    lightString(CGPoint(x: 622, y: 465), CGPoint(x: 724, y: 452), sag: 9)
    lightString(CGPoint(x: 160, y: 470), CGPoint(x: 250, y: 455), sag: 8)
    for x in [195.0, 420, 590, 760] as [CGFloat] { lamp(x, 528) }
    // foreground firs
    for (x, h) in [(15.0, 90.0), (935, 100), (890, 70), (60, 64)] as [(CGFloat, CGFloat)] { fir(x, 560, h, 0x17203f) }
    return c.make()
}

// MARK: The desktop on top

private func menuBar(_ c: Canvas) {
    c.fill(CGRect(x: 0, y: 0, width: CGFloat(DW), height: 24), rgb(0x0b1020, 0.38))
    let items = ["Notes", "File", "Edit", "View", "Window", "Help"]
    var x: CGFloat = 18
    for (i, s) in items.enumerated() {
        let font = NSFont.systemFont(ofSize: 13, weight: i == 0 ? .bold : .regular)
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: 0.95)])
        drawText(c, str, x: x, y: 4)
        x += str.size().width + 18
    }
    let clock = NSAttributedString(string: "Fri 18 Dec  17:45", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(white: 1, alpha: 0.95)])
    drawText(c, clock, x: CGFloat(DW) - clock.size().width - 16, y: 4)
    // SnowyCat's snowflake in the menu bar
    let sx = CGFloat(DW) - clock.size().width - 40, sy: CGFloat = 12
    c.ctx.setStrokeColor(rgb(0xffffff, 0.95)); c.ctx.setLineWidth(1.4); c.ctx.setLineCap(.round)
    for k in 0..<3 {
        let a = CGFloat(k) * .pi / 3
        c.ctx.move(to: CGPoint(x: sx - 6.5 * cos(a), y: sy - 6.5 * sin(a))); c.ctx.addLine(to: CGPoint(x: sx + 6.5 * cos(a), y: sy + 6.5 * sin(a)))
    }
    c.ctx.strokePath()
}

private func drawText(_ c: Canvas, _ s: NSAttributedString, x: CGFloat, y: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c.ctx, flipped: true)
    s.draw(at: CGPoint(x: x, y: y))
    NSGraphicsContext.restoreGraphicsState()
}

/// A plain app window: a notes-style list or a photo grid, no real content.
private func appWindow(_ c: Canvas, _ r: CGRect, photos: Bool) {
    let ctx = c.ctx
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: rgb(0x000000, 0.45))
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 11, cornerHeight: 11, transform: nil)); ctx.setFillColor(rgb(0xf6f7fa)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 11, cornerHeight: 11, transform: nil)); ctx.clip()
    c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 34), rgb(0xe9ecf2))
    c.fill(CGRect(x: r.minX, y: r.minY + 34, width: r.width, height: 1), rgb(0xd6dbe4))
    if photos {
        let tiles: [UInt32] = [0x9fb8e8, 0xf2c4a8, 0xb8dcc4, 0xe8b4c8, 0xc8c0ea, 0xf0dca0, 0xa8d4e4, 0xe4c4b0, 0xbcd8a8]
        let cols = 3, pad: CGFloat = 12
        let tw = (r.width - pad * CGFloat(cols + 1)) / CGFloat(cols)
        for k in 0..<9 {
            let tx = r.minX + pad + CGFloat(k % cols) * (tw + pad), ty = r.minY + 46 + CGFloat(k / cols) * (tw * 0.68 + pad)
            ctx.addPath(CGPath(roundedRect: CGRect(x: tx, y: ty, width: tw, height: tw * 0.68), cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.setFillColor(rgb(tiles[k])); ctx.fillPath()
        }
    } else {
        c.fill(CGRect(x: r.minX, y: r.minY + 35, width: 130, height: r.height), rgb(0xeef0f5))
        for k in 0..<6 {
            let y = r.minY + 50 + CGFloat(k) * 34
            if k == 0 { c.fill(CGRect(x: r.minX + 6, y: y - 6, width: 118, height: 30), rgb(0xf7d774, 0.6)) }
            ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 14, y: y, width: 92 - CGFloat(k * 9 % 30), height: 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
            ctx.setFillColor(rgb(0xb7bfcc)); ctx.fillPath()
            ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 14, y: y + 11, width: 70, height: 5), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
            ctx.setFillColor(rgb(0xd3d8e1)); ctx.fillPath()
        }
        var y = r.minY + 54
        var k = 0
        while y < r.maxY - 16 {
            let w = r.width - 170 - CGFloat((k * 61) % 120)
            ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 150, y: y, width: w, height: k == 0 ? 11 : 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
            ctx.setFillColor(rgb(k == 0 ? 0x8d96a6 : 0xc9cfd9)); ctx.fillPath()
            y += k == 0 ? 26 : 17; k += 1
        }
    }
    ctx.restoreGState()
    for (i, col) in [UInt32(0xff6159), 0xffbd2e, 0x28c941].enumerated() {
        ctx.setFillColor(rgb(col)); ctx.fillEllipse(in: CGRect(x: r.minX + 13 + CGFloat(i) * 19, y: r.minY + 11, width: 12, height: 12))
    }
}

/// The app's snow cap on a window's top edge (same look as the real one).
private func cap(_ c: Canvas, _ r: CGRect, depth d: CGFloat, alpha: CGFloat, seed: CGFloat) {
    guard d > 0.4 else { return }
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX + 3, y: r.minY + 2))
    var x = r.minX + 3
    while x <= r.maxX - 3 {
        let u = x - r.minX
        let edge = min(1, min(u, r.maxX - x) / 14)
        let f = 0.78 + 0.14 * sin(u / 29 + seed) + 0.08 * sin(u / 9 + seed * 2)
        p.addLine(to: CGPoint(x: x, y: r.minY + 1 - d * f * sqrt(edge)))
        x += 3
    }
    p.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY + 2)); p.closeSubpath()
    c.ctx.saveGState()
    c.ctx.setAlpha(alpha)
    c.ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 2.5, color: CGColor(red: 107 / 255, green: 128 / 255, blue: 168 / 255, alpha: 0.5))
    c.ctx.addPath(p); c.ctx.setFillColor(CGColor(red: 249 / 255, green: 251 / 255, blue: 1, alpha: 1)); c.ctx.fillPath()
    c.ctx.restoreGState()
}

/// The drift along the bottom of the screen.
private func groundDrift(_ c: Canvas, depth d: CGFloat, alpha: CGFloat) {
    guard d > 0.4 else { return }
    let H = CGFloat(DH), W = CGFloat(DW)
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 0, y: H))
    var x: CGFloat = 0
    while x <= W + 4 {
        let f = 0.75 + 0.15 * sin(x / 53) + 0.1 * sin(x / 17 + 1)
        p.addLine(to: CGPoint(x: x, y: H - d * f)); x += 4
    }
    p.addLine(to: CGPoint(x: W, y: H)); p.closeSubpath()
    c.ctx.saveGState()
    c.ctx.setAlpha(alpha)
    c.ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: CGColor(red: 107 / 255, green: 128 / 255, blue: 168 / 255, alpha: 0.45))
    c.ctx.addPath(p); c.ctx.setFillColor(CGColor(red: 249 / 255, green: 251 / 255, blue: 1, alpha: 1)); c.ctx.fillPath()
    c.ctx.restoreGState()
}

// MARK: Animation

private struct Fl { var x: CGFloat; var y: CGFloat; var r: CGFloat; var laps: Int; var sway: CGFloat; var ph: CGFloat; var a: CGFloat }
private struct Clump { var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; var r: CGFloat }

func renderDesktop() {
    let fps = 15.0, dur = 14.0
    let n = Int(fps * dur)
    let wall = wallpaper()
    var rng = Rng(s: 77)
    // Low snow amount (the Windows default): sparse, gentle flakes in two depth layers.
    var flakes: [Fl] = []
    for _ in 0..<85 {
        let near = rng.next() < 0.4
        flakes.append(Fl(x: rng.r(0, CGFloat(DW)), y: rng.r(0, CGFloat(DH + 20)), r: near ? rng.r(1.9, 2.8) : rng.r(1.0, 1.6),
                         laps: near ? 2 : 1, sway: rng.r(5, 16), ph: rng.r(0, 6.28), a: near ? 0.95 : 0.6))
    }
    let A = CGRect(x: 36, y: 92, width: 340, height: 212)
    let B0 = CGRect(x: 654, y: 64, width: 276, height: 190)
    let maxCap: CGFloat = 20, maxDrift: CGFloat = 34
    let grow = 9.0                         // seconds to build up (sped up from the real minutes)
    let shake0 = 9.6, shake1 = 10.7
    let fade0 = dur - 0.9
    var clumps: [Clump] = []
    var clumpsMade = false
    var frames: [CGImage] = []
    let c = Canvas(DW, DH)
    for i in 0..<n {
        let t = Double(i) / fps
        let g = CGFloat(min(1, t / grow))
        let eased = 1 - (1 - g) * (1 - g) * 0.6 - 0.4 * (1 - g)
        let fade: CGFloat = t > fade0 ? CGFloat(max(0, 1 - (t - fade0) / 0.9)) : 1
        // window B is shaken between shake0 and shake1
        var B = B0
        if t > shake0 && t < shake1 {
            let k = (t - shake0) / (shake1 - shake0)
            B.origin.x += CGFloat(18 * sin(2 * .pi * 5 * k) * (1 - k))
            B.origin.y += CGFloat(4 * sin(2 * .pi * 7 * k) * (1 - k))
        }
        let capA = maxCap * eased
        var capB = maxCap * 0.85 * CGFloat(min(1, t / shake0))
        if t >= shake0 { capB = t < shake0 + 0.12 ? capB : maxCap * 0.85 * CGFloat(max(0, (t - shake1) / 30)) }
        if t >= shake0 && !clumpsMade {
            clumpsMade = true
            var x = B0.minX + 8
            while x < B0.maxX - 8 {
                clumps.append(Clump(x: x, y: B0.minY - maxCap * 0.4, vx: rng.r(-70, 70), vy: rng.r(-140, -30), r: rng.r(3, 6.5)))
                x += rng.r(9, 16)
            }
        }
        let drift = maxDrift * eased + (t > shake0 + 0.8 ? 4 : 0)

        c.image(wall, x: 0, y: 0, w: CGFloat(DW), h: CGFloat(DH))
        menuBar(c)
        appWindow(c, A, photos: false)
        cap(c, A, depth: capA, alpha: fade, seed: 1)
        appWindow(c, B, photos: true)
        cap(c, B, depth: capB, alpha: fade, seed: 4)
        groundDrift(c, depth: drift, alpha: fade)
        // falling clumps after the shake
        let dt = 1 / fps
        if t >= shake0 {
            for k in clumps.indices {
                clumps[k].vy += 900 * CGFloat(dt); clumps[k].x += clumps[k].vx * CGFloat(dt); clumps[k].y += clumps[k].vy * CGFloat(dt)
            }
            clumps.removeAll { $0.y > CGFloat(DH) - drift * 0.6 }
            for cl in clumps {
                c.ctx.setFillColor(CGColor(red: 249 / 255, green: 251 / 255, blue: 1, alpha: 1))
                c.ctx.fillEllipse(in: CGRect(x: cl.x - cl.r, y: cl.y - cl.r, width: cl.r * 2, height: cl.r * 2))
            }
        }
        // falling snow, looping cleanly over the whole clip
        let H = CGFloat(DH + 20)
        for f in flakes {
            let y = (f.y + CGFloat(Double(f.laps) * Double(H) * t / dur)).truncatingRemainder(dividingBy: H) - 10
            let x = (f.x + f.sway * sin(CGFloat(2 * .pi * t / dur) * CGFloat(f.laps) * 2 + f.ph)).truncatingRemainder(dividingBy: CGFloat(DW))
            c.ctx.setFillColor(rgb(0xffffff, f.a * 0.45)); c.ctx.fillEllipse(in: CGRect(x: x - f.r * 1.5, y: y - f.r * 1.5, width: f.r * 3, height: f.r * 3))
            c.ctx.setFillColor(rgb(0xffffff, f.a)); c.ctx.fillEllipse(in: CGRect(x: x - f.r, y: y - f.r, width: f.r * 2, height: f.r * 2))
        }
        frames.append(c.make())
    }
    writePNG("snow-desktop.png", frames[Int(Double(n) * 0.62)])
    writePNG("wallpaper.png", wall)
    writeGIF("snow-desktop.gif", frames: frames, fps: fps)
    writeMP4("snow-desktop.mp4", frames: frames, fps: fps)
}

func writeMP4(_ name: String, frames: [CGImage], fps: Double) {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try? FileManager.default.removeItem(at: url)
    guard let first = frames.first, let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
    let w = first.width, h = first.height
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
    ])
    writer.add(input)
    writer.startWriting(); writer.startSession(atSourceTime: .zero)
    // Play the clip twice so the loop is visible in players that don't repeat.
    for (i, img) in (frames + frames).enumerated() {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
        guard let buf = pb else { continue }
        CVPixelBufferLockBaseAddress(buf, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        CVPixelBufferUnlockBaseAddress(buf, [])
        adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print("\(name): \(frames.count * 2) frames, \(size / 1024) KB")
}
