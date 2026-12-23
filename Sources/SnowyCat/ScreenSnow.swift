import AppKit

/// Everything snowy on one screen: falling snow (Metal), snow on windows and the drift (Core Animation).
final class ScreenSnow {
    /// The screen's frame in global Cocoa coordinates (origin bottom-left of main display).
    let screenFrame: CGRect
    let renderer: SnowRenderer
    /// Snow on windows and the drift: in its own, lower window, behind the Dock and pop-ups.
    let capsView: SnowShapesView
    /// The same snow once more, for the strip over the menu bar (see `OverlayWindow.bar`).
    let barView: SnowShapesView
    var barHeight: CGFloat = 0 { didSet { if barHeight != oldValue { lastCapSignature = [-1] } } }
    var size: CGSize { screenFrame.size }
    private(set) var isVisible = true

    private var groundFill: [CGFloat] = []
    private var groundShape: [CGFloat] = []
    private var groundGrowth: [CGFloat] = []
    private var groundDelay: [CGFloat] = []
    private var groundSeed: CGFloat = 0
    private let groundColumn: CGFloat = 4
    private var groundRedrawTimer: TimeInterval = 0
    private var groundDrawn: (fill: CGFloat, depth: CGFloat)?   // what's on screen (nil: nothing)
    private(set) var meltingGround = false

    init(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        let rect = NSRect(origin: .zero, size: screenFrame.size)
        renderer = SnowRenderer(frame: rect)
        capsView = SnowShapesView(frame: rect)
        barView = SnowShapesView(frame: rect)
        barView.autoresizingMask = []
        buildGround()
    }

    var pixelsPerPoint: CGFloat { min(2, capsView.window?.backingScaleFactor ?? 1) }

    // MARK: Coordinates

    private var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? screenFrame.height }

    /// Global CG point (top-left origin) → this screen's view coordinates (bottom-left origin).
    func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x - screenFrame.minX, y: (mainScreenHeight - y) - screenFrame.minY)
    }

    /// This screen's rect in global CG coordinates.
    var cgScreenRect: CGRect {
        CGRect(x: screenFrame.minX, y: mainScreenHeight - screenFrame.maxY,
               width: screenFrame.width, height: screenFrame.height)
    }

    // MARK: Settings & visibility

    func apply(_ c: SnowConfig, boost: CGFloat, fps: Int) {
        let density = c.fallingSnow ? Float(3 + 42 * c.intensity) / 45 : 0
        renderer.targetActive = Float(size.width) / 1000 * SnowRenderer.flakesPer1000
            * density * min(Float(boost), SnowRenderer.maxBoost)
        renderer.sizeScale = Float(0.6 + 0.8 * c.flakeSize)
        renderer.speedScale = Float(0.85 + 0.4 * c.intensity)
        renderer.windSpeed = Float(c.wind * 60)
        renderer.framesPerSecond = fps
        renderer.resolutionScale = fps <= 20 ? 0.5 : 1
        renderer.look = c.flakeLook
        renderer.strength = Float(c.flakeStrength * 2)
        renderer.tint = c.snowTint
        renderer.wake()
        for v in [capsView, barView] { v.style(tint: c.snowTint, edge: c.snowEdge) }
    }

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible { renderer.isVisible = true }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.6
            renderer.animator().alphaValue = visible ? 1 : 0
            capsView.animator().alphaValue = visible ? 1 : 0
            barView.animator().alphaValue = visible ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self, !self.isVisible else { return }
            self.renderer.isVisible = false   // lets the render loop stop
        })
    }

    // MARK: Snow on windows

    private var lastCapSignature: [CGFloat] = []

    /// Paths are rebuilt only when windows move or the snow has grown by a fifth of a point.
    /// The snow of the window being moved (`carried`) is drawn relative to that window, in a layer
    /// of its own, so moving it costs next to nothing (see `carry(to:)`).
    func drawCaps(_ all: [CapSegment], carried: CGWindowID?) {
        drawCarried(carried == nil ? [] : all.filter { $0.id == carried })
        let segments = carried == nil ? all : all.filter { $0.id != carried }
        var signature: [CGFloat] = []
        signature.reserveCapacity(segments.count * 4)
        for seg in segments {
            let mean = seg.points.reduce(0) { $0 + $1.h } / CGFloat(max(1, seg.points.count))
            signature += [seg.edgeY, seg.points.first?.x ?? 0, seg.points.last?.x ?? 0, (mean * 5).rounded()]
        }
        guard signature != lastCapSignature else { return }
        lastCapSignature = signature

        let path = CGMutablePath(), inBar = CGMutablePath()
        let barBottom = cgScreenRect.minY + barHeight
        let screen = cgScreenRect.insetBy(dx: -40, dy: -40)
        for seg in segments {
            guard let first = seg.points.first, let last = seg.points.last,
                  last.x > screen.minX, first.x < screen.maxX,
                  seg.edgeY > screen.minY, seg.edgeY < screen.maxY else { continue }
            let edge = local(0, seg.edgeY).y
            let pts = seg.points.map { CGPoint(x: $0.x - screenFrame.minX, y: edge + $0.h) }
            Self.addMound(to: path, points: pts, edge: edge)
            if barHeight > 0, seg.edgeY - (seg.points.map(\.h).max() ?? 0) - 4 < barBottom {
                Self.addMound(to: inBar, points: pts, edge: edge)
            }
        }
        capsView.setCaps(path.isEmpty ? nil : path)
        barView.setCaps(inBar.isEmpty ? nil : inBar)
    }

    private var carriedSignature: [CGFloat] = []

    private func drawCarried(_ segments: [CapSegment]) {
        if segments.isEmpty, carriedSignature.isEmpty { return }
        var signature: [CGFloat] = []
        for seg in segments {
            let mean = seg.points.reduce(0) { $0 + $1.h } / CGFloat(max(1, seg.points.count))
            signature += [(seg.points.first?.x ?? 0) - seg.origin.x, (seg.points.last?.x ?? 0) - seg.origin.x, (mean * 5).rounded()]
        }
        guard signature != carriedSignature else { return }
        let starting = carriedSignature.isEmpty
        carriedSignature = signature
        let path = CGMutablePath()
        for seg in segments {
            Self.addMound(to: path, points: seg.points.map { CGPoint(x: $0.x - seg.origin.x, y: $0.h) }, edge: 0)
        }
        for v in [capsView, barView] { v.setCarried(path.isEmpty || (v === barView && barHeight == 0) ? nil : path) }
        if starting, let o = segments.first?.origin { carry(to: o) }
    }

    /// Moves the carried snow along with its window (top-left corner, global CG coordinates).
    func carry(to origin: CGPoint) {
        let p = local(origin.x, origin.y)
        capsView.moveCarried(to: p)
        if barHeight > 0 { barView.moveCarried(to: p) }
    }

    private static func addMound(to path: CGMutablePath, points pts: [CGPoint], edge: CGFloat) {
        guard pts.count >= 2 else { return }
        path.move(to: pts[0])
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            path.addQuadCurve(to: mid, control: pts[i - 1])
        }
        path.addLine(to: pts[pts.count - 1])
        // Underneath: tucked up to 2 pt into the edge, less where the snow is still thin.
        let deepest = pts.reduce(0) { max($0, $1.y - edge) }
        let tuck = min(2, deepest * 0.5), inset = min(4, (pts[pts.count - 1].x - pts[0].x) / 3)
        path.addLine(to: CGPoint(x: pts[pts.count - 1].x - inset, y: edge - tuck))
        path.addLine(to: CGPoint(x: pts[0].x + inset, y: edge - tuck))
        path.closeSubpath()
    }

    // MARK: Snow on the ground

    private func buildGround() {
        let n = max(3, Int(size.width / groundColumn) + 1)
        let seed = CGFloat.random(in: 0..<100)
        groundSeed = seed
        groundShape = (0..<n).map { i in
            let x = CGFloat(i) * groundColumn
            return 0.64 + 0.2 * sin(x / 170 + seed) + 0.12 * sin(x / 53 + seed * 1.7) + 0.04 * sin(x / 23 + seed * 2.9)
        }
        groundGrowth = (0..<n).map { i in 1 + 0.5 * sin(CGFloat(i) * groundColumn / 97 + seed * 0.7) }
        groundDelay = (0..<n).map { i in SnowGrowth.delay(CGFloat(i) * groundColumn, seed: seed) }
        groundFill = Array(repeating: 0, count: n)
    }

    func updateGround(_ c: SnowConfig, dt: TimeInterval, boost: CGFloat) {
        if meltingGround {
            var anyLeft = false
            for i in groundFill.indices {
                groundFill[i] = max(0, groundFill[i] - CGFloat(dt) * 0.6)
                anyLeft = anyLeft || groundFill[i] > 0
            }
            meltingGround = anyLeft
        } else if c.fallingSnow {
            let rate = CGFloat(dt / (900 - 700 * c.accumulation)) * CGFloat(0.5 + c.intensity) * boost
            for i in groundFill.indices where groundFill[i] < 1 {
                groundFill[i] = min(1, groundFill[i] + rate * groundGrowth[i])
            }
        }

        groundRedrawTimer -= dt
        guard groundRedrawTimer <= 0 || meltingGround else { return }
        groundRedrawTimer = 1

        guard c.snowOnGround else {
            if groundDrawn != nil { capsView.setGround(nil); groundDrawn = nil }
            return
        }
        let maxH = CGFloat(c.groundDepth)
        // Skip the redraw until the drift has changed by a visible amount (about a fifth of a point).
        let total = groundFill.reduce(0, +) / CGFloat(groundFill.count)
        if let d = groundDrawn, d.depth == maxH, abs(d.fill - total) * maxH < 0.2 { return }
        groundDrawn = (total, maxH)
        let pts = groundFill.indices.map { i in
            CapPoint(x: CGFloat(i) * groundColumn, h: SnowGrowth.settled(groundFill[i], delay: groundDelay[i]) * groundShape[i] * maxH)
        }
        let path = CGMutablePath()
        for patch in SnowGrowth.patches(pts) {
            Self.addMound(to: path, points: patch.map { CGPoint(x: $0.x, y: $0.h) }, edge: 0)
        }
        capsView.setGround(path.isEmpty ? nil : path)
    }

    /// How deep the snow along the bottom is, `x` points from the left.
    func groundDepth(at x: CGFloat, _ c: SnowConfig) -> CGFloat {
        guard c.snowOnGround, groundDrawn != nil else { return 0 }
        let i = max(0, min(groundFill.count - 1, Int((x / groundColumn).rounded())))
        let h = SnowGrowth.settled(groundFill[i], delay: groundDelay[i]) * groundShape[i] * CGFloat(c.groundDepth)
        return h < SnowGrowth.visible ? 0 : h
    }

    private func addToGround(x0: CGFloat, x1: CGFloat, amount: CGFloat) {
        guard !groundFill.isEmpty else { return }
        let i0 = max(0, Int(x0 / groundColumn)), i1 = min(groundFill.count - 1, Int(x1 / groundColumn))
        guard i0 <= i1 else { return }
        // Soft hump, highest in the middle of where the snow fell.
        let span = CGFloat(max(1, i1 - i0))
        for i in i0...i1 {
            let t = CGFloat(i - i0) / span
            let hump = 0.35 + 0.65 * sin(t * .pi)
            groundFill[i] = min(1, groundFill[i] + amount * hump * (1 + 0.25 * sin(CGFloat(i) / 9 + groundSeed)))
        }
        groundRedrawTimer = 0
        if groundDrawn != nil { groundDrawn?.fill = -1 }   // local change: always redraw
    }

    func meltGround() { meltingGround = true }

    // MARK: Falling clumps

    func burst(_ b: SnowBurst) {
        let tl = local(b.rect.minX, b.rect.minY)
        let rect = CGRect(x: tl.x, y: tl.y - b.rect.height, width: b.rect.width, height: b.rect.height)
        guard rect.maxX > 0, rect.minX < size.width, rect.maxY > 0, rect.minY < size.height else { return }

        if b.style != .clumps { return breakOff(b, rect) }

        let count = Self.about(min(600, rect.width * b.depth / 10)), biggest = 4 + 8 * min(1, b.depth / 10)
        let items = (0..<count).map { _ -> FallingPiece in
            let angle = CGFloat.pi / 2 + .random(in: -0.45 * .pi ... 0.45 * .pi)
            let speed = max(0, 70 + CGFloat.random(in: -55...110))
            return FallingPiece(p: CGPoint(x: .random(in: rect.minX...rect.maxX), y: .random(in: rect.minY...rect.maxY)),
                                v: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed),
                                delay: .random(in: 0...0.1), life: .random(in: 2.5...3.5), size: .random(in: 3...biggest), gravity: 1400)
        }
        renderer.addClumps(items)

        // Some of it lands on the ground pile.
        let fall = sqrt(2 * max(rect.minY, 1) / 1400)
        let x0 = max(0, rect.minX), x1 = min(size.width, rect.maxX)
        let amount = min(0.35, b.depth / 60)
        DispatchQueue.main.asyncAfter(deadline: .now() + fall) { [weak self] in
            self?.addToGround(x0: x0, x1: x1, amount: amount)
        }
    }

    /// A whole number that is `x` on average, so a little snow gives a few pieces and next to none gives none.
    private static func about(_ x: CGFloat) -> Int { Int(x + .random(in: 0..<1)) }

    /// One slab (chunks) or a pinch of crumbs (curtain): falls, then bursts into powder where it lands.
    /// As much falls as was lying there: thin snow only makes crumbs.
    /// Everything is worked out once, here; the GPU does the moving.
    private func breakOff(_ b: SnowBurst, _ rect: CGRect) {
        let gravity: CGFloat = 800
        let i = Int(rect.midX / groundColumn)
        let floor = groundFill.indices.contains(i) && groundDrawn != nil ? groundFill[i] * 10 + 2 : 2
        func landing(_ y: CGFloat, _ vy: CGFloat) -> CGFloat { (vy + sqrt(max(0, vy * vy + 2 * gravity * max(1, y - floor)))) / gravity }
        var items: [FallingPiece] = []
        func crumb(_ x: CGFloat, _ y: CGFloat, _ v: CGVector, _ size: CGFloat) -> (x: CGFloat, t: CGFloat) {
            let t = landing(y, v.dy)
            items.append(FallingPiece(p: CGPoint(x: x, y: y), v: v, delay: b.delay, life: t, size: size, gravity: gravity, kind: .crumb))
            return (x + v.dx * t, t)
        }
        func puff(_ x: CGFloat, _ spread: CGFloat, _ t: CGFloat, _ n: Int, _ size: ClosedRange<CGFloat>) {
            for _ in 0..<n {
                items.append(FallingPiece(p: CGPoint(x: x + .random(in: -spread...spread), y: floor + 2),
                                          v: CGVector(dx: .random(in: -85...85), dy: .random(in: 20...160)),
                                          delay: b.delay + t, life: .random(in: 0.3...0.8), size: .random(in: size), gravity: gravity, kind: .dust))
            }
        }

        let plenty = min(1, b.depth / 11)               // 1: a good layer of snow
        var landed = rect.midX, time: CGFloat = 0
        if b.style == .chunks, b.depth > 3.5 {
            // A slab is never thinner than a third of its width: from thin snow it's a smaller one, not a thicker one.
            let width = min(rect.width, sqrt(rect.width * b.depth / 0.3)), height = rect.width * b.depth / width
            let v = CGVector(dx: b.dir * .random(in: 5...50) + .random(in: -30...30), dy: .random(in: 0...30))
            time = landing(rect.midY, v.dy)
            landed = rect.midX + v.dx * time
            items.append(FallingPiece(p: CGPoint(x: rect.midX, y: rect.midY), v: v, delay: b.delay, life: time, size: width,
                                      gravity: gravity, kind: .chunk, height: height, spin: .random(in: -2.4...2.4), seed: .random(in: 0...6)))
            for _ in 0..<Self.about(3 * plenty) {
                _ = crumb(.random(in: rect.minX...rect.maxX), rect.minY + 2, CGVector(dx: .random(in: -30...30), dy: .random(in: -30...0)), .random(in: 2...5))
            }
            puff(landed, width / 2, time, Self.about(14 * plenty), 3...(3 + 5 * plenty))
        } else {
            for _ in 0..<Self.about(rect.width * b.depth / 18) {
                let c = crumb(.random(in: rect.minX...rect.maxX), .random(in: rect.minY...rect.maxY),
                              CGVector(dx: b.dir * 10 + .random(in: -45...45), dy: .random(in: -40...20)), .random(in: 2...(3 + 5 * plenty)))
                if Bool.random() && Bool.random() { puff(c.x, 2, c.t, 2, 2...4) }
                (landed, time) = (c.x, c.t)
            }
        }
        renderer.addClumps(items)

        let half = rect.width / 2, amount = min(0.35, b.depth / 60)
        DispatchQueue.main.asyncAfter(deadline: .now() + b.delay + time) { [weak self] in
            guard let self else { return }
            self.addToGround(x0: max(0, landed - half), x1: min(self.size.width, landed + half), amount: amount)
        }
    }
}

/// Transparent, click-through view drawing the snow caps and the drift with CAShapeLayers.
final class SnowShapesView: NSView {
    let lights = CALayer()                      // Christmas lights, just under the snow
    let snowLights = CALayer()                  // the ones standing in it
    private let capEdge = CAShapeLayer()
    private let cap = CAShapeLayer()
    private let carrier = CALayer()             // moves with the window being dragged
    private let carriedEdge = CAShapeLayer()
    private let carried = CAShapeLayer()
    private let groundEdge = CAShapeLayer()
    private let ground = CAShapeLayer()
    private let capHalo = SnowShapesView.halo(), carriedHalo = SnowShapesView.halo(), groundHalo = SnowShapesView.halo()

    /// Three strokes, wide to narrow, that add up to a soft edge.
    private static let haloStrokes: [(width: CGFloat, alpha: CGFloat)] = [(8, 0.04), (5, 0.07), (2.4, 0.11)]
    private static func halo() -> [CAShapeLayer] { haloStrokes.map { _ in CAShapeLayer() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()       // layer-hosting view: origin bottom-left, like the scene
        wantsLayer = true
        autoresizingMask = [.width, .height]
        layer?.addSublayer(lights)
        let noAnimation: [String: CAAction] = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
        for (l, dy) in capHalo.map({ ($0, -0.5) }) + [(capEdge, -1.5), (cap, 0.0)]
            + groundHalo.map({ ($0, 0.0) }) + [(groundEdge, 1.0), (ground, 0.0)] {
            l.actions = noAnimation
            l.frame = CGRect(x: 0, y: dy, width: frame.width, height: frame.height)
            layer?.addSublayer(l)
        }
        carrier.actions = noAnimation
        layer?.insertSublayer(carrier, below: groundHalo[0])
        for (l, dy) in carriedHalo.map({ ($0, -0.5) }) + [(carriedEdge, -1.5), (carried, 0.0)] {
            l.actions = noAnimation
            l.position = CGPoint(x: 0, y: dy)
            carrier.addSublayer(l)
        }
        layer?.addSublayer(snowLights)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        layer?.contentsScale = scale
        (capHalo + carriedHalo + groundHalo + [capEdge, cap, carriedEdge, carried, groundEdge, ground]).forEach { $0.contentsScale = scale }
    }

    /// Shadow and halo are see-through copies of the shape, a few strokes wide: no blurring, so they cost next to nothing.
    func style(tint: SnowTint, edge: SnowEdge) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let dark = tint.deep * SIMD3(0.55, 0.6, 0.64)
        for l in [capEdge, carriedEdge, groundEdge] {
            l.isHidden = edge != .shadow && edge != .both
            l.fillColor = dark.cgColor(0.3)
            l.strokeColor = dark.cgColor(0.13)
            l.lineWidth = 2.5
        }
        for halo in [capHalo, carriedHalo, groundHalo] {
            for (l, s) in zip(halo, Self.haloStrokes) {
                l.isHidden = edge != .halo
                l.fillColor = nil
                l.strokeColor = dark.cgColor(s.alpha)
                l.lineWidth = s.width
                l.lineJoin = .round
            }
        }
        for l in [cap, carried, ground] {
            l.fillColor = tint.fill.cgColor()
            l.strokeColor = edge == .outline || edge == .both ? tint.deep.cgColor(0.35) : nil
            l.lineWidth = 1
        }
        CATransaction.commit()
    }

    func setCaps(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cap.path = path
        capEdge.path = path
        capHalo.forEach { $0.path = path }
        CATransaction.commit()
    }

    func setCarried(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        carried.path = path
        carriedEdge.path = path
        carriedHalo.forEach { $0.path = path }
        CATransaction.commit()
    }

    func moveCarried(to p: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        carrier.position = p
        CATransaction.commit()
    }

    func setGround(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground.path = path
        groundEdge.path = path
        groundHalo.forEach { $0.path = path }
        CATransaction.commit()
    }
}
