import AppKit
import Combine
import QuartzCore

/// Borderless, transparent window holding the fireplace sprite. Sits on the desktop
/// (behind app windows) unless "keep in front" is on. Drag it anywhere; right-click for options.
final class FireplaceWindow: NSWindow {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: .borderless,
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Layer-hosting view: one CALayer showing the current pixel frame, scaled with no smoothing.
final class FireplaceView: NSView {
    let sprite = CALayer()
    var onMoved: () -> Void = {}
    var onDrag: () -> Void = {}
    var menuProvider: () -> NSMenu? = { nil }
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        sprite.magnificationFilter = .nearest
        sprite.contentsGravity = .resize
        sprite.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(sprite)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        sprite.frame = bounds
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStart = (NSEvent.mouseLocation, window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let start = dragStart else { return }
        let p = NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x: (start.origin.x + p.x - start.mouse.x).rounded(),
                                      y: (start.origin.y + p.y - start.mouse.y).rounded()))
        onDrag()
    }

    override func mouseUp(with event: NSEvent) {
        if dragStart != nil { onMoved() }
        dragStart = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menuProvider() { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
}

/// Shows, animates and positions the fireplace, and drives its crackling sound.
final class FireplaceController: NSObject {
    private let settings: AppSettings
    private var window: FireplaceWindow?
    private var view: FireplaceView?
    private var glowWindow: NSWindow?
    private let glow = CAGradientLayer()
    private let sound = FireSound()
    private var cancellables = Set<AnyCancellable>()

    private var style: FireplaceStyle?
    private var scale: CGFloat = 0
    private var frames: [CGImage] = []
    private var frameIndex = 0
    private var animTimer: Timer?

    private var active = true            // not paused, screen awake/unlocked
    private var screenshotHidden = false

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
        screenshotHidden = hidden
        window?.alphaValue = hidden ? 0 : 1
        glowWindow?.alphaValue = hidden ? 0 : 1
    }

    func screensChanged() {
        guard let window else { return }
        if !isOnSomeScreen(window.frame) { moveToDefaultPosition() }
    }

    /// The fireplace's frame while it's on screen (pets nap next to it).
    var visibleFrame: NSRect? { window?.isVisible == true ? window?.frame : nil }

    func resetPosition() {
        moveToDefaultPosition()
    }

    // MARK: Apply settings

    private func apply(_ c: SnowConfig) {
        let show = c.fireplace && active
        sound.update(active: show, volume: c.fireplaceVolume)
        guard show else {
            window?.orderOut(nil)
            stopAnimating()
            return
        }
        let w = window ?? makeWindow()

        let newScale = CGFloat(c.fireplaceSize.rounded())
        if style != c.fireplaceStyle || scale != newScale {
            let oldFrame = w.frame
            let firstLayout = style == nil
            style = c.fireplaceStyle
            scale = newScale
            let s = FireplaceArt.sprite(c.fireplaceStyle)
            frames = s.frames
            frameIndex = min(frameIndex, frames.count - 1)
            view?.sprite.contents = frames[frameIndex]
            let size = NSSize(width: CGFloat(s.width) * scale, height: CGFloat(s.height) * scale)
            if firstLayout {
                if let x = c.fireplaceX, let y = c.fireplaceY,
                   isOnSomeScreen(NSRect(origin: NSPoint(x: x, y: y), size: size)) {
                    w.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
                } else {
                    w.setFrame(NSRect(origin: .zero, size: size), display: true)
                    moveToDefaultPosition()
                }
            } else {
                // Keep the bottom centre where it was.
                w.setFrame(NSRect(x: (oldFrame.midX - size.width / 2).rounded(), y: oldFrame.minY,
                                  width: size.width, height: size.height), display: true)
            }
            layoutGlow(sprite: s)
        }

        let level: NSWindow.Level = c.fireplaceOnTop
            ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if w.level != level { w.level = level; glowWindow?.level = level }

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
        glow.colors = [NSColor(red: 1, green: 0.55, blue: 0.2, alpha: 0.32).cgColor,
                       NSColor(red: 1, green: 0.45, blue: 0.15, alpha: 0.1).cgColor,
                       NSColor(red: 1, green: 0.4, blue: 0.1, alpha: 0).cgColor]
        glow.locations = [0, 0.45, 1]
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

    private func layoutGlow(sprite s: FireplaceSprite) {
        guard let w = window, let g = glowWindow else { return }
        let radius = CGFloat(max(s.width, s.height)) * scale * 1.1
        // Fire centre in window coordinates (art y runs top-down).
        let fx = s.fireCenter.x * scale, fy = (CGFloat(s.height) - s.fireCenter.y) * scale
        let wasChild = g.parent != nil
        if wasChild { w.removeChildWindow(g) }
        g.setFrame(NSRect(x: w.frame.minX + fx - radius, y: w.frame.minY + fy - radius,
                          width: radius * 2, height: radius * 2), display: false)
        glow.frame = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        if wasChild || w.isVisible { w.addChildWindow(g, ordered: .below) }
    }

    // MARK: Animation (≈9 fps, only while the fireplace can be seen)

    @objc private func occlusionChanged() { updateAnimation() }

    private func updateAnimation() {
        let visible = window?.isVisible == true && window?.occlusionState.contains(.visible) == true
        if visible { startAnimating() } else { stopAnimating() }
    }

    private func startAnimating() {
        guard animTimer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 9.0, repeats: true) { [weak self] _ in self?.step() }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func stopAnimating() {
        animTimer?.invalidate()
        animTimer = nil
    }

    private func step() {
        guard !frames.isEmpty else { return }
        // Mostly forward, sometimes a skip: avoids a visibly repeating loop.
        frameIndex = (frameIndex + (Int.random(in: 0..<5) == 0 ? 2 : 1)) % frames.count
        view?.sprite.contents = frames[frameIndex]
        glow.opacity = Float.random(in: 0.82...1)
    }

    // MARK: Position

    private func isOnSomeScreen(_ r: NSRect) -> Bool {
        NSScreen.screens.contains { $0.frame.intersection(r).width > r.width * 0.5 && $0.frame.intersection(r).height > r.height * 0.5 }
    }

    private func moveToDefaultPosition() {
        guard let w = window, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        w.setFrameOrigin(NSPoint(x: (vf.minX + 80).rounded(), y: (vf.minY + 12).rounded()))
        savePosition()
    }

    private func savePosition() {
        guard let o = window?.frame.origin else { return }
        settings.config.fireplaceX = Double(o.x)
        settings.config.fireplaceY = Double(o.y)
    }

    // MARK: Right-click menu

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        for s in FireplaceStyle.allCases {
            let item = NSMenuItem(title: s.title, action: #selector(pickStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = s.rawValue
            item.state = settings.config.fireplaceStyle == s ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let mute = NSMenuItem(title: settings.config.fireplaceVolume > 0 ? "Mute Crackle" : "Unmute Crackle",
                              action: #selector(toggleMute), keyEquivalent: "")
        mute.target = self
        menu.addItem(mute)
        let hide = NSMenuItem(title: "Hide Fireplace", action: #selector(hideFireplace), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        return menu
    }

    private var volumeBeforeMute = 0.35
    @objc private func pickStyle(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let s = FireplaceStyle(rawValue: raw) {
            settings.config.fireplaceStyle = s
        }
    }
    @objc private func toggleMute() {
        if settings.config.fireplaceVolume > 0 {
            volumeBeforeMute = settings.config.fireplaceVolume
            settings.config.fireplaceVolume = 0
        } else {
            settings.config.fireplaceVolume = volumeBeforeMute
        }
    }
    @objc private func hideFireplace() { settings.config.fireplace = false }
}
