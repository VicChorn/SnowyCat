import AppKit
import QuartzCore

extension SnowConfig {
    /// `unit`: pixels per point.
    func lightSpec(unit: Double) -> LightSpec {
        let f = snowTint.fill, snow = [f.x, f.y, f.z].reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) }
        let hung = !lightsPlace.inSnow
        let y = hung ? min(lightsY, LightPlace.deepest(lightsX)).rounded() : snowOnWindows ? windowSnowDepth.rounded(.up) : 0
        let count = hung ? min(lightsCount.rounded(), LightPlace.most(lightsX, lightsSize)) : 1
        return LightSpec(style: lightsStyle, place: lightsPlace, x: lightsX.rounded() * unit, y: y * unit,
                         count: Int(count), size: (lightsSize * 20).rounded() / 20 * unit, glow: lightsGlow, outline: lightsOutline, snow: snow)
    }
}

extension SnowConfig {
    /// Brings numbers from before the sliders had these limits back into them.
    mutating func limitLights() {
        func fit(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        let l = lightsPlace.limits
        (lightsX, lightsY) = (fit(lightsX, l.x), fit(lightsY, l.y))
        (lightsCount, lightsSize) = (fit(lightsCount, l.count), fit(lightsSize, l.size))
    }
}

extension LightsArt {
    /// A garland as an image, for the settings.
    func image(_ s: LightStrip, blink: LightBlink, time: Double, snow: (Double) -> Double = { _ in 0 }) -> CGImage? {
        guard let ctx = Self.context(s.w, s.h), let px = ctx.data?.assumingMemoryBound(to: UInt32.self) else { return nil }
        draw(s, levels: s.bulbs.map { Self.level(blink, bulb: $0.i, time) }, snow: s.bulbs.map { snow(s.together ?? $0.x + Double(s.ox)) }, into: px, stride: ctx.bytesPerRow / 4)
        return ctx.makeImage()
    }

    static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
}

extension LightStrip {
    /// In points, from the window's top-left corner, y down.
    func rect(_ unit: Double) -> CGRect { CGRect(x: Double(ox) / unit, y: Double(oy) / unit, width: Double(w) / unit, height: Double(h) / unit) }
}

extension SnowConfig {
    /// The same lights as one string along the bottom of the screen: it's treated as the top of a window that lies just below.
    var bottomString: SnowConfig {
        var c = self
        let spaced = lightsPlace == .tuck || lightsPlace == .dots
        c.windowLights = lightsString
        c.lightsActiveOnly = false
        c.lightsPlace = lightsPlace == .dots ? .dots : .tuck
        c.lightsX = spaced ? lightsX * 1.3 : 84
        c.lightsSize = (lightsPlace.inSnow ? lightsSize : 1.1) * 1.3
        (c.snowOnWindows, c.windowSnowDepth) = (snowOnGround, groundDepth)
        return c
    }
}

/// Christmas lights on windows.
///
/// Performance: every light is a small layer showing one of a few shared, ready-made pictures. When a
/// light blinks, its layer is pointed at another picture: nothing is drawn or copied. Windows covered
/// by others have no layers at all, nor do those that aren't in use (unless you want lights on all of
/// them). Moving a window only moves one layer.
final class LightsController {
    private final class Garland {
        let size: CGSize
        let strips: [LightStrip]
        var origin = CGPoint.zero           // the window's top-left corner, global CG coordinates
        var opacity: Float = 0              // where it is, or is fading to
        var leaving: TimeInterval?          // no longer in use since…
        var stands: [(up: Int, deep: Bool)] = []            // lights in the snow: where each one stands
        var visible: [[CGRect]]             // per strip, from the window's top-left corner, y down
        let shift: Double                   // so windows don't twinkle in step
        var layers: [ObjectIdentifier: CALayer] = [:]       // one per screen it's on
        var lights: [(k: Int, i: Int, level: Int, layer: CALayer)] = []
        init(size: CGSize, strips: [LightStrip], shift: Double) {
            self.size = size
            self.strips = strips
            self.shift = shift
            visible = strips.map { _ in [] }
        }
        func remove() {
            layers.values.forEach { $0.removeFromSuperlayer() }
            layers = [:]
            lights = []
        }
    }

    private var garlands: [CGWindowID: Garland] = [:]
    private var art: LightsArt?
    private var pictures: [Int: CGImage] = [:]
    private var unit = 1.0                  // pixels per point
    private var blink = LightBlink.steady
    private var settled = false
    private var fades = false               // out of the way of the pointer
    private var timer: Timer?
    private var screens: [ScreenSnow] = []

    // MARK: Layout

    /// Call after the window list was read. `held` is moved by `move(_:to:)` instead.
    func update(windows: [TrackedWindow], occluders: [CGRect], screens: [ScreenSnow], config c: SnowConfig, held: CGWindowID?,
                snow: (CGWindowID, CGFloat) -> CGFloat) {
        guard c.windowLights, !screens.isEmpty else { return clear() }
        let u = screens.map(\.pixelsPerPoint).max() ?? 1
        if art?.spec != c.lightSpec(unit: u) || u != unit {
            settled = !garlands.isEmpty         // only the look changed: no new fade
            clear()
            unit = u
            art = LightsArt(c.lightSpec(unit: u), unit: u)
        }
        self.screens = screens
        guard let art else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let newBlink = blink != c.lightsBlink
        let now = CACurrentMediaTime(), big = windows.filter { $0.frame.width >= 240 && $0.frame.height >= 140 }
        let lead = c.lightsActiveOnly ? Self.inUse(big) : nil
        var seen = Set<CGWindowID>()
        for w in big {
            if let lead, w.id != lead {             // fades out, then goes
                guard let g = garlands[w.id], g.size == w.frame.size, !g.layers.isEmpty else { continue }
                if g.leaving == nil { g.leaving = now }
                if now - g.leaving! > Self.leave { continue }
            } else { garlands[w.id]?.leaving = nil }
            let old = garlands[w.id].flatMap { $0.size == w.frame.size ? $0 : nil }
            let strips = old?.strips ?? art.strips(width: w.frame.width * u, height: w.frame.height * u)
            let front = occluders[..<w.occluderIndex]
            let shown = strips.map { Self.visible($0.rect(u), of: w.frame.origin, behind: front, standing: $0.inSnow) }
            guard shown.contains(where: { !$0.isEmpty }) else { continue }
            seen.insert(w.id)

            let g = old ?? Garland(size: w.frame.size, strips: strips, shift: Double(w.id % 97))
            if old == nil {
                if let before = garlands[w.id] { before.remove(); g.opacity = before.opacity }    // resized: no new fade
                else if settled { g.opacity = 1 }
                garlands[w.id] = g
            }
            if g.visible != shown {
                g.visible = shown
                if g.leaving != nil, !g.layers.isEmpty { g.opacity = g.layers.values.first?.presentation()?.opacity ?? 0 }
                g.remove()
            }
            if strips.first?.inSnow == true { settle(g, strips[0], width: w.frame.width) { snow(w.id, $0) } }
            place(g, at: w.frame, moving: w.id == held, blink: c.lightsBlink)
            if newBlink { paint(g, blink: c.lightsBlink) }
        }
        for (id, g) in garlands where !seen.contains(id) {
            g.remove()
            garlands[id] = nil
        }
        settled = false
        blink = c.lightsBlink
        fades = c.lightsFade
        fade()
        let every = blink.interval > 0 ? blink.interval : 1
        schedule(garlands.isEmpty ? 0 : fades ? min(every, 1.0 / 8) : blink.interval)
    }

    func clear() {
        if garlands.isEmpty && timer == nil && art == nil { return }
        garlands.values.forEach { $0.remove() }
        garlands = [:]
        art = nil
        pictures = [:]
        screens = []
        schedule(0)
        endSwing()
    }

    /// The window you're using: the front one, or the one a dialog or pop-up of the same app lies on.
    private static func inUse(_ windows: [TrackedWindow]) -> CGWindowID? {
        guard let first = windows.first else { return nil }
        let under = windows.dropFirst().first {
            $0.pid == first.pid && $0.frame.insetBy(dx: -8, dy: -8).contains(first.frame)
                && first.frame.width * first.frame.height < 0.6 * $0.frame.width * $0.frame.height
        }
        return (under ?? first).id
    }

    /// Lets the lights rise and sink with the snow under them.
    private func settle(_ g: Garland, _ s: LightStrip, width: CGFloat, _ snow: (CGFloat) -> CGFloat) {
        guard let art else { return }
        // The snow gets thin where a window in front cuts it.
        let cuts = g.visible[0].flatMap { [$0.minX, $0.maxX] }.filter { $0 > 1 && $0 < width - 1 }
        let stands = s.bulbs.map { b -> (up: Int, deep: Bool) in
            let x = (s.together ?? b.x + Double(s.ox)) / unit
            let near = cuts.reduce(14) { min($0, abs($1 - x)) } / 14
            return art.stand(snow(x) * (0.06 + 0.94 * sin(near * .pi / 2)) * unit)
        }
        guard !stands.elementsEqual(g.stands, by: ==) else { return }
        g.stands = stands
        for l in g.lights {
            l.layer.frame = frame(s, l.k, g)
            l.layer.contents = picture(l.i, l.level, deep: stands[l.k].deep)
        }
    }

    /// Where a light goes, from the window's top-left corner, y up.
    private func frame(_ s: LightStrip, _ k: Int, _ g: Garland) -> CGRect {
        guard let art else { return .zero }
        let q = art.square(s.bulbs[k]), d = Double(q.d) / unit, up = s.inSnow && k < g.stands.count ? g.stands[k].up : 0
        return CGRect(x: Double(s.ox + q.x) / unit, y: -Double(s.oy + q.y - up) / unit - d, width: d, height: d)
    }

    /// The parts of `r` (measured from `o`) that no window in front covers.
    /// `standing`: what stands on the edge goes away together with the edge below it.
    private static func visible(_ r: CGRect, of o: CGPoint, behind front: ArraySlice<CGRect>, standing: Bool) -> [CGRect] {
        var parts = [r]
        for f in front {
            var c = f.offsetBy(dx: -o.x, dy: -o.y)
            if standing, c.minY <= 1, c.maxY >= -3 { c = CGRect(x: c.minX, y: min(c.minY, r.minY), width: c.width, height: max(c.maxY, r.maxY) - min(c.minY, r.minY)) }
            guard c.intersects(r) else { continue }
            parts = parts.flatMap { p -> [CGRect] in
                let i = p.intersection(c)
                if i.isNull || i.isEmpty { return [p] }
                return [CGRect(x: p.minX, y: p.minY, width: p.width, height: i.minY - p.minY),
                        CGRect(x: p.minX, y: i.maxY, width: p.width, height: p.maxY - i.maxY),
                        CGRect(x: p.minX, y: i.minY, width: i.minX - p.minX, height: i.height),
                        CGRect(x: i.maxX, y: i.minY, width: p.maxX - i.maxX, height: i.height)].filter { $0.width >= 1 && $0.height >= 1 }
            }
            if parts.isEmpty { break }
        }
        return parts
    }

    private func place(_ g: Garland, at frame: CGRect, moving: Bool, blink: LightBlink) {
        let reach = frame.insetBy(dx: -40, dy: -120)
        if !moving { g.origin = frame.origin }
        for s in screens {
            // Once more over the menu bar, for windows right under it.
            let inBar = s.barHeight > 0 && frame.minY - s.cgScreenRect.minY < s.barHeight + 60
            for v in inBar ? [s.capsView, s.barView] : [s.capsView] {
                let key = ObjectIdentifier(v)
                if let l = g.layers[key] {
                    if !moving { l.position = s.local(frame.minX, frame.minY) }
                } else if s.cgScreenRect.intersects(reach) {
                    let l = build(g, blink: blink)
                    l.position = s.local(frame.minX, frame.minY)
                    l.opacity = g.opacity
                    (g.strips[0].inSnow ? v.snowLights : v.lights).addSublayer(l)
                    g.layers[key] = l
                }
            }
        }
    }

    private func build(_ g: Garland, blink: LightBlink) -> CALayer {
        let all = CALayer()
        guard let art else { return all }
        let t = Self.time + g.shift
        for (strip, parts) in zip(g.strips, g.visible) {
            let group = CALayer()           // leans when the window is dragged
            all.addSublayer(group)
            let path = CGMutablePath()
            for (k, p) in strip.wire.enumerated() {
                let q = CGPoint(x: (Double(strip.ox) + p.x) / unit, y: -(Double(strip.oy) + p.y) / unit)
                if k == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            for v in parts {
                let clip = CALayer()        // what other windows leave to see
                clip.masksToBounds = true
                clip.frame = CGRect(x: v.minX, y: -v.maxY, width: v.width, height: v.height)
                clip.bounds.origin = clip.frame.origin
                group.addSublayer(clip)
                if !strip.wire.isEmpty {
                    let wire = CAShapeLayer()
                    wire.path = path
                    wire.fillColor = nil
                    wire.lineWidth = 1
                    wire.lineJoin = .round
                    wire.contentsScale = unit
                    let c = LightsArt.wireColour
                    wire.strokeColor = CGColor(srgbRed: Double(c >> 16) / 255, green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255, alpha: 1)
                    clip.addSublayer(wire)
                }
                for (k, b) in strip.bulbs.enumerated() {
                    let r = self.frame(strip, k, g)
                    guard r.minX < clip.frame.maxX, r.maxX > clip.frame.minX, strip.inSnow || r.intersects(clip.frame) else { continue }
                    let l = CALayer(), level = LightsArt.level(blink, bulb: b.i, t)
                    l.frame = r
                    l.contents = picture(b.i, level, deep: strip.inSnow && k < g.stands.count && g.stands[k].deep)
                    clip.addSublayer(l)
                    g.lights.append((k, b.i, level, l))
                }
            }
        }
        return all
    }

    /// Light `i` at a brightness: made once, shared by all windows.
    private func picture(_ i: Int, _ level: Int, deep: Bool = false) -> CGImage? {
        guard let art else { return nil }
        let k = i == LightsArt.sprig ? i : i % art.variety, key = ((k + 1) * 16 + level) * 2 + (deep ? 1 : 0)
        if let p = pictures[key] { return p }
        let s = art.spec.place.inSnow ? art.snowSprite(k, level, deep: deep) : art.sprite(k, level)
        guard let ctx = LightsArt.context(s.d, s.d), let px = ctx.data?.assumingMemoryBound(to: UInt32.self) else { return nil }
        for y in 0..<s.d { for x in 0..<s.d { px[y * ctx.bytesPerRow / 4 + x] = s.px[y * s.d + x] } }
        pictures[key] = ctx.makeImage()
        return pictures[key]
    }

    // MARK: Blinking

    private static var time: Double { Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000) }

    private func schedule(_ interval: Double) {
        guard interval != timer?.timeInterval ?? 0 else { return }
        timer?.invalidate(); timer = nil
        guard interval > 0 else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.blinkNow() }
        t.tolerance = interval * 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func blinkNow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for g in garlands.values { paint(g, blink: blink) }
        CATransaction.commit()
        fade()
    }

    // MARK: Out of the way

    private static let faint: Float = 0.06
    private static let leave = 0.7          // seconds to fade away on a window you've left

    /// Lights fade while the pointer is near them, so tabs and titles are easy to read and click.
    /// They stay lit on a window being dragged. On a window you leave they fade out, on the next one in.
    private func fade() {
        let p = NSEvent.mouseLocation, q = CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.height ?? 0) - p.y)
        for (id, g) in garlands {
            let at = CGPoint(x: q.x - g.origin.x, y: q.y - g.origin.y)
            let near = fades && swinging != id && g.visible.contains {
                // Those in the snow cover nothing you'd read, so only when pointed at.
                $0.contains { (g.strips[0].inSnow ? $0.insetBy(dx: 0, dy: -2) : $0.insetBy(dx: -14, dy: -20)).contains(at) }
            }
            let to: Float = g.leaving != nil ? 0 : near ? Self.faint : 1
            guard to != g.opacity else { continue }
            for l in g.layers.values {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = l.presentation()?.opacity ?? g.opacity
                a.toValue = to
                a.duration = g.leaving != nil ? Self.leave - 0.1 : near ? 0.18 : 0.5
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                l.opacity = to
                l.add(a, forKey: "fade")
            }
            g.opacity = to
        }
    }

    private func paint(_ g: Garland, blink: LightBlink) {
        let t = Self.time + g.shift
        for k in g.lights.indices {
            let i = g.lights[k].i, level = LightsArt.level(blink, bulb: i, t)
            guard level != g.lights[k].level else { continue }
            g.lights[k].level = level
            let at = g.lights[k].k
            g.lights[k].layer.contents = picture(i, level, deep: g.strips[0].inSnow && at < g.stands.count && g.stands[at].deep)
        }
    }

    // MARK: Moving and swinging

    private var swinging: CGWindowID?
    private var swingTimer: Timer?
    private var lean = 0.0, leanSpeed = 0.0, lastX = 0.0, lastSwing: TimeInterval = 0

    /// Moves the lights of the window being dragged (its top-left corner, global CG coordinates).
    func move(_ id: CGWindowID, to p: CGPoint) {
        guard let g = garlands[id] else { return }
        g.origin = p
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for s in screens { for v in [s.capsView, s.barView] { g.layers[ObjectIdentifier(v)]?.position = s.local(p.x, p.y) } }
        CATransaction.commit()
        if swinging != id { endSwing(); swinging = id; lastX = p.x }
        leanSpeed = max(-260, min(260, leanSpeed - (p.x - lastX) * 5))
        lastX = p.x
        if swingTimer == nil, abs(leanSpeed) > 5 {
            lastSwing = CACurrentMediaTime()
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.swing() }
            RunLoop.main.add(t, forMode: .common)
            swingTimer = t
        }
    }

    private func swing() {
        let now = CACurrentMediaTime(), dt = min(0.03, now - lastSwing)
        lastSwing = now
        leanSpeed += (-lean * 70 - leanSpeed * 5) * dt
        lean += leanSpeed * dt
        guard let id = swinging, garlands[id] != nil, abs(lean) > 0.3 || abs(leanSpeed) > 3 else { return endSwing() }
        applyLean()
    }

    private func applyLean() {
        guard let id = swinging, let g = garlands[id] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in g.layers.values {
            for (k, s) in g.strips.enumerated() where k < l.sublayers?.count ?? 0 {
                l.sublayers?[k].setAffineTransform(CGAffineTransform(a: 1, b: 0, c: -lean * 0.55 * unit / s.reach, d: 1, tx: 0, ty: 0))
            }
        }
        CATransaction.commit()
    }

    private func endSwing() {
        swingTimer?.invalidate(); swingTimer = nil
        lean = 0; leanSpeed = 0
        applyLean()
        swinging = nil
    }
}
