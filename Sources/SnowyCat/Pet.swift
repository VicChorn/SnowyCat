import AppKit
import Combine
import QuartzCore

/// Debug: `--pets-debug` prints what pets decide (climbing, chasing, nudging) to stderr;
/// `--pointer-demo` feeds them a pretend pointer sweeping along the bottom of the screen.
private let petDebug = CommandLine.arguments.contains("--pets-debug")
private let pointerDemo = CommandLine.arguments.contains("--pointer-demo")
/// `--push-demo=<pid>` makes them push that app's windows (and only those) as often as they can.
private let pushDemoPID: pid_t? = CommandLine.arguments.first { $0.hasPrefix("--push-demo=") }.flatMap { pid_t($0.dropFirst(12)) }
/// `--stroke-demo` pretends you bring the pointer to each pet and stroke it for a few seconds.
private let strokeDemo = CommandLine.arguments.contains("--stroke-demo")
private func petLog(_ s: @autoclosure () -> String) {
    if petDebug { FileHandle.standardError.write(Data(("[pets] " + s() + "\n").utf8)) }
}

/// Borderless window covering the pet's screen; the pet is a layer inside it, so walking is a
/// Core Animation glide rather than a window move. Clicks pass through everywhere except the
/// pet's own pixels (the controller toggles `ignoresMouseEvents` as the cursor moves).
final class PetWindow: NSWindow {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: .borderless,
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class PetView: NSView {
    let sprite = CALayer()
    let ball = CALayer()
    var onDown: (NSPoint) -> Void = { _ in }
    var onDrag: (NSPoint) -> Void = { _ in }
    var onUp: (NSPoint) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        for l in [ball, sprite] {
            l.magnificationFilter = .nearest
            l.contentsGravity = .resize
            l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(l)
        }
        ball.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDown(NSEvent.mouseLocation) }
    override func mouseDragged(with event: NSEvent) { onDrag(NSEvent.mouseLocation) }
    override func mouseUp(with event: NSEvent) { onUp(NSEvent.mouseLocation) }
}

/// One pet's life: what it's doing, where it is, how it looks, what it says.
///
/// Behaviour: sits (blinks, swishes tail, twitches an ear), wanders, naps (by the fireplace
/// when there is one), purrs while you stroke it with the cursor, mews and hops when clicked,
/// can be picked up and dropped. Plus each species' own tricks (stretching, zoomies, playing
/// with a yarn ball) and, through `PetDirector`, meeting up with the other pet for a cuddle.
/// Runs 4–30 updates a second depending on what it's doing.
final class PetController {
    let species: PetSpecies
    private let settings: AppSettings
    private let enabledKey: WritableKeyPath<SnowConfig, Bool>
    weak var fireplace: FireplaceController?
    weak var tree: TreeController?
    weak var world: PetWorld?

    private var window: PetWindow?
    private var view: PetView?
    private lazy var sound = PetSound(voice: species.voice)
    private var cancellables = Set<AnyCancellable>()

    private enum State: Equatable {
        case sit, walk(CGFloat), sleep, purr, meow, held, fall
        case jump, chase, push       // leaping onto/off windows, chasing the pointer, nudging a window
        case stretch, crouch, swat
        case pose(PetAction)          // hold any pose (tricks, get-togethers)
    }
    private var state: State = .fall
    private var stateUntil: TimeInterval = 0
    private var stateStart: TimeInterval = 0
    private var goingToNap = false
    private var lastNap: TimeInterval = CACurrentMediaTime() - 60
    private var lastTrick: [PetAction: TimeInterval] = [:]

    private var pos = CGPoint.zero          // bottom-left of the sprite, global coordinates
    private var vy: CGFloat = 0
    private var facingRight = true
    private var walked: CGFloat = 0
    private var walkFrom: (x: CGFloat, t: TimeInterval) = (0, 0)
    private var walkSpeed: CGFloat = 46
    private var running = false
    private var hopStart: TimeInterval = -10

    // Playing with the yarn ball
    private var playRounds = 0
    private var ballLaunched = false
    private var ballX: CGFloat = 0
    private var ballRoll: (from: CGFloat, to: CGFloat, t: TimeInterval, duration: Double)?
    private var ballHideAt: TimeInterval = 0
    private var ballFrame = 0

    // Get-togethers (driven by PetDirector)
    private var directed = false
    private var destination: (x: CGFloat, faceRight: Bool, then: PetAction)?
    private(set) var hasArrived = false
    private var napHearts = false

    // Climbing onto windows (demo)
    private var perch: CGWindowID?                 // standing on this window's top (nil = the ground)
    private var perchFrame = CGRect.zero           // that window's frame when we last looked (CG)
    private var perchSince: TimeInterval = 0
    private var climbTarget: (id: CGWindowID, landX: CGFloat)?
    private var lastClimb: TimeInterval = CACurrentMediaTime()
    private struct Jump {
        var from: CGPoint, to: CGPoint
        var start: TimeInterval, prep: Double, dur: Double
        var onto: CGWindowID?
        var height: CGFloat
    }
    private var jumpPlan: Jump?

    // Chasing the pointer
    private var pointer = NSPoint.zero
    private var pointerMovedAt: TimeInterval = 0
    private var chaseStart: TimeInterval = 0
    private var chaseCooldown: TimeInterval = CACurrentMediaTime() + (strokeDemo ? 0 : .random(in: 6...15))
    private var pounceUntil: TimeInterval = 0
    private var lastPounce: TimeInterval = 0
    private var chaseMoving = false
    private var pointerAwaySince: TimeInterval?
    private var pointerLastNear: TimeInterval = -10
    private var feelsPlayful = false               // decided once each time the pointer comes by
    /// Shared by all pets: one chase at a time, with a good long rest in between.
    private static var nextChase: TimeInterval = CACurrentMediaTime() + .random(in: 20...40)

    // Nudging windows
    private var nextNudge: TimeInterval = CACurrentMediaTime() + (pushDemoPID != nil ? 0 : .random(in: 20...45))
    private var nudgeTarget: (id: CGWindowID, right: Bool)?
    private var pushTotal: CGFloat = 0             // how far this push will move the window (10–20 pt)
    private var pushed: CGFloat = 0                // …and how far it has so far
    private var chaseLimit: TimeInterval = 8
    private var followingFriend = false            // trotting after the hand that just petted us

    private var nextBlink: TimeInterval = 0, blinkUntil: TimeInterval = 0
    private var nextTwitch: TimeInterval = 0, twitchUntil: TimeInterval = 0

    private struct Particle { var kind: Character; var x: Double; var y: Double; var age: Double; var seed: Double }
    private var particles: [Particle] = []
    private var lastParticle: TimeInterval = 0

    private var dragStart: (mouse: NSPoint, pos: CGPoint)?
    private var dragging = false
    private var petAmount: CGFloat = 0
    private var lastStroke: TimeInterval = -10     // the pointer last moved over our pixels
    private var petting: PetAction = .purr         // what we're doing while stroked…
    private var pettingStart: TimeInterval = 0
    private var pettingUntil: TimeInterval = 0     // …and when to do something else
    private var lastMouse: NSPoint?
    private var mouseMonitors: [Any] = []
    private var strokeTimer: Timer?
    private var strokeCentre: NSPoint?

    private var timer: Timer?
    private var interval: TimeInterval = 0
    private var lastTick = CACurrentMediaTime()
    private var lastGrid: PixelGrid?
    private var cache: [String: PixelGrid] = [:]
    private var imageCache: [String: CGImage] = [:]
    private var shownKey = ""
    private var placed = CGRect.zero

    private var active = true
    private var shotHidden = false
    private var scale: CGFloat = 2.5

    init(species: PetSpecies, settings: AppSettings, enabled: WritableKeyPath<SnowConfig, Bool>) {
        self.species = species
        self.settings = settings
        self.enabledKey = enabled
        walkSpeed = CGFloat(species.walkSpeed)
        settings.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] c in self?.apply(c) }
            .store(in: &cancellables)
    }

    // MARK: Public

    func setActive(_ value: Bool) {
        guard value != active else { return }
        active = value
        apply(settings.config)
    }

    func setScreenshotHidden(_ hidden: Bool) {
        shotHidden = hidden
        window?.alphaValue = hidden ? 0 : 1
    }

    /// Drops the pet from above the main screen (`slot` spreads several pets apart).
    func callOver(slot: Int = 0) {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let offset = CGFloat(slot) * size.width * 1.4 - size.width * 0.7
        pos = CGPoint(x: (vf.midX + offset - size.width / 2).rounded(), y: vf.minY + 260 + CGFloat(slot) * 40)
        vy = 0
        perch = nil
        interrupted()
        enter(.fall, for: 0)
        placed = .zero
        if window?.isVisible == true { tick() }
    }

    func screensChanged() {
        guard window != nil else { return }
        if !NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -4, dy: -4).contains(CGPoint(x: pos.x + size.width / 2, y: pos.y + 4)) }) {
            callOver()
        }
    }

    // MARK: Get-togethers (driven by PetDirector)

    var isShown: Bool { window?.isVisible == true }
    /// Sitting around with nothing planned: free to be invited somewhere.
    var isFree: Bool { isShown && state == .sit && !dragging && !directed && playRounds == 0 && perch == nil }
    var isDirected: Bool { directed }
    var isPerched: Bool { perch != nil || state == .jump }
    var isDog: Bool { species.voice.kind == .dog }
    var isBear: Bool { species.voice.kind == .bear }
    var x: CGFloat { pos.x }
    var width: CGFloat { size.width }
    var pixel: CGFloat { scale }
    var centreX: CGFloat { pos.x + size.width / 2 }
    var screen: NSScreen? { screenUnderPet() }
    var allowedX: ClosedRange<CGFloat> { bounds() }
    /// Distance from the sprite's left edge to its nose, in points, when facing that way.
    func noseOffset(facingRight right: Bool) -> CGFloat {
        CGFloat(right ? species.noseColumn : species.canvasSize.w - species.noseColumn) * scale
    }

    /// Distance from the sprite's left edge to a column of the art (as drawn facing right).
    func offset(column: Int, facingRight right: Bool) -> CGFloat {
        CGFloat(right ? column : species.canvasSize.w - column) * scale
    }

    /// Walk (or run) to `x`, then turn and hold `pose` until told otherwise.
    func goTo(x: CGFloat, faceRight: Bool, speed: CGFloat? = nil, run: Bool = false, then pose: PetAction = .stand) {
        directed = true
        goingToNap = false
        endPlay()
        let b = bounds()
        let tx = min(max(x, b.lowerBound), b.upperBound).rounded()
        destination = (tx, faceRight, pose)
        hasArrived = false
        if abs(tx - pos.x) < 2 { arrive() }
        else { walk(to: tx, speed: speed ?? CGFloat(species.walkSpeed) * 1.3, run: run) }
    }

    func hold(_ action: PetAction, faceRight: Bool? = nil, for seconds: TimeInterval = 40) {
        directed = true
        destination = nil
        if case .walk = state { stopWalkAnimation() }
        if let f = faceRight { facingRight = f }
        enter(.pose(action), for: seconds)
    }

    func nap(for seconds: TimeInterval, hearts: Bool, faceRight: Bool? = nil) {
        directed = true
        destination = nil
        if case .walk = state { stopWalkAnimation() }
        if let f = faceRight { facingRight = f }
        napHearts = hearts
        enter(.sleep, for: seconds)
    }

    /// A mew or a "woof woof", with its little symbol.
    func speak() {
        sound.meow(volume: settings.config.petVolume)
        spawn(isDog ? "b" : "n", count: 1)
    }

    func heart() { spawnHeartAtNose() }

    /// A surprised little jump with "!!".
    func hop() {
        hopStart = CACurrentMediaTime()
        spawn("b", count: 1)
        tick()
    }

    /// Back to its own life (a nap carries on until it wakes up by itself).
    func release() {
        guard directed else { return }
        directed = false
        destination = nil
        hasArrived = false
        switch state {
        case .pose, .walk: enter(.sit, for: .random(in: 3...6))
        default: break
        }
    }

    private func arrive() {
        guard let d = destination else { return }
        pos.x = d.x
        facingRight = d.faceRight
        hasArrived = true
        destination = nil
        enter(.pose(d.then), for: 45)
    }

    /// Any interaction from you takes priority over plans.
    private func interrupted() {
        directed = false
        destination = nil
        hasArrived = false
        napHearts = false
        goingToNap = false
        climbTarget = nil
        nudgeTarget = nil
        endPlay()
    }

    // MARK: Settings

    private var size: CGSize {
        CGSize(width: CGFloat(species.canvasSize.w) * scale, height: CGFloat(species.canvasSize.h) * scale)
    }
    private var ballSize: CGFloat { CGFloat(YarnBall.size) * scale }

    private func apply(_ c: SnowConfig) {
        let show = c[keyPath: enabledKey] && active
        let newScale = CGFloat((c.petSize * species.sizeFactor * 2).rounded() / 2)   // whole device pixels on Retina
        guard show else {
            window?.orderOut(nil)
            stopTimer()
            removeMouseMonitors()
            sound.setPurring(false, volume: 0)
            interrupted()
            perch = nil
            if !c[keyPath: enabledKey] { releaseWindow() }
            return
        }
        let first = window == nil
        let w = window ?? makeWindow()
        if newScale != scale || first {
            if case .walk = state { stopWalkAnimation() }
            let oldCentre = pos.x + size.width / 2
            scale = newScale
            if !first { pos.x = (oldCentre - size.width / 2).rounded() }
            cache.removeAll()
            imageCache.removeAll()
            shownKey = ""
            place()
        }
        if first { callOver(slot: ["lana": 0, "tory": 1, "biscuit": 2, "mishytka": 3][species.id] ?? 0) }
        if !w.isVisible { w.orderFrontRegardless() }
        if mouseMonitors.isEmpty { addMouseMonitors() }
        if state == .purr { sound.setPurring(true, volume: c.petVolume) }
        schedule(1.0 / 12)
    }

    /// Switched off (not just paused): give back the full-screen window and the drawn frames.
    private func releaseWindow() {
        window?.close()
        window = nil
        view = nil
        lastGrid = nil
        cache.removeAll()
        imageCache.removeAll()
        shownKey = ""
        ballRoll = nil
        ballHideAt = 0
    }

    private func makeWindow() -> PetWindow {
        let w = PetWindow()
        let v = PetView(frame: .zero)
        v.autoresizingMask = [.width, .height]
        v.onDown = { [weak self] p in self?.mouseDown(p) }
        v.onDrag = { [weak self] p in self?.mouseDragged(p) }
        v.onUp = { [weak self] p in self?.mouseUp(p) }
        w.contentView = v
        window = w
        view = v
        if let screen = NSScreen.main { w.setFrame(screen.frame, display: false) }
        return w
    }

    // MARK: Timer

    private func schedule(_ i: TimeInterval) {
        guard i != interval || timer == nil else { return }
        interval = i
        timer?.invalidate()
        let t = Timer(timeInterval: i, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = i * 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Mouse

    private func mouseDown(_ p: NSPoint) {
        guard state != .jump else { return }
        dragStart = (p, CGPoint(x: walkX(CACurrentMediaTime()), y: pos.y))
        dragging = false
    }

    private func mouseDragged(_ p: NSPoint) {
        guard let start = dragStart else { return }
        if !dragging, hypot(p.x - start.mouse.x, p.y - start.mouse.y) > 4 {
            dragging = true
            interrupted()
            perch = nil
            enter(.held, for: 0)
        }
        if dragging {
            let newX = start.pos.x + p.x - start.mouse.x
            pos = CGPoint(x: newX.rounded(), y: (start.pos.y + p.y - start.mouse.y).rounded())
            place()
        }
    }

    private func mouseUp(_ p: NSPoint) {
        defer { dragStart = nil; dragging = false }
        if dragging {
            vy = 0
            enter(.fall, for: 0)
            return
        }
        // A click: mew and hop.
        interrupted()
        hopStart = CACurrentMediaTime()
        enter(.meow, for: 0.9)
        speak()
    }

    // MARK: State machine

    private func enter(_ s: State, for seconds: TimeInterval) {
        let now = CACurrentMediaTime()
        if s != .purr { sound.setPurring(false, volume: settings.config.petVolume) }
        if s == .purr && state != .purr { sound.setPurring(true, volume: settings.config.petVolume) }
        if case .sleep = s { lastNap = now }
        if case .walk = state { stopWalkAnimation() }
        if case .sleep = state, s != .sleep { napHearts = false }
        state = s
        stateStart = now
        stateUntil = now + seconds
        walked = 0
        if case .walk(let target) = s { startWalkAnimation(to: target) }
    }

    private func walk(to target: CGFloat, speed: CGFloat, run: Bool = false) {
        walkSpeed = speed
        running = run
        enter(.walk(target), for: 120)
    }

    private func decideNext() {
        let now = CACurrentMediaTime()
        let napDue = now - lastNap > 150
        let b = bounds()
        func since(_ a: PetAction) -> TimeInterval { now - (lastTrick[a] ?? 0) }

        var options: [(weight: Double, act: () -> Void)] = [
            (4, { [self] in
                let dist = CGFloat.random(in: 80...420) * (Bool.random() ? 1 : -1)
                let target = min(max(pos.x + dist, b.lowerBound), b.upperBound)
                if abs(target - pos.x) > 20 { walk(to: target, speed: CGFloat(species.walkSpeed)) }
                else { enter(.sit, for: .random(in: 4...9)) }
            }),
            (3, { [self] in enter(.sit, for: .random(in: 4...10)) }),
        ]
        if napDue {
            options.append((2.5, { [self] in
                if settings.config.catSleepsByFire, perch == nil, Bool.random(), let spot = fireplaceSpot() {
                    goingToNap = true
                    walk(to: spot, speed: CGFloat(species.walkSpeed))
                } else {
                    enter(.sleep, for: .random(in: 25...70))
                }
            }))
        }
        if species.tricks.contains(.run), perch == nil, since(.run) > 40 {
            options.append((1.3, { [self] in
                // Zoomies: dash to somewhere far away.
                lastTrick[.run] = now
                let left = pos.x - b.lowerBound, right = b.upperBound - pos.x
                let target = right > left ? b.upperBound - .random(in: 0...max(1, right * 0.3))
                                          : b.lowerBound + .random(in: 0...max(1, left * 0.3))
                if abs(target - pos.x) > 120 { walk(to: target, speed: CGFloat(species.walkSpeed) * 3.4, run: true) }
                else { enter(.stretch, for: 2.6) }
            }))
        }
        if species.tricks.contains(.stretch), since(.stretch) > 35 {
            options.append((1.3, { [self] in lastTrick[.stretch] = now; enter(.stretch, for: 2.6) }))
        }
        if species.tricks.contains(.sploot), since(.sploot) > 30 {
            options.append((2, { [self] in lastTrick[.sploot] = now; enter(.pose(.sploot), for: .random(in: 8...20)) }))
        }
        if species.tricks.contains(.roll), since(.roll) > 40 {
            options.append((1.2, { [self] in lastTrick[.roll] = now; enter(.pose(.roll), for: 2.8) }))
        }
        if species.tricks.contains(.bow), since(.bow) > 30 {
            options.append((1.2, { [self] in lastTrick[.bow] = now; enter(.pose(.bow), for: 1.6) }))
        }
        if species.tricks.contains(.honey), since(.honey) > 50 {
            options.append((1.6, { [self] in lastTrick[.honey] = now; enter(.pose(.honey), for: .random(in: 5...9)) }))
        }
        if species.tricks.contains(.wave), since(.wave) > 35 {
            options.append((1.2, { [self] in lastTrick[.wave] = now; enter(.pose(.wave), for: 2.2) }))
        }
        if species.tricks.contains(.lookUp), since(.lookUp) > 45 {
            options.append((1.3, { [self] in lastTrick[.lookUp] = now; enter(.pose(.lookUp), for: .random(in: 4...6)) }))
        }
        if species.tricks.contains(.glass), since(.glass) > 40 {
            options.append((1.5, { [self] in
                lastTrick[.glass] = now
                petLog("\(species.name): paws on the screen")
                enter(.pose(.glass), for: .random(in: 5...8))
            }))
        }
        if species.tricks.contains(.crouch), perch == nil, since(.crouch) > 45 {
            options.append((2.2, { [self] in lastTrick[.crouch] = now; startPlay() }))
        }
        // Climbing onto windows (demo setting): up onto a low window top, along it, and back down.
        if settings.config.petsClimbWindows {
            if perch == nil {
                if now - lastClimb > (petDebug ? 3 : 20), let l = reachableLedges().randomElement() {
                    options.append((2.6, { [self] in planClimb(l) }))
                }
            } else {
                options.append((now - perchSince > 6 ? 2.2 : 0.4, { [self] in jumpDown() }))
                if let l = reachableLedges().randomElement() { options.append((1.0, { [self] in planClimb(l) })) }
            }
        } else if perch != nil {
            options.append((6, { [self] in jumpDown() }))
        }
        // Nudging windows (off by default): give a window that reaches the ground a gentle push.
        if settings.config.petsNudgeWindows, perch == nil, now > nextNudge, WindowMover.allowed,
           let (w, right) = nudgeCandidate() {
            options.append((pushDemoPID != nil ? 100 : 4, { [self] in
                nextNudge = now + (pushDemoPID != nil ? 3 : .random(in: 60...150))
                nudgeTarget = (w.id, right)
                let x = right ? w.frame.minX - offset(column: species.pushColumn, facingRight: true)
                              : w.frame.maxX - offset(column: species.pushColumn, facingRight: false)
                let b = bounds()
                let tx = min(max(x, b.lowerBound), b.upperBound).rounded()
                if abs(tx - pos.x) > 4 { walk(to: tx, speed: CGFloat(species.walkSpeed)) } else { startPush() }
            }))
        }
        let total = options.reduce(0) { $0 + $1.weight }
        var r = Double.random(in: 0..<total)
        for o in options {
            if r < o.weight { o.act(); return }
            r -= o.weight
        }
        enter(.sit, for: 5)
    }

    // MARK: Walking (Core Animation glides the sprite; we only swap leg frames)

    private func startWalkAnimation(to target: CGFloat) {
        let now = CACurrentMediaTime()
        walkFrom = (pos.x, now)
        if abs(target - pos.x) > 0.5 { facingRight = target > pos.x }
        guard let window else { return }
        let duration = Double(abs(target - pos.x) / walkSpeed)
        let y = pos.y - window.frame.minY
        let from = CGPoint(x: pos.x - window.frame.minX + size.width / 2, y: y + size.height / 2)
        let to = CGPoint(x: target - window.frame.minX + size.width / 2, y: y + size.height / 2)
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: from)
        anim.toValue = NSValue(point: to)
        anim.duration = max(0.01, duration)
        anim.timingFunction = CAMediaTimingFunction(name: .linear)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view?.sprite.position = to
        view?.sprite.add(anim, forKey: "walk")
        CATransaction.commit()
    }

    private func walkX(_ now: TimeInterval) -> CGFloat {
        guard case .walk(let target) = state else { return pos.x }
        let dist = min(abs(target - walkFrom.x), walkSpeed * CGFloat(now - walkFrom.t))
        return walkFrom.x + (target >= walkFrom.x ? dist : -dist)
    }

    private func stopWalkAnimation() {
        pos.x = walkX(CACurrentMediaTime()).rounded()
        view?.sprite.removeAnimation(forKey: "walk")
        place()
    }

    /// Puts the sprite layer where `pos` (plus hop) says, without animation.
    private func place(hop: CGFloat = 0) {
        guard let window, let sprite = view?.sprite else { return }
        if !window.frame.insetBy(dx: -2, dy: -2).contains(CGPoint(x: pos.x + size.width / 2, y: pos.y + 2)) {
            moveWindowToPetScreen()
        }
        let f = window.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.frame = CGRect(x: pos.x - f.minX, y: (pos.y + hop).rounded() - f.minY, width: size.width, height: size.height)
        CATransaction.commit()
    }

    private func moveWindowToPetScreen() {
        guard let window, let screen = screenUnderPet() else { return }
        if window.frame != screen.frame { window.setFrame(screen.frame, display: false) }
    }

    /// Where to curl up next to the fireplace (same screen only).
    private func fireplaceSpot() -> CGFloat? {
        let spots = [fireplace?.visibleFrame, tree?.visibleFrame].compactMap { $0 }
        guard let fire = spots.randomElement(), let screen = screenUnderPet() else { return nil }
        guard screen.frame.intersects(fire) else { return nil }
        let b = bounds()
        let right = fire.maxX - size.width * 0.12
        let left = fire.minX - size.width * 0.88
        if right <= b.upperBound { return right }
        if left >= b.lowerBound { return left }
        return nil
    }

    private func screenUnderPet() -> NSScreen? {
        let p = CGPoint(x: pos.x + size.width / 2, y: pos.y + 4)
        return NSScreen.screens.first { $0.frame.contains(p) }
            ?? NSScreen.screens.min { distance($0.frame, p) < distance($1.frame, p) }
    }
    private func distance(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    /// Where our feet go: the top of the window we're standing on, or the bottom of the screen.
    private func ground() -> CGFloat {
        if perch != nil, let l = currentLedge() { return ledgeTop(l) }
        return floorY()
    }

    private func floorY() -> CGFloat { (screenUnderPet()?.visibleFrame.minY ?? 0).rounded() }

    private func bounds() -> ClosedRange<CGFloat> {
        if perch != nil, let l = currentLedge() {
            let lo = l.x0 + 2
            return lo...max(lo + 1, l.x1 - size.width - 2)
        }
        return floorBounds()
    }

    private func floorBounds() -> ClosedRange<CGFloat> {
        guard let vf = screenUnderPet()?.visibleFrame else { return 0...1000 }
        return (vf.minX + 4)...max(vf.minX + 5, vf.maxX - size.width - 4)
    }

    // MARK: Standing on windows (demo)

    private var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    /// How high a pet can jump: about three times its own height.
    private var maxJump: CGFloat { size.height * 3.2 }

    /// Feet position on a window top, sitting a little into the snow on it.
    private func ledgeTop(_ l: Ledge) -> CGFloat { (mainHeight - l.frame.minY + min(l.snow * 0.55, 10)).rounded() }

    private func currentLedge() -> Ledge? {
        guard let id = perch else { return nil }
        let c = pos.x + size.width / 2
        return world?.ledges.first { $0.id == id && c >= $0.x0 - 2 && c <= $0.x1 + 2 }
    }

    private func perchOn(_ l: Ledge) {
        perch = l.id
        perchFrame = l.frame
        perchSince = CACurrentMediaTime()
    }

    /// The highest window top we pass while falling from `from` to `to`.
    private func ledgeBelow(from: CGFloat, to: CGFloat) -> Ledge? {
        let c = pos.x + size.width / 2
        return world?.ledges
            .filter { c >= $0.x0 + 4 && c <= $0.x1 - 4 && $0.x1 - $0.x0 >= size.width * 0.6 }
            .filter { let t = ledgeTop($0); return t <= from && t >= to }
            .max { ledgeTop($0) < ledgeTop($1) }
    }

    /// Window tops within jumping reach (up only from the ground; up or down from another window).
    private func reachableLedges() -> [Ledge] {
        guard let w = world, let screen = screenUnderPet() else { return [] }
        return w.ledges.filter { l in
            guard l.id != perch, l.x1 - l.x0 >= size.width + 16 else { return false }
            let top = ledgeTop(l)
            guard screen.frame.contains(CGPoint(x: (l.x0 + l.x1) / 2, y: top - 1)),
                  top + size.height <= screen.visibleFrame.maxY else { return false }
            let rise = top - pos.y
            if perch == nil { return rise > size.height * 0.5 && rise < maxJump }
            let gap = max(0, max(l.x0 - (pos.x + size.width), pos.x - l.x1))
            return abs(rise) > 20 && rise < maxJump && gap < 240
        }
    }

    /// Walk to a good take-off spot under the window, then jump.
    private func planClimb(_ l: Ledge) {
        petLog("\(species.name): plans to climb onto window \(l.id) (\(Int(ledgeTop(l) - pos.y)) pt up)")
        let landX = min(max(pos.x, l.x0 + 4), l.x1 - size.width - 4).rounded()
        let target = (id: l.id, landX: landX)
        guard perch == nil else { startJump(onto: target); return }
        let dir: CGFloat = landX >= pos.x ? 1 : -1
        let b = floorBounds()
        let takeoff = min(max(landX - dir * 70, b.lowerBound), b.upperBound).rounded()
        if abs(takeoff - pos.x) > 12 {
            climbTarget = target
            walk(to: takeoff, speed: CGFloat(species.walkSpeed) * 1.2)
        } else {
            startJump(onto: target)
        }
    }

    private func startJump(onto c: (id: CGWindowID, landX: CGFloat)) {
        let mid = c.landX + size.width / 2
        guard let l = world?.ledges.first(where: { $0.id == c.id && mid >= $0.x0 && mid <= $0.x1 }) else {
            enter(.sit, for: .random(in: 2...4)); return
        }
        beginJump(to: CGPoint(x: c.landX, y: ledgeTop(l)), onto: l.id)
    }

    /// Hop down to the ground, off whichever end of the window is nearer.
    private func jumpDown() {
        var dir: CGFloat = Bool.random() ? 1 : -1
        if let l = currentLedge() { dir = (pos.x - l.x0) < (l.x1 - pos.x - size.width) ? -1 : 1 }
        let b = floorBounds()
        let tx = min(max(pos.x + dir * .random(in: 80...160), b.lowerBound), b.upperBound).rounded()
        beginJump(to: CGPoint(x: tx, y: floorY()), onto: nil)
    }

    private func beginJump(to: CGPoint, onto: CGWindowID?) {
        if case .walk = state { stopWalkAnimation() }
        let from = pos
        let dist = hypot(to.x - from.x, to.y - from.y)
        jumpPlan = Jump(from: from, to: to, start: CACurrentMediaTime(), prep: 0.35,
                        dur: 0.42 + Double(dist) / 1100, onto: onto, height: max(36, (to.y - from.y) * 0.3 + 46))
        if abs(to.x - from.x) > 2 { facingRight = to.x > from.x }
        perch = nil
        lastClimb = CACurrentMediaTime()
        petLog("\(species.name): jumps \(onto.map { "onto window \($0)" } ?? "down to the ground")")
        enter(.jump, for: 10)
    }

    private func tickJump(_ now: TimeInterval) {
        guard let j = jumpPlan else { vy = 0; enter(.fall, for: 0); return }
        let t = now - j.start
        guard t >= j.prep else { return }
        let u = CGFloat(min(1, (t - j.prep) / j.dur))
        pos.x = (j.from.x + (j.to.x - j.from.x) * u).rounded()
        pos.y = j.from.y + (j.to.y - j.from.y) * u + j.height * 4 * u * (1 - u)
        guard u >= 1 else { return }
        jumpPlan = nil
        if let id = j.onto {
            // The window may have moved or gone while we were in the air.
            let c = pos.x + size.width / 2
            if let l = world?.ledges.first(where: { $0.id == id && c >= $0.x0 && c <= $0.x1 }) {
                perchOn(l)
                pos.y = ledgeTop(l)
                landedBump(l)
                petLog("\(species.name): landed on window \(id)")
                hopStart = now - 0.05
                enter(.sit, for: .random(in: 2...4))
            } else {
                vy = 0
                enter(.fall, for: 0)
            }
        } else {
            pos.y = floorY()
            hopStart = now - 0.05
            enter(.sit, for: .random(in: 2...5))
        }
    }

    /// After every window-tracker update: ride along on a moving window, or fall off when it goes
    /// away or something covers the spot we're standing on.
    func worldUpdated() {
        guard let id = perch, window?.isVisible == true, !dragging, state != .held, state != .jump, state != .fall else { return }
        let all = world?.ledges.filter { $0.id == id } ?? []
        guard let any = all.first else { fallOff(); return }
        let now = CACurrentMediaTime()
        let dx = any.frame.minX - perchFrame.minX
        let moved = dx != 0 || any.frame.minY != perchFrame.minY
        perchFrame = any.frame
        var walkingTo: CGFloat?
        if case .walk(let t) = state {
            walkingTo = t
            if moved {
                pos.x = walkX(now).rounded()
                view?.sprite.removeAnimation(forKey: "walk")
                state = .sit
            }
        }
        if moved { pos.x += dx; petLog("\(species.name): rides along with window \(id) (dx \(Int(dx)))") }
        let c = pos.x + size.width / 2
        guard let l = all.first(where: { c >= $0.x0 - 2 && c <= $0.x1 + 2 }) else { fallOff(); return }
        let top = ledgeTop(l)
        if moved || abs(top - pos.y) > 0.5 {
            pos.y = top
            if let t = walkingTo, moved {
                let b = bounds()
                enter(.walk(min(max(t + dx, b.lowerBound), b.upperBound)), for: 120)
            } else if walkingTo == nil {
                placed = .zero
                place()
            }
        }
    }

    private func fallOff() {
        petLog("\(species.name): window \(perch.map(String.init) ?? "?") gone or covered, falls off")
        if case .walk = state { stopWalkAnimation() }
        perch = nil
        climbTarget = nil
        vy = 0
        enter(.fall, for: 0)
        schedule(1.0 / 30)
    }

    /// Landing on a window gives it a tiny bounce (only with "Nudge windows" on, and only while
    /// you're not using the mouse or keyboard).
    private func landedBump(_ l: Ledge) {
        guard settings.config.petsNudgeWindows, WindowMover.idleSeconds > 2,
              let w = world?.appWindows.first(where: { $0.id == l.id }) else { return }
        if WindowMover.move(w, dx: 0, dy: 4) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                let now = TrackedWindow(id: w.id, pid: w.pid, frame: w.frame.offsetBy(dx: 0, dy: 4))
                WindowMover.move(now, dx: 0, dy: -4)
            }
        }
    }

    // MARK: Chasing the pointer

    private func pointerInReach() -> Bool {
        guard let screen = screenUnderPet(), screen.frame.contains(pointer) else { return false }
        return pointer.y - floorY() < size.height * (followingFriend ? 5 : 1.8) && abs(pointer.x - (pos.x + size.width / 2)) < 520
    }

    private func canChase(_ now: TimeInterval) -> Bool {
        settings.config.petsChasePointer && feelsPlayful && perch == nil && !directed && playRounds == 0 && !dragging
            && now > chaseCooldown && (now > Self.nextChase || pointerDemo || strokeDemo) && now - pointerMovedAt < 0.6 && pointerInReach() && !pointerOnBody
    }

    /// The pointer is on the pet itself: you're about to stroke it, so it shouldn't run off.
    private var pointerOnBody: Bool {
        CGRect(origin: pos, size: size).insetBy(dx: -4, dy: -4).contains(pointer)
    }

    /// Mostly they let the pointer pass; about one visit in three looks like a toy.
    private func noticePointer(_ now: TimeInterval) {
        guard pointerInReach() else { return }
        if now - pointerLastNear > 3 { feelsPlayful = pointerDemo || strokeDemo || Int.random(in: 0..<3) == 0 }
        pointerLastNear = now
    }

    /// Just been petted and the hand is leaving: often they trot after it for a few seconds.
    private func wantsMore(_ now: TimeInterval) -> Bool {
        followingFriend = true
        defer { followingFriend = false }
        return settings.config.petsChasePointer && perch == nil && !dragging && now - pointerMovedAt < 4
            && !pointerOnBody && pointerInReach() && (strokeDemo || Double.random(in: 0..<1) < 0.65)
    }

    private func startChase(_ now: TimeInterval, followUp: Bool = false) {
        feelsPlayful = false
        followingFriend = followUp
        chaseLimit = followUp ? .random(in: 3...5) : (pointerDemo ? 25 : 8)
        Self.nextChase = now + .random(in: 90...240)
        chaseStart = now
        pointerAwaySince = nil
        lastPounce = now
        spawn(followUp ? "h" : "b", count: 1)
        petLog("\(species.name): \(followUp ? "trots after you for a bit" : "starts chasing the pointer")")
        enter(.chase, for: 30)
    }

    private func tickChase(_ now: TimeInterval, dt: TimeInterval) {
        let near = pointerInReach()
        if near { pointerAwaySince = nil } else if pointerAwaySince == nil { pointerAwaySince = now }
        if let away = pointerAwaySince, now - away > 1.2 { endChase(now, sleepy: false); return }
        if now - chaseStart > chaseLimit { endChase(now, sleepy: false); return }
        let centre = pos.x + size.width / 2
        let onBody = pointerOnBody     // hold still to be stroked
        if !onBody, abs(pointer.x - centre) > 8 { facingRight = pointer.x > centre }
        let dx = pointer.x - (pos.x + noseOffset(facingRight: facingRight))
        chaseMoving = false
        guard near else { return }
        if !onBody, abs(dx) > 10, now >= pounceUntil {
            let step = min(abs(dx), CGFloat(species.walkSpeed) * 3.2 * CGFloat(dt))
            let b = floorBounds()
            let nx = min(max(pos.x + (dx > 0 ? step : -step), b.lowerBound), b.upperBound)
            walked += abs(nx - pos.x)
            chaseMoving = abs(nx - pos.x) > 0.3
            pos.x = nx
        } else if onBody || abs(dx) <= 10 {
            // Caught up: pounce now and then, or curl up next to a pointer that stays put.
            if now - pointerMovedAt > 2.6 { endChase(now, sleepy: true); return }
            if now - lastPounce > 1.1, now - lastStroke > 0.8, pointer.y - floorY() < size.height * 1.1 {
                lastPounce = now
                pounceUntil = now + 0.5
                hopStart = now
                petLog("\(species.name): pounces")
                if Int.random(in: 0..<4) == 0 { speak() }
            }
        }
    }

    private func endChase(_ now: TimeInterval, sleepy: Bool) {
        chaseCooldown = (strokeDemo ? now : pointerDemo ? now + 4 : now + .random(in: 25...60))
        petLog("\(species.name): stops chasing\(sleepy ? ", curls up next to the pointer" : "")")
        chaseMoving = false
        followingFriend = false
        if sleepy {
            napHearts = true
            enter(.sleep, for: .random(in: 8...14))
        } else {
            heart()
            enter(.sit, for: .random(in: 3...6))
        }
    }

    // MARK: Nudging windows

    /// A window whose bottom reaches down to where we walk, with room to stand beside it.
    private func nudgeCandidate() -> (TrackedWindow, Bool)? {
        guard let w = world, let screen = screenUnderPet() else { return nil }
        let fy = floorY()
        for win in w.appWindows {
            let bottom = mainHeight - win.frame.maxY
            if let only = pushDemoPID, win.pid != only { continue }
            guard win.frame.width >= 160, win.frame.width < screen.frame.width - 4,
                  bottom < fy + size.height * 0.8, mainHeight - win.frame.minY > fy + size.height * 0.5 else { continue }
            guard screen.frame.intersects(CGRect(x: win.frame.minX, y: bottom, width: win.frame.width, height: win.frame.height)) else { continue }
            let right = pos.x + size.width / 2 < win.frame.midX
            let standX = right ? win.frame.minX - offset(column: species.pushColumn, facingRight: true) : win.frame.maxX - offset(column: species.pushColumn, facingRight: false)
            guard floorBounds().contains(standX) else { continue }
            guard right ? win.frame.maxX + 24 < screen.frame.maxX : win.frame.minX - 24 > screen.frame.minX else { continue }
            return (win, right)
        }
        return nil
    }

    private static let shoves = 4, shoveTime = 0.6

    private func startPush() {
        guard let t = nudgeTarget, pushDemoPID != nil || WindowMover.idleSeconds > 2.5 else {
            nudgeTarget = nil
            enter(.sit, for: 3)
            return
        }
        facingRight = t.right
        pushed = 0
        pushTotal = CGFloat(Int.random(in: 10...20))
        petLog("\(species.name): pushes window \(t.id) \(t.right ? "right" : "left") by \(Int(pushTotal)) pt")
        enter(.push, for: Double(Self.shoves) * Self.shoveTime + 0.3)
    }

    /// Leaning in, or pushing? Each shove is a short breather and then a smooth push.
    private func shovePhase(_ now: TimeInterval) -> (index: Int, push: Double) {
        let t = max(0, now - stateStart), k = Int(t / Self.shoveTime)
        guard k < Self.shoves else { return (Self.shoves, 0) }
        return (k, max(0, (t - Double(k) * Self.shoveTime) / Self.shoveTime - 0.4) / 0.6)
    }

    /// Four smooth shoves, 10–20 points in all, the pet stepping along with the window. It stops the
    /// moment you touch the mouse or keyboard, or if the window won't move.
    private func tickPush(_ now: TimeInterval) {
        if let t = nudgeTarget {
            let (k, p) = shovePhase(now)
            let eased = p * p * (3 - 2 * p)
            let goal = (pushTotal * CGFloat((Double(k) + eased) / Double(Self.shoves))).rounded()
            let step = min(goal, pushTotal) - pushed
            if step >= 1 {
                let dx = t.right ? step : -step
                world?.windowWillMove()
                guard pushDemoPID != nil || WindowMover.idleSeconds > 0.5,
                      let w = world?.appWindows.first(where: { $0.id == t.id }), WindowMover.move(w, dx: dx, dy: 0) else {
                    petLog("\(species.name): stops pushing")
                    nudgeTarget = nil
                    enter(.sit, for: .random(in: 2...4))
                    return
                }
                pushed += step
                pos.x += dx
            }
        }
        if now > stateUntil {
            petLog("\(species.name): pushed it \(Int(pushed)) pt")
            nudgeTarget = nil
            heart()
            enter(.sit, for: .random(in: 3...6))
        }
    }

    // MARK: Yarn ball

    private func startPlay() {
        guard let vf = screenUnderPet()?.visibleFrame else { enter(.sit, for: 5); return }
        let roomRight = vf.maxX - (pos.x + size.width), roomLeft = pos.x - vf.minX
        facingRight = roomRight >= roomLeft
        guard max(roomRight, roomLeft) > 220 else { enter(.sit, for: 5); return }
        ballX = facingRight ? pos.x + noseOffset(facingRight: true) + scale
                            : pos.x + noseOffset(facingRight: false) - scale - ballSize
        ballRoll = nil
        ballFrame = 0
        placeBall()
        view?.ball.isHidden = false
        let pop = CABasicAnimation(keyPath: "opacity")
        pop.fromValue = 0; pop.toValue = 1; pop.duration = 0.3
        view?.ball.add(pop, forKey: "pop")
        playRounds = .random(in: 3...5)
        enter(.crouch, for: .random(in: 0.9...1.6))
    }

    private func endPlay() {
        guard playRounds > 0 || ballRoll != nil else { return }
        playRounds = 0
        ballHideAt = CACurrentMediaTime() + 40
    }

    private func ballCurrentX(_ now: TimeInterval) -> CGFloat {
        guard let r = ballRoll else { return ballX }
        let t = min(1, (now - r.t) / r.duration)
        let eased = 1 - (1 - t) * (1 - t)
        return r.from + (r.to - r.from) * CGFloat(eased)
    }

    private func launchBall() {
        guard let vf = screenUnderPet()?.visibleFrame, let ball = view?.ball, let window else { return }
        ballLaunched = true
        let dir: CGFloat = facingRight ? 1 : -1
        var to = ballX + dir * .random(in: 70...150)
        // Leave room for the cat to follow.
        to = min(max(to, vf.minX + size.width + 4), vf.maxX - size.width - ballSize - 4)
        guard abs(to - ballX) > 25 else { playRounds = 1; return }
        let duration = Double(abs(to - ballX)) / 150 + 0.4
        ballRoll = (ballX, to, CACurrentMediaTime(), duration)
        let anim = CABasicAnimation(keyPath: "position.x")
        anim.fromValue = ballX - window.frame.minX + ballSize / 2
        anim.toValue = to - window.frame.minX + ballSize / 2
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(controlPoints: 0, 0, 0.5, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ball.position.x = to - window.frame.minX + ballSize / 2
        ball.add(anim, forKey: "roll")
        CATransaction.commit()
        ballX = to
    }

    private func placeBall() {
        guard let window, let ball = view?.ball else { return }
        let f = window.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ball.frame = CGRect(x: ballX - f.minX, y: ground() - f.minY, width: ballSize, height: ballSize)
        ball.contents = YarnBall.frames[ballFrame % 4]
        CATransaction.commit()
    }

    private func updateBall(_ now: TimeInterval) {
        guard let ball = view?.ball, !ball.isHidden else { return }
        if let r = ballRoll {
            let x = ballCurrentX(now)
            let frame = Int(abs(x - r.from) / (2.5 * scale)) % 4
            if frame != ballFrame {
                ballFrame = frame
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                ball.contents = YarnBall.frames[(r.to > r.from ? frame : 3 - frame)]
                CATransaction.commit()
            }
            if now - r.t >= r.duration { ballRoll = nil }
        }
        if playRounds == 0, ballRoll == nil, ballHideAt > 0, now > ballHideAt {
            ballHideAt = 0
            ball.isHidden = true
        }
    }

    // MARK: Tick

    private func tick() {
        guard let window, window.isVisible else { return }
        let now = CACurrentMediaTime()
        let dt = min(0.25, now - lastTick)
        lastTick = now
        let c = settings.config

        // It may have walked out from under a still cursor: stop catching clicks there.
        // (Also notices stroking when no mouse-moved events reach us.)
        mouseMoved()

        if pointerDemo, let screen = screenUnderPet() {
            let phase = now.truncatingRemainder(dividingBy: 16)
            if phase < 11 { pointer = NSPoint(x: screen.frame.midX + 380 * sin(now * 0.7), y: floorY() + 30); pointerMovedAt = now }
        }

        noticePointer(now)

        switch state {
        case .sit:
            if canChase(now), Double.random(in: 0..<1) < 0.3 { startChase(now) }
            else if now > stateUntil, !directed { decideNext() }
        case .jump:
            tickJump(now)
        case .chase:
            tickChase(now, dt: dt)
        case .push:
            tickPush(now)
        case .walk(let target):
            walked = abs(walkX(now) - walkFrom.x)
            if abs(target - walkX(now)) < 0.5 {
                pos.x = target
                running = false
                if let c = climbTarget {
                    climbTarget = nil
                    startJump(onto: c)
                } else if nudgeTarget != nil {
                    startPush()
                } else if destination != nil {
                    arrive()
                } else if playRounds > 0 {
                    enter(.crouch, for: .random(in: 0.7...1.4))
                } else if goingToNap {
                    goingToNap = false
                    let cosy = [fireplace?.visibleFrame, tree?.visibleFrame].compactMap { $0 }
                        .min { abs($0.midX - pos.x) < abs($1.midX - pos.x) }
                    facingRight = cosy.map { $0.midX > pos.x + size.width / 2 } ?? facingRight
                    enter(.sleep, for: .random(in: 40...90))
                } else {
                    enter(.sit, for: .random(in: 4...9))
                }
            }
        case .sleep:
            if now > stateUntil { directed = false; enter(.sit, for: .random(in: 3...6)) }
            if napHearts {
                if now - lastParticle > 2.2 { spawn(Bool.random() ? "h" : "z", count: 1) }
            } else if now - lastParticle > 1.8 { spawn("z", count: 1) }
        case .purr:
            if now > pettingUntil { nextPettingMove(now) }
            if now > stateUntil {
                if wantsMore(now) { startChase(now, followUp: true) } else { enter(.sit, for: .random(in: 3...6)) }
                break
            }
            if now - lastParticle > 0.5 { spawn("h", count: 1) }
            sound.setPurring(true, volume: c.petVolume)
        case .meow:
            if now > stateUntil { enter(.sit, for: .random(in: 3...7)) }
        case .stretch:
            if now > stateUntil { enter(.sit, for: .random(in: 3...6)) }
        case .crouch:
            if now > stateUntil { ballLaunched = false; enter(.swat, for: 0.45) }
        case .swat:
            if !ballLaunched, now - stateStart > 0.16 { launchBall() }
            if now > stateUntil {
                playRounds -= 1
                if playRounds > 0 {
                    // Chase: stop with the nose right behind where the ball ends up.
                    let target = facingRight ? ballX - noseOffset(facingRight: true) - scale
                                             : ballX + ballSize + scale - noseOffset(facingRight: false)
                    let b = bounds()
                    walk(to: min(max(target, b.lowerBound), b.upperBound), speed: CGFloat(species.walkSpeed) * 2.2)
                } else {
                    endPlay()
                    enter(.sit, for: .random(in: 4...8))
                }
            }
        case .pose(let a):
            // Catching snowflakes on the tongue: flakes drift down towards the face.
            if a == .lookUp, now - lastParticle > 0.55 { spawn("s", count: 1) }
            if now > stateUntil {
                directed = false
                destination = nil
                enter(.sit, for: .random(in: 3...6))
            }
        case .held:
            break
        case .fall:
            let before = pos.y
            vy -= 2400 * dt
            pos.y += vy * dt
            var g = ground()
            // Dropped (or fell) onto a window top on the way down: land there.
            if settings.config.petsClimbWindows, perch == nil, let l = ledgeBelow(from: before, to: pos.y) {
                perchOn(l)
                petLog("\(species.name): dropped onto window \(l.id)")
                g = ledgeTop(l)
                landedBump(l)
            }
            if pos.y <= g {
                pos.y = g
                vy = 0
                hopStart = now - 0.05
                enter(.sit, for: .random(in: 2...5))
            }
        }

        // Keep on screen horizontally (e.g. after the Dock or resolution changes).
        var walking = false
        if case .walk = state { walking = true }
        if !dragging, state != .fall, state != .jump, !walking {
            let b = bounds()
            pos.x = min(max(pos.x, b.lowerBound), b.upperBound)
            if case .held = state {} else { pos.y = ground() }
        }

        // Blinks and ear twitches while sitting.
        if now > nextBlink { blinkUntil = now + 0.16; nextBlink = now + .random(in: 2.5...6) }
        if now > nextTwitch { twitchUntil = now + 0.3; nextTwitch = now + .random(in: 7...16) }

        updateParticles(dt)
        updateBall(now)
        render(now)

        let hopping = now - hopStart < 0.34
        let hop = hopping ? 14 * sin(.pi * (now - hopStart) / 0.34) * scale / 2.5 : 0
        let target = CGRect(x: pos.x, y: (pos.y + hop).rounded(), width: size.width, height: size.height)
        if !walking, target != placed {
            placed = target
            place(hop: hop)
        }

        switch state {
        case .fall, .held, .jump, .chase: schedule(1.0 / 30)
        case .push: schedule(1.0 / 30)
        case _ where hopping || now - hopStart < 0.4: schedule(1.0 / 30)
        case .walk where running: schedule(1.0 / 15)
        case .crouch, .swat: schedule(1.0 / 12)
        case _ where ballRoll != nil: schedule(1.0 / 15)
        case .sleep: schedule(1.0 / 4)
        default: schedule(1.0 / 8)
        }
    }

    /// Where the pointer is (or a pretend one with `--stroke-demo`).
    private func mouseLocation() -> NSPoint {
        guard strokeDemo else { return NSEvent.mouseLocation }
        let now = CACurrentMediaTime(), phase = now.truncatingRemainder(dividingBy: 12)
        let body = NSPoint(x: walkX(now) + size.width / 2, y: pos.y + size.height * 0.35)
        if phase >= 8 {                             // then moves off to the side
            let c = strokeCentre ?? body
            if phase > 11.9 { strokeCentre = nil }
            let dir: CGFloat = c.x > (screenUnderPet()?.frame.midX ?? 0) ? -1 : 1
            return NSPoint(x: c.x + dir * min(400, 200 * CGFloat(phase - 8)), y: c.y + 90)
        }
        if phase < 2 { return NSPoint(x: body.x + 300 * CGFloat(1 - phase / 2) + 1, y: body.y + 40 * CGFloat(1 - phase / 2)) }
        // Strokes one fixed spot, like a hand that doesn't follow the pet around.
        let c = strokeCentre ?? body
        strokeCentre = c
        return NSPoint(x: c.x + size.width * 0.25 * CGFloat(sin(phase * 7)), y: c.y)
    }

    private func addMouseMonitors() {
        if strokeDemo, strokeTimer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.mouseMoved() }
            RunLoop.main.add(t, forMode: .common)
            strokeTimer = t
        }
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: handler) { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { handler($0); return $0 }) { mouseMonitors.append(l) }
    }

    private func removeMouseMonitors() {
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
    }

    /// Makes the pet clickable only under its own pixels, and turns stroking into purring:
    /// moving the cursor back and forth over the pet (no button held) makes it purr.
    private func mouseMoved() {
        guard let window, !dragging else { return }
        let now = CACurrentMediaTime()
        let m = mouseLocation()
        if hypot(m.x - pointer.x, m.y - pointer.y) > 1 { pointerMovedAt = now }
        pointer = m
        let over = isOpaque(at: m)
        if window.ignoresMouseEvents == over { window.ignoresMouseEvents = !over }
        let last = lastMouse
        lastMouse = m
        // Rolled over, we're flatter than before: strokes where we just sat still count.
        guard over || (state == .purr && pointerOnBody), let last, NSEvent.pressedMouseButtons == 0 else {
            // Strokes may slip past the edge for a moment.
            if now - lastStroke > 0.4 { petAmount = 0 }
            return
        }
        let moved = min(hypot(m.x - last.x, m.y - last.y), 40)
        guard moved > 0.5 else { return }
        lastStroke = now
        petAmount += moved
        if state == .purr {
            stateUntil = max(stateUntil, now + 2.2)
            if !strokeDemo { chaseCooldown = max(chaseCooldown, now + 20) }
        } else if petAmount > 160, state != .held, state != .fall, state != .jump {
            petAmount = 0
            if !strokeDemo { chaseCooldown = max(chaseCooldown, now + 20) }   // enjoy it for a while
            interrupted()
            petLog("\(species.name): purrs")
            enter(.purr, for: 2.5)
            nextPettingMove(now)
            spawn("h", count: 1)
            tick()
        }
    }

    /// Something different every few seconds while you keep stroking.
    private func nextPettingMove(_ now: TimeInterval) {
        petting = species.petting.filter { $0 != petting }.randomElement() ?? .purr
        pettingStart = now
        pettingUntil = now + .random(in: 3...5)
        petLog("\(species.name): petting move \(petting.rawValue)")
    }

    private func isOpaque(at p: NSPoint) -> Bool {
        guard let grid = lastGrid else { return false }
        let left = walkX(CACurrentMediaTime())
        let rect = CGRect(x: left, y: pos.y, width: size.width, height: size.height)
        guard rect.contains(p) else { return false }
        let x = Int((p.x - rect.minX) / scale)
        let y = Int((rect.maxY - p.y) / scale)
        // be a little generous: check the pixel and its neighbours
        for dy in -1...1 { for dx in -1...1 where grid[x + dx, y + dy] != "." { return true } }
        return false
    }

    // MARK: Particles (hearts, z's, notes)

    private func spawn(_ kind: Character, count: Int) {
        lastParticle = CACurrentMediaTime()
        for _ in 0..<count {
            let (x, y): (Double, Double)
            let w = Double(species.canvasSize.w), h = Double(species.canvasSize.h)
            switch kind {
            case "z": (x, y) = facingRight ? (w * 0.75, h * 0.62) : (w * 0.17, h * 0.62)
            case "n", "b": (x, y) = (w * 0.68, 6)
            case "s": (x, y) = (Double.random(in: w * 0.3...w * 0.62), 0)
            default:
                if state == .sleep { (x, y) = facingRight ? (w * 0.8, h * 0.6) : (w * 0.06, h * 0.6) }
                else { (x, y) = (Double.random(in: w * 0.3...w * 0.6), 10) }
            }
            particles.append(Particle(kind: kind, x: x, y: y, age: 0, seed: .random(in: 0...6)))
        }
    }

    private func spawnHeartAtNose() {
        lastParticle = CACurrentMediaTime()
        let w = Double(species.canvasSize.w), nose = Double(species.noseColumn)
        particles.append(Particle(kind: "h", x: facingRight ? nose - 4 : w - nose - 1,
                                  y: Double(species.canvasSize.h) * 0.3, age: 0, seed: 0))
    }

    private func updateParticles(_ dt: Double) {
        for i in particles.indices {
            particles[i].age += dt
            particles[i].y += dt * (particles[i].kind == "s" ? 9 : particles[i].kind == "z" ? -4 : -7)
            particles[i].x += sin(particles[i].age * 3 + particles[i].seed) * dt * 3
        }
        particles.removeAll { $0.age > 2.2 || $0.y < -4 }
    }

    private static let shapes: [Character: [String]] = [
        "h": ["hh.hh", "hhhhh", ".hhh.", "..h.."],
        "z": ["zzzz", "..z.", ".z..", "zzzz"],
        "n": ["..zz", "..z.", "..z.", "zzz.", "zz.."],
        "b": ["z.z", "z.z", "z.z", "...", "z.z"],          // "!!" for a woof
        "s": [".z.", "z.z", ".z."],                         // a snowflake to catch
    ]

    // MARK: Render

    private func render(_ now: TimeInterval) {
        let action: PetAction
        var forced: Int?
        switch state {
        case .sit: action = .sit
        case .walk: action = running ? .run : .walk
        case .sleep: action = .sleep
        case .purr: action = petting
        case .meow: action = .meow
        case .held: action = .held
        case .fall: action = .fall
        case .stretch: action = .stretch
        case .crouch: action = .crouch
        case .swat: action = .swat
        case .pose(let a): action = a
        case .jump:
            if let j = jumpPlan, now - j.start < j.prep { action = .crouch; forced = 0 } else {
                action = .run
                if let j = jumpPlan {
                    let u = CGFloat(min(1, max(0, (now - j.start - j.prep) / j.dur)))
                    forced = (j.to.y - j.from.y) + j.height * 4 * (1 - 2 * u) > 0 ? 0 : 2
                } else { forced = 2 }
            }
        case .chase:
            if now < pounceUntil {
                action = isDog ? .bow : (isBear ? .meow : .swat)
                forced = now - lastPounce < 0.2 ? 0 : 1
            } else { action = chaseMoving ? .run : .stand }
        case .push:
            action = .push
            forced = shovePhase(now).push > 0 ? 1 : 0
        }
        let anim = species.animations[action] ?? PetAnimation(frames: 1, fps: 1)
        let frame: Int
        if let f = forced { frame = f % anim.frames } else {
        switch action {
        case .walk: frame = Int(walked / (5 * scale)) % anim.frames
        case .run: frame = Int(walked / (6 * scale)) % anim.frames
        case .swat: frame = min(anim.frames - 1, Int((now - stateStart) * anim.fps))
        default: frame = Int((now - (state == .purr ? pettingStart : stateStart)) * anim.fps) % anim.frames
        }
        }
        let mods = PetMods(blink: action == .sit && now < blinkUntil, earTwitch: action == .sit && now < twitchUntil)
        let flip = !facingRight && action.isSideView
        let key = "\(action.rawValue)-\(frame)-\(mods.blink)-\(mods.earTwitch)-\(flip)"
        var grid: PixelGrid
        if let g = cache[key] { grid = g } else {
            grid = species.draw(action, frame: frame, mods: mods)
            if flip { grid = grid.flipped() }
            cache[key] = grid
        }
        if particles.isEmpty {
            // Common case: a cached image, and nothing to do if it's already on screen.
            lastGrid = grid
            guard key != shownKey else { return }
            shownKey = key
            let img = imageCache[key] ?? grid.image(species.palette)
            imageCache[key] = img
            view?.sprite.contents = img
            return
        }
        shownKey = ""
        for p in particles {
            guard let shape = Self.shapes[p.kind] else { continue }
            // fade: drop every other pixel in the last half-second
            let fading = p.age > 1.7
            for (r, row) in shape.enumerated() {
                for (c, ch) in row.enumerated() where ch != "." {
                    let x = Int(p.x) + c, y = Int(p.y) + r
                    if fading && (x + y) % 2 == 0 { continue }
                    grid[x, y] = ch
                }
            }
        }
        lastGrid = grid
        view?.sprite.contents = grid.image(species.palette)
    }
}

