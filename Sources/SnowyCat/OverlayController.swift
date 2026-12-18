import AppKit
import Combine
import QuartzCore

/// A transparent, click-through window covering one screen, on every Space.
final class OverlayWindow: NSWindow {
    let snow: ScreenSnow

    init(screen: NSScreen) {
        let frame = screen.frame
        snow = ScreenSnow(screenFrame: frame)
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
        container.addSubview(snow.shapesView)   // snow caps + drift (Core Animation)
        contentView = container
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Owns the overlay windows and the window tracker.
///
/// Performance: the tracker runs at 30 Hz only while something is moving (mouse button held,
/// windows changed in the last 1.5 s, effects running); otherwise 5 Hz, and 1 Hz when paused
/// or the screen is locked/asleep.
final class OverlayController {
    private let settings: AppSettings
    private let tracker = WindowTracker()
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
    private(set) lazy var pets: [PetController] = {
        let lana = PetController(species: Cat.lana, settings: settings, enabled: \.blackCat)
        let tory = PetController(species: Cat.tory, settings: settings, enabled: \.brownCat)
        let biscuit = PetController(species: Corgi(), settings: settings, enabled: \.corgi)
        let mishytka = PetController(species: Bear(), settings: settings, enabled: \.bear)
        return [lana, tory, biscuit, mishytka].map { $0.fireplace = fireplace; return $0 }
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
            self?.rebuildOverlays()
            self?.fireplace.screensChanged()
            self?.pets.forEach { $0.screensChanged() }
        }
        _ = fireplace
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
        overlays.forEach { $0.snow.meltGround() }
        lastChange = CACurrentMediaTime()
        tick()
    }

    // MARK: Screenshots

    /// Hides every overlay at once (no fade), so the next frame on screen has no snow.
    private func hideForScreenshot(_ kind: ScreenshotGuard.Kind) {
        for o in overlays {
            o.alphaValue = 0
            o.display()
        }
        fireplace.setScreenshotHidden(true)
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
            self.pets.forEach { $0.setScreenshotHidden(false) }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                self.overlays.forEach { $0.animator().alphaValue = 1 }
            }
        }
    }

    // MARK: Internals

    private func setAway(_ reason: String, _ isAway: Bool) {
        if isAway { systemAway.insert(reason) } else { systemAway.remove(reason) }
        tick()
    }

    private var effectiveFPS: Int {
        lowPowerMode ? min(settings.config.frameRate, 20) : settings.config.frameRate
    }

    private func rebuildOverlays() {
        overlays.forEach { $0.orderOut(nil) }
        overlays = NSScreen.screens.map { OverlayWindow(screen: $0) }
        overlays.forEach { $0.orderFrontRegardless() }
        applySettings()
    }

    private func applySettings() {
        let c = settings.config
        for o in overlays {
            o.sharingType = c.hideFromScreenCapture ? .none : .readOnly
            o.snow.apply(c, boost: boost, fps: effectiveFPS)
            if shotHidden != nil { o.alphaValue = 0 }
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
        pets.forEach { $0.setActive(active) }
        if active, tracker.update(now: now, dt: dt, config: c, boost: boost) {
            lastChange = now
        }

        var animating = false
        for o in overlays {
            let snow = o.snow
            var visible = active
            if c.pauseInFullScreen, visible {
                let screenRect = snow.cgScreenRect
                if let front = tracker.appWindowFrames.first(where: { $0.intersects(screenRect) }),
                   abs(front.width - screenRect.width) < 2, abs(front.height - screenRect.height) < 2 {
                    visible = false
                }
            }
            snow.setVisible(visible)
            guard visible else { continue }
            snow.drawCaps(tracker.segments, dt: dt)
            snow.updateGround(c, dt: dt, boost: boost)
            animating = animating || snow.meltingGround
        }

        let mouseDown = NSEvent.pressedMouseButtons != 0
        let busy = mouseDown || animating || boost > 1 || now - lastChange < 1.5
        schedule(interval: !active ? 1.0 : (busy ? 1.0 / 30.0 : 1.0 / 5.0))
    }
}
