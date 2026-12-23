import AppKit
import Combine
import QuartzCore

/// The snow lying on windows and along the bottom of the screen. It sits above normal and floating windows but below everything the
/// system pops up (Dock 20, notifications, menus…), so macOS itself hides the snow behind those.
final class CapsWindow: NSWindow {
    init(frame: NSRect, view: NSView, level: NSWindow.Level = NSWindow.Level(rawValue: WindowTracker.capsLevel)) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        self.level = level
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = view
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A transparent, click-through window covering one screen, on every Space:
/// falling snow, with a second window underneath for the snow that has settled.
final class OverlayWindow: NSWindow {
    let snow: ScreenSnow
    let caps: CapsWindow
    /// Just the menu bar's strip, above the menu bar: a window right under the bar has its snow there,
    /// where the bar would hide it. Menus open above this.
    let bar: CapsWindow
    var all: [NSWindow] { [caps, bar, self] }

    /// Fits the strip to the menu bar (none while the bar hides itself).
    func fitBar(_ screen: NSScreen) {
        let f = screen.frame, h = max(0, f.maxY - screen.visibleFrame.maxY - 1)   // macOS leaves 1 pt under the bar
        snow.barHeight = h
        let strip = NSRect(x: f.minX, y: f.maxY - max(1, h), width: f.width, height: max(1, h))
        guard bar.frame != strip else { return }
        bar.setFrame(strip, display: false)
        snow.barView.frame = NSRect(x: 0, y: strip.height - f.height, width: f.width, height: f.height)
    }

    /// Frees the window, its views and their graphics buffers.
    func tearDown() {
        snow.renderer.shutDown()
        all.forEach { $0.contentView = nil; $0.close() }
    }

    init(screen: NSScreen) {
        let frame = screen.frame
        snow = ScreenSnow(screenFrame: frame)
        caps = CapsWindow(frame: frame, view: snow.capsView)
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: frame.width, height: 1))
        holder.wantsLayer = true
        holder.addSubview(snow.barView)
        bar = CapsWindow(frame: NSRect(x: frame.minX, y: frame.maxY - 1, width: frame.width, height: 1), view: holder, level: .statusBar)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)

        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.addSubview(snow.renderer)     // falling snow (Metal)
        contentView = container
        setFrame(frame, display: false)
        fitBar(screen)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the overlay windows and the window tracker.
///
/// Performance: the tracker runs at 30 Hz only while something is moving (mouse button held,
/// windows changed in the last 1.5 s, effects running); otherwise 5 Hz, 2 Hz when you haven't
/// touched the mouse or keyboard for a few seconds, and 1 Hz when paused or the screen is
/// locked/asleep. Clicks and app switches wake it at once.
final class OverlayController {
    private let settings: AppSettings
    private let tracker = WindowTracker()
    private let follower = WindowFollower()
    private let lights = LightsController()
    private let string = LightsController()     // along the bottom of the screen
    private var overlays: [OverlayWindow] = []
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var lastTick = CACurrentMediaTime()
    private var lastChange: TimeInterval = 0
    private var cancellables = Set<AnyCancellable>()

    private var boost: CGFloat = 1
    private var boostUntil: TimeInterval = 0

    /// Reasons the desktop isn't visible (locked, display asleep, screensaver…).
    private var systemAway = Set<String>()
    private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    private let screenshotGuard = ScreenshotGuard()
    private(set) lazy var fireplace = FireplaceController(settings: settings)
    private(set) lazy var tree = TreeController(settings: settings)
    private(set) lazy var pets: [PetController] = {
        let lana = PetController(species: Cat.lana, settings: settings, enabled: \.blackCat)
        let tory = PetController(species: Cat.tory, settings: settings, enabled: \.brownCat)
        let biscuit = PetController(species: Corgi(), settings: settings, enabled: \.corgi)
        let mishytka = PetController(species: Bear(), settings: settings, enabled: \.bear)
        return [lana, tory, biscuit, mishytka].map { $0.fireplace = fireplace; $0.tree = tree; $0.world = self; return $0 }
    }()
    private(set) lazy var petDirector = PetDirector(pets: pets, settings: settings)
    private var shotHidden: ScreenshotGuard.Kind?
    private var shotToken = 0

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        rebuildOverlays()

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenLayoutChanged()
            self?.fireplace.screensChanged()
            self?.tree.screensChanged()
            self?.pets.forEach { $0.screensChanged() }
        }
        _ = fireplace
        _ = tree
        _ = pets
        _ = petDirector
        nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            self?.applySettings()
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tracker.noteSpaceChange()
            self?.lastChange = CACurrentMediaTime()
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lastChange = CACurrentMediaTime()
            self?.tick()
        }
        let away: [(Notification.Name, Notification.Name, String)] = [
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "displaySleep"),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session"),
        ]
        for (off, on, reason) in away {
            ws.addObserver(forName: off, object: nil, queue: .main) { [weak self] _ in self?.setAway(reason, true) }
            ws.addObserver(forName: on, object: nil, queue: .main) { [weak self] _ in self?.setAway(reason, false) }
        }
        let dnc = DistributedNotificationCenter.default()
        let distributed: [(String, String, String)] = [
            ("com.apple.screenIsLocked", "com.apple.screenIsUnlocked", "locked"),
            ("com.apple.screensaver.didstart", "com.apple.screensaver.didstop", "screensaver"),
        ]
        for (off, on, reason) in distributed {
            dnc.addObserver(forName: .init(off), object: nil, queue: .main) { [weak self] _ in self?.setAway(reason, true) }
            dnc.addObserver(forName: .init(on), object: nil, queue: .main) { [weak self] _ in self?.setAway(reason, false) }
        }

        // Mouse clicks (no permission needed) so we can tell a real close-button click
        // from a window that merely went away while switching.
        let recordClick: (NSEvent) -> Void = { [weak self] event in
            if event.type == .leftMouseUp, self?.shotHidden == .area {
                self?.showAfterScreenshot(in: 0.6)   // area selection finished
            }
            let p = NSEvent.mouseLocation
            let mainHeight = NSScreen.screens.first?.frame.height ?? 0
            self?.tracker.noteClick(at: CGPoint(x: p.x, y: mainHeight - p.y))
            if event.type == .leftMouseDown, let self, self.timerInterval > 0.1 { self.tick() }
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp], handler: recordClick)
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
            recordClick(event)
            return event
        }

        screenshotGuard.onShortcut = { [weak self] kind in self?.hideForScreenshot(kind) }
        screenshotGuard.onEscape = { [weak self] in
            if self?.shotHidden == .area { self?.showAfterScreenshot(in: 0.2) }
        }

        tracker.onBurst = { [weak self] burst in
            self?.overlays.forEach { $0.snow.burst(burst) }
        }
        tree.onBurst = { [weak self] burst in
            self?.overlays.forEach { $0.snow.burst(burst) }
        }

        follower.onMove = { [weak self] p in
            guard let self, let id = self.follower.id else { return }
            self.overlays.forEach { $0.snow.carry(to: p) }
            self.lights.move(id, to: p)
        }
        follower.onEnd = { [weak self] in self?.tick() }

        settings.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.applySettings()
                self?.tick()
            }
            .store(in: &cancellables)

        schedule(interval: 1.0 / 30.0)
    }

    // MARK: Play actions

    /// Heavy snowfall for 25 seconds; snow piles up fast.
    func buryDesktop() {
        boost = 6
        boostUntil = CACurrentMediaTime() + 25
        applySettings()
        tick()
    }

    func callPets() {
        for (i, p) in pets.enumerated() { p.callOver(slot: i) }
    }

    /// Knock all snow off every window and melt the ground pile.
    func clearAllSnow() {
        tracker.knockOffAll()
        tree.knockOff()
        overlays.forEach { $0.snow.meltGround() }
        lastChange = CACurrentMediaTime()
        tick()
    }

    // MARK: Screenshots

    /// Hides every overlay at once (no fade), so the next frame on screen has no snow.
    private func hideForScreenshot(_ kind: ScreenshotGuard.Kind) {
        for w in overlays.flatMap(\.all) {
            w.alphaValue = 0
            w.display()
        }
        fireplace.setScreenshotHidden(true)
        tree.setScreenshotHidden(true)
        pets.forEach { $0.setScreenshotHidden(true) }
        CATransaction.flush()
        shotHidden = kind
        // Full-screen shots are instant; area shots end on mouse-up or Escape (safety timeout).
        showAfterScreenshot(in: kind == .instant ? 1.2 : 30)
    }

    private func showAfterScreenshot(in delay: TimeInterval) {
        shotToken += 1
        let token = shotToken
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, token == self.shotToken else { return }
            self.shotHidden = nil
            self.fireplace.setScreenshotHidden(false)
            self.tree.setScreenshotHidden(false)
            self.pets.forEach { $0.setScreenshotHidden(false) }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                self.overlays.flatMap(\.all).forEach { $0.animator().alphaValue = 1 }
            }
        }
    }

    // MARK: Internals

    private func setAway(_ reason: String, _ isAway: Bool) {
        if isAway { systemAway.insert(reason) } else { systemAway.remove(reason) }
        tick()
    }

    /// Low Power Mode only takes back "Smooth": fewer than 30 a second makes fine flakes look jerky.
    private var effectiveFPS: Int {
        lowPowerMode ? min(settings.config.frameRate, 30) : settings.config.frameRate
    }

    /// macOS sends this for many things (waking up, the Dock moving…); rebuild only when a screen really changed.
    private func screenLayoutChanged() {
        let screens = NSScreen.screens
        let same = screens.count == overlays.count && zip(screens, overlays).allSatisfy {
            $0.frame == $1.frame && $0.frame == $1.snow.screenFrame && $0.frame == $1.caps.frame
                && $0.backingScaleFactor == $1.backingScaleFactor
        }
        if !same { return rebuildOverlays() }
        for (s, o) in zip(screens, overlays) { o.fitBar(s) }
        tick()
    }

    private func rebuildOverlays() {
        follower.stop()
        lights.clear()
        string.clear()
        overlays.forEach { $0.tearDown() }
        overlays = NSScreen.screens.map { OverlayWindow(screen: $0) }
        overlays.flatMap(\.all).forEach { $0.orderFrontRegardless() }
        applySettings()
    }

    private func applySettings() {
        let c = settings.config
        for o in overlays {
            for w in o.all {
                w.sharingType = c.hideFromScreenCapture ? .none : .readOnly
                if shotHidden != nil { w.alphaValue = 0 }
            }
            o.snow.apply(c, boost: boost, fps: effectiveFPS)
        }
        screenshotGuard.configure(enabled: c.hideForScreenshots,
                                  instantKeys: c.screenshotKeys, areaKeys: c.screenshotAreaKeys)
    }

    private func schedule(interval: TimeInterval) {
        guard interval != timerInterval else { return }
        timerInterval = interval
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2   // lets macOS batch wake-ups
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        defer { PerfStats.tick(duration: CACurrentMediaTime() - now) }
        let dt = min(0.5, now - lastTick)
        lastTick = now
        let c = settings.config

        if boost > 1 && now > boostUntil {
            boost = 1
            applySettings()
        }

        let active = !c.paused && systemAway.isEmpty
        fireplace.setActive(active)
        tree.setActive(active)
        pets.forEach { $0.setActive(active) }
        if active, tracker.update(now: now, dt: dt, config: c, boost: boost) {
            lastChange = now
        }
        if !active {
            follower.stop()
        } else if c.snowOnWindows || c.windowLights, let w = tracker.movedWindow,
                  let o = overlays.first(where: { $0.snow.cgScreenRect.intersects(w.frame) }) {
            follower.follow(w.id, frame: w.frame, on: o.snow.capsView)
        }
        if active {
            tree.update(dt: dt, config: c, boost: boost)
            pets.forEach { $0.worldUpdated() }
        }

        var animating = false
        var lit: [ScreenSnow] = []
        for o in overlays {
            let snow = o.snow
            var visible = active
            if c.pauseInFullScreen, visible {
                visible = !WindowTracker.isFullScreen(snow.cgScreenRect, tracker.windows)
            }
            snow.setVisible(visible)
            guard visible else { continue }
            snow.drawCaps(tracker.segments, carried: follower.id)
            snow.updateGround(c, dt: dt, boost: boost)
            animating = animating || snow.meltingGround
            lit.append(snow)
        }
        lights.update(windows: tracker.windows, occluders: tracker.occluders, screens: lit, config: c, held: follower.id) { [tracker] in
            tracker.snowDepth(on: $0, at: $1, c)
        }
        let below = lit.enumerated().map { i, s in      // one string per screen
            TrackedWindow(id: CGWindowID(i), pid: 0, frame: CGRect(x: s.cgScreenRect.minX, y: s.cgScreenRect.maxY, width: s.size.width, height: 200))
        }
        string.update(windows: below, occluders: [], screens: lit, config: c.bottomString, held: nil) { lit[Int($0)].groundDepth(at: $1, c) }

        let mouseDown = NSEvent.pressedMouseButtons != 0
        let busy = mouseDown || animating || boost > 1 || now - lastChange < 1.5
        // Windows rarely move by themselves; a pet riding on one still wants quick updates.
        let quiet = !busy && WindowMover.idleSeconds > 3 && !pets.contains { $0.isPerched }
        schedule(interval: !active ? 1.0 : (busy ? 1.0 / 30.0 : (quiet ? 1.0 / 2.0 : 1.0 / 5.0)))
    }
}

extension OverlayController: PetWorld {
    var ledges: [Ledge] { tracker.ledges }
    var appWindows: [TrackedWindow] { tracker.windows }
    func windowWillMove() {
        lastChange = CACurrentMediaTime()
        if timerInterval > 0.1 { tick() }
    }
}
