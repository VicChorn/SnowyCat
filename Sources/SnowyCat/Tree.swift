import AppKit
import Combine
import QuartzCore

/// The Christmas tree: a draggable pixel-art tree with twinkling lights and a soft glow.
/// Snow builds up on its branches while it snows; shake it (drag it quickly left and right),
/// use "Shake it all off", or pick "Shake off the snow" from its menu, and the snow tumbles down.
final class TreeController: NSObject {
    private let settings: AppSettings
    private var window: FireplaceWindow?
    private var view: FireplaceView?
    private var glowWindow: NSWindow?
    private let glow = CAGradientLayer()
    private var cancellables = Set<AnyCancellable>()

    private var style: TreeStyle?
    private var scale: CGFloat = 0
    private var frame = 0
    private var snow: Double = 0                 // 0…4 (drawn level is the whole part)
    private var drawnKey = ""
    private var cache: [String: CGImage] = [:]
    private var cachedStage = -1
    private var animTimer: Timer?
    private var active = true
    private var dragHistory: [(t: TimeInterval, x: CGFloat)] = []
    private var shakeCooldown: TimeInterval = 0
    private var debugShaken = false

    /// Snow that falls off (in global CG coordinates, like the window tracker's bursts).
    var onBurst: ((SnowBurst) -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
        settings.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] c in self?.apply(c) }
            .store(in: &cancellables)
    }

    func setActive(_ value: Bool) {
        guard value != active else { return }
        active = value
        apply(settings.config)
    }

    func setScreenshotHidden(_ hidden: Bool) {
        window?.alphaValue = hidden ? 0 : 1
        glowWindow?.alphaValue = hidden ? 0 : 1
    }

    func screensChanged() {
        guard let window else { return }
        if !isOnSomeScreen(window.frame) { moveToDefaultPosition() }
    }

    var visibleFrame: NSRect? { window?.isVisible == true ? window?.frame : nil }

    func resetPosition() { moveToDefaultPosition() }

    /// Called from the overlay's update loop: snow builds up while it's snowing.
    func update(dt: TimeInterval, config c: SnowConfig, boost: CGFloat) {
        guard window?.isVisible == true, c.fallingSnow, snow < 4 else { return }
        let secondsToFull = 600 - 560 * c.accumulation
        snow = min(4, snow + 4 * dt / secondsToFull * (0.5 + c.intensity) * Double(boost))
        render()
        // Debug: `--pets-debug` shakes a full tree once, to try the knock-off.
        if snow >= 4, CommandLine.arguments.contains("--pets-debug"), !debugShaken {
            debugShaken = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.knockOff() }
        }
    }

    /// Knocks all the snow off, with a little wobble.
    func knockOff() {
        guard let w = window, w.isVisible, snow >= 1 else { snow = 0; render(); return }
        let level = CGFloat(Int(snow))
        snow = 0
        render()
        wobble()
        let mainH = NSScreen.screens.first?.frame.height ?? 0
        let f = w.frame
        let depth = level * 3 * scale / 4
        if CommandLine.arguments.contains("--pets-debug") { FileHandle.standardError.write(Data("[tree] shaken: snow falls (depth \(Int(depth)))\n".utf8)) }
        onBurst?(SnowBurst(rect: CGRect(x: f.minX + 4 * scale, y: mainH - f.maxY + 6 * scale,
                                        width: f.width - 8 * scale, height: f.height * 0.62), depth: depth))
    }

    // MARK: Settings

    private func apply(_ c: SnowConfig) {
        let show = c.christmasTree && active
        guard show else {
            window?.orderOut(nil)
            stopAnimating()
            return
        }
        let w = window ?? makeWindow()
        let newScale = CGFloat(c.treeSize.rounded())
        if style != c.treeStyle || scale != newScale {
            let first = style == nil
            let old = w.frame
            style = c.treeStyle
            scale = newScale
            cache.removeAll()
            drawnKey = ""
            let size = NSSize(width: CGFloat(TreeArt.width) * scale, height: CGFloat(TreeArt.height) * scale)
            if first {
                if let x = c.treeX, let y = c.treeY, isOnSomeScreen(NSRect(origin: NSPoint(x: x, y: y), size: size)) {
                    w.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
                } else {
                    w.setFrame(NSRect(origin: .zero, size: size), display: true)
                    moveToDefaultPosition()
                }
            } else {
                w.setFrame(NSRect(x: (old.midX - size.width / 2).rounded(), y: old.minY, width: size.width, height: size.height), display: true)
            }
            layoutGlow()
            render()
        }
        let level: NSWindow.Level = c.treeOnTop ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if w.level != level { w.level = level; glowWindow?.level = level }
        let shared: NSWindow.SharingType = c.hideFromScreenCapture ? .none : .readOnly
        w.sharingType = shared; glowWindow?.sharingType = shared
        if !w.isVisible {
            w.orderFrontRegardless()
            if let g = glowWindow, g.parent == nil { w.addChildWindow(g, ordered: .below) }
        }
        updateAnimation()
    }

    private func makeWindow() -> FireplaceWindow {
        let w = FireplaceWindow()
        let v = FireplaceView(frame: .zero)
        v.autoresizingMask = [.width, .height]
        v.onMoved = { [weak self] in self?.savePosition() }
        v.onDrag = { [weak self] in self?.dragged() }
        v.menuProvider = { [weak self] in self?.contextMenu() }
        w.contentView = v
        window = w
        view = v

        let g = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        g.isOpaque = false
        g.backgroundColor = .clear
        g.hasShadow = false
        g.ignoresMouseEvents = true
        g.isReleasedWhenClosed = false
        g.collectionBehavior = w.collectionBehavior
        let host = NSView()
        host.layer = CALayer()
        host.wantsLayer = true
        glow.type = .radial
        glow.colors = [NSColor(red: 1, green: 0.85, blue: 0.45, alpha: 0.2).cgColor,
                       NSColor(red: 1, green: 0.75, blue: 0.4, alpha: 0.07).cgColor,
                       NSColor(red: 1, green: 0.7, blue: 0.4, alpha: 0).cgColor]
        glow.locations = [0, 0.5, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.actions = ["opacity": NSNull(), "bounds": NSNull(), "position": NSNull()]
        host.layer?.addSublayer(glow)
        g.contentView = host
        glowWindow = g
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: w)
        return w
    }

    private func layoutGlow() {
        guard let w = window, let g = glowWindow else { return }
        let radius = CGFloat(TreeArt.height) * scale * 0.75
        let cx = w.frame.midX, cy = w.frame.minY + w.frame.height * 0.55
        let wasChild = g.parent != nil
        if wasChild { w.removeChildWindow(g) }
        g.setFrame(NSRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2), display: false)
        glow.frame = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        if wasChild || w.isVisible { w.addChildWindow(g, ordered: .below) }
    }

    // MARK: Drawing

    private func render() {
        guard let style, let sprite = view?.sprite else { return }
        let level = max(0, min(TreeArt.snowStages, Int(snow * 4)))
        if level != cachedStage { cache.removeAll(); cachedStage = level }   // only this stage's 8 light frames
        let key = "\(style.rawValue)-\(frame)-\(level)"
        guard key != drawnKey else { return }
        if CommandLine.arguments.contains("--pets-debug"), !drawnKey.hasSuffix("-\(level)") || drawnKey.isEmpty {
            FileHandle.standardError.write(Data("[tree] snow level \(level)\n".utf8))
        }
        let img = cache[key] ?? TreeArt.grid(style: style, frame: frame, stage: level).image(TreeArt.palette(style))
        cache[key] = img
        drawnKey = key
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = img
        CATransaction.commit()
    }

    private func wobble() {
        guard let layer = view?.sprite else { return }
        let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        a.values = [0, 0.05, -0.04, 0.025, -0.012, 0]
        a.duration = 0.6
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.frame = view?.bounds ?? layer.frame
        layer.add(a, forKey: "wobble")
    }

    // MARK: Lights (4 fps, only while it can be seen)

    @objc private func occlusionChanged() { updateAnimation() }

    private func updateAnimation() {
        let visible = window?.isVisible == true && window?.occlusionState.contains(.visible) == true
        if visible { startAnimating() } else { stopAnimating() }
    }

    private func startAnimating() {
        guard animTimer == nil else { return }
        let t = Timer(timeInterval: 0.28, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.frame = (self.frame + 1) % TreeArt.lightFrames
            self.render()
            self.glow.opacity = Float.random(in: 0.85...1)
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func stopAnimating() {
        animTimer?.invalidate()
        animTimer = nil
    }

    // MARK: Shaking (drag it quickly left and right)

    private func dragged() {
        guard let w = window else { return }
        layoutGlow()
        let now = CACurrentMediaTime()
        dragHistory.append((now, w.frame.minX))
        dragHistory.removeAll { now - $0.t > 0.9 }
        guard now > shakeCooldown, dragHistory.count > 4 else { return }
        var anchor = dragHistory[0].x, dir = 0, count = 0
        for (_, x) in dragHistory {
            switch dir {
            case 0: if abs(x - anchor) > 24 { dir = x > anchor ? 1 : -1; anchor = x }
            case 1: if x > anchor { anchor = x } else if anchor - x > 24 { count += 1; dir = -1; anchor = x }
            default: if x < anchor { anchor = x } else if x - anchor > 24 { count += 1; dir = 1; anchor = x }
            }
        }
        if count >= 3 {
            shakeCooldown = now + 1
            dragHistory.removeAll()
            knockOff()
        }
    }

    // MARK: Position

    private func isOnSomeScreen(_ r: NSRect) -> Bool {
        NSScreen.screens.contains { $0.frame.intersection(r).width > r.width * 0.5 && $0.frame.intersection(r).height > r.height * 0.5 }
    }

    private func moveToDefaultPosition() {
        guard let w = window, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        w.setFrameOrigin(NSPoint(x: (vf.maxX - w.frame.width - 140).rounded(), y: (vf.minY + 10).rounded()))
        layoutGlow()
        savePosition()
    }

    private func savePosition() {
        guard let o = window?.frame.origin else { return }
        settings.config.treeX = Double(o.x)
        settings.config.treeY = Double(o.y)
    }

    // MARK: Right-click menu

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        for s in TreeStyle.allCases {
            let item = NSMenuItem(title: s.title, action: #selector(pickStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = s.rawValue
            item.state = settings.config.treeStyle == s ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let shake = NSMenuItem(title: "Shake Off the Snow", action: #selector(shakeOff), keyEquivalent: "")
        shake.target = self
        shake.isEnabled = snow >= 1
        menu.addItem(shake)
        let front = NSMenuItem(title: "Keep in Front of Windows", action: #selector(toggleFront), keyEquivalent: "")
        front.target = self
        front.state = settings.config.treeOnTop ? .on : .off
        menu.addItem(front)
        let hide = NSMenuItem(title: "Hide Tree", action: #selector(hideTree), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        return menu
    }

    @objc private func pickStyle(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let s = TreeStyle(rawValue: raw) { settings.config.treeStyle = s }
    }
    @objc private func shakeOff() { knockOff() }
    @objc private func toggleFront() { settings.config.treeOnTop.toggle() }
    @objc private func hideTree() { settings.config.christmasTree = false }
}
