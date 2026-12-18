import AppKit

enum SnowPalette {
    static let fill = NSColor(calibratedRed: 0.975, green: 0.985, blue: 1.0, alpha: 1)
    static let shadow = NSColor(calibratedRed: 0.42, green: 0.5, blue: 0.66, alpha: 0.5)
}

/// Everything snowy on one screen: falling snow (Metal), snow caps and drift (Core Animation).
final class ScreenSnow {
    /// The screen's frame in global Cocoa coordinates (origin bottom-left of main display).
    let screenFrame: CGRect
    let renderer: SnowRenderer
    let shapesView: SnowShapesView
    private var size: CGSize { screenFrame.size }
    private(set) var isVisible = true

    private var groundFill: [CGFloat] = []
    private var groundShape: [CGFloat] = []
    private var groundGrowth: [CGFloat] = []
    private var groundSeed: CGFloat = 0
    private let groundColumn: CGFloat = 4
    private var groundRedrawTimer: TimeInterval = 0
    private(set) var meltingGround = false

    init(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        let rect = NSRect(origin: .zero, size: screenFrame.size)
        renderer = SnowRenderer(frame: rect)
        shapesView = SnowShapesView(frame: rect)
        buildGround()
    }

    // MARK: Coordinates

    private var mainScreenHeight: CGFloat { NSScreen.screens.first?.frame.height ?? screenFrame.height }

    /// Global CG point (top-left origin) → this screen's view coordinates (bottom-left origin).
    private func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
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
        renderer.wake()
    }

    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible { renderer.isVisible = true }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.6
            renderer.animator().alphaValue = visible ? 1 : 0
            shapesView.animator().alphaValue = visible ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self, !self.isVisible else { return }
            self.renderer.isVisible = false   // lets the render loop stop
        })
    }

    // MARK: Snow on windows

    private var lastCapSignature: [CGFloat] = []
    private var capRedrawTimer: TimeInterval = 0

    /// Paths are rebuilt immediately only when window geometry changes;
    /// slow snow growth is redrawn every 2 seconds.
    func drawCaps(_ segments: [CapSegment], dt: TimeInterval) {
        let signature: [CGFloat] = segments.flatMap { seg -> [CGFloat] in
            [seg.edgeY, seg.points.first?.x ?? 0, seg.points.last?.x ?? 0]
        }
        capRedrawTimer -= dt
        guard signature != lastCapSignature || capRedrawTimer <= 0 else { return }
        lastCapSignature = signature
        capRedrawTimer = 2

        let path = CGMutablePath()
        let screen = cgScreenRect.insetBy(dx: -40, dy: -40)
        for seg in segments {
            guard let first = seg.points.first, let last = seg.points.last,
                  last.x > screen.minX, first.x < screen.maxX,
                  seg.edgeY > screen.minY, seg.edgeY < screen.maxY else { continue }
            let base = local(0, seg.edgeY).y - 2   // tuck 2 pt into the window's top edge
            let pts = seg.points.map { CGPoint(x: $0.x - screenFrame.minX, y: base + 2 + $0.h) }
            Self.addMound(to: path, points: pts, baseY: base)
        }
        shapesView.setCaps(path.isEmpty ? nil : path)
    }

    private static func addMound(to path: CGMutablePath, points pts: [CGPoint], baseY: CGFloat) {
        guard pts.count >= 2 else { return }
        path.move(to: CGPoint(x: pts[0].x, y: baseY))
        path.addLine(to: pts[0])
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            path.addQuadCurve(to: mid, control: pts[i - 1])
        }
        path.addLine(to: pts[pts.count - 1])
        path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: baseY))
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
        groundFill = Array(repeating: 0.42, count: n)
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

        guard c.snowOnGround else { shapesView.setGround(nil); return }
        let maxH = CGFloat(c.groundDepth)
        let pts = groundFill.indices.map { i in
            CGPoint(x: CGFloat(i) * groundColumn, y: groundFill[i] * groundShape[i] * maxH)
        }
        let path = CGMutablePath()
        Self.addMound(to: path, points: pts, baseY: -2)
        shapesView.setGround(path)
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
    }

    func meltGround() { meltingGround = true }

    // MARK: Falling clumps

    func burst(_ b: SnowBurst) {
        let tl = local(b.rect.minX, b.rect.minY)
        let rect = CGRect(x: tl.x, y: tl.y - b.rect.height, width: b.rect.width, height: b.rect.height)
        guard rect.maxX > 0, rect.minX < size.width, rect.maxY > 0, rect.minY < size.height else { return }

        let count = Int(min(600, max(14, rect.width * b.depth / 10)))
        let items = (0..<count).map { _ -> (p0: CGPoint, v0: CGVector, delay: Float, life: Float, size: Float) in
            let angle = CGFloat.pi / 2 + .random(in: -0.45 * .pi ... 0.45 * .pi)
            let speed = max(0, 70 + CGFloat.random(in: -55...110))
            return (CGPoint(x: .random(in: rect.minX...rect.maxX), y: .random(in: rect.minY...rect.maxY)),
                    CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed),
                    .random(in: 0...0.1), .random(in: 2.5...3.5), .random(in: 3...12))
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
}

/// Transparent, click-through view drawing the snow caps and the drift with CAShapeLayers.
final class SnowShapesView: NSView {
    private let capEdge = CAShapeLayer()
    private let cap = CAShapeLayer()
    private let groundEdge = CAShapeLayer()
    private let ground = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()       // layer-hosting view: origin bottom-left, like the scene
        wantsLayer = true
        autoresizingMask = [.width, .height]
        let noAnimation: [String: CAAction] = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "opacity": NSNull()]
        for (l, color, dy) in [(capEdge, SnowPalette.shadow, -1.5), (cap, SnowPalette.fill, 0.0),
                               (groundEdge, SnowPalette.shadow, 1.5), (ground, SnowPalette.fill, 0.0)] {
            l.fillColor = color.cgColor
            l.strokeColor = nil
            l.actions = noAnimation
            l.frame = CGRect(x: 0, y: dy, width: frame.width, height: frame.height)
            layer?.addSublayer(l)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        layer?.contentsScale = scale
        [capEdge, cap, groundEdge, ground].forEach { $0.contentsScale = scale }
    }

    func setCaps(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cap.path = path
        capEdge.path = path
        CATransaction.commit()
    }

    func setGround(_ path: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground.path = path
        groundEdge.path = path
        CATransaction.commit()
    }
}
