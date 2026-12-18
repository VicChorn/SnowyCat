import AppKit
import Combine
import QuartzCore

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

    private var window: PetWindow?
    private var view: PetView?
    private lazy var sound = PetSound(voice: species.voice)
    private var cancellables = Set<AnyCancellable>()

    private enum State: Equatable {
        case sit, walk(CGFloat), sleep, purr, meow, held, fall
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

    private var nextBlink: TimeInterval = 0, blinkUntil: TimeInterval = 0
    private var nextTwitch: TimeInterval = 0, twitchUntil: TimeInterval = 0

    private struct Particle { var kind: Character; var x: Double; var y: Double; var age: Double; var seed: Double }
    private var particles: [Particle] = []
    private var lastParticle: TimeInterval = 0

    private var dragStart: (mouse: NSPoint, pos: CGPoint)?
    private var dragging = false
    private var petAmount: CGFloat = 0
    private var lastMouse: NSPoint?
    private var mouseMonitors: [Any] = []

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
    var isFree: Bool { isShown && state == .sit && !dragging && !directed && playRounds == 0 }
    var isDirected: Bool { directed }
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
        dragStart = (p, CGPoint(x: walkX(CACurrentMediaTime()), y: pos.y))
        dragging = false
    }

    private func mouseDragged(_ p: NSPoint) {
        guard let start = dragStart else { return }
        if !dragging, hypot(p.x - start.mouse.x, p.y - start.mouse.y) > 4 {
            dragging = true
            interrupted()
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
                if settings.config.catSleepsByFire, Bool.random(), let spot = fireplaceSpot() {
                    goingToNap = true
                    walk(to: spot, speed: CGFloat(species.walkSpeed))
                } else {
                    enter(.sleep, for: .random(in: 25...70))
                }
            }))
        }
        if species.tricks.contains(.run), since(.run) > 40 {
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
        if species.tricks.contains(.crouch), since(.crouch) > 45 {
            options.append((2.2, { [self] in lastTrick[.crouch] = now; startPlay() }))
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
        guard let fire = fireplace?.visibleFrame, let screen = screenUnderPet() else { return nil }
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

    private func ground() -> CGFloat { (screenUnderPet()?.visibleFrame.minY ?? 0).rounded() }

    private func bounds() -> ClosedRange<CGFloat> {
        guard let vf = screenUnderPet()?.visibleFrame else { return 0...1000 }
        return (vf.minX + 4)...max(vf.minX + 5, vf.maxX - size.width - 4)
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
        if !dragging {
            let over = isOpaque(at: NSEvent.mouseLocation)
            if window.ignoresMouseEvents == over { window.ignoresMouseEvents = !over }
        }

        switch state {
        case .sit:
            if now > stateUntil, !directed { decideNext() }
        case .walk(let target):
            walked = abs(walkX(now) - walkFrom.x)
            if abs(target - walkX(now)) < 0.5 {
                pos.x = target
                running = false
                if destination != nil {
                    arrive()
                } else if playRounds > 0 {
                    enter(.crouch, for: .random(in: 0.7...1.4))
                } else if goingToNap {
                    goingToNap = false
                    facingRight = (fireplace?.visibleFrame.map { $0.midX > pos.x + size.width / 2 }) ?? facingRight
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
            if now > stateUntil { enter(.sit, for: .random(in: 3...6)) }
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
            vy -= 2400 * dt
            pos.y += vy * dt
            let g = ground()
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
        if !dragging, state != .fall, !walking {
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
        case .fall, .held: schedule(1.0 / 30)
        case _ where hopping || now - hopStart < 0.4: schedule(1.0 / 30)
        case .walk where running: schedule(1.0 / 15)
        case .crouch, .swat: schedule(1.0 / 12)
        case _ where ballRoll != nil: schedule(1.0 / 15)
        case .sleep: schedule(1.0 / 4)
        default: schedule(1.0 / 8)
        }
    }

    private func addMouseMonitors() {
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
        let m = NSEvent.mouseLocation
        let over = isOpaque(at: m)
        if window.ignoresMouseEvents == over { window.ignoresMouseEvents = !over }
        defer { lastMouse = m }
        guard over, let last = lastMouse else {
            petAmount = 0
            return
        }
        let moved = hypot(m.x - last.x, m.y - last.y)
        petAmount += moved
        if state == .purr {
            if moved > 0.5 { stateUntil = max(stateUntil, now + 2.2) }
        } else if petAmount > 160, state != .held, state != .fall {
            petAmount = 0
            interrupted()
            enter(.purr, for: 2.5)
            spawn("h", count: 1)
            tick()
        }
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
        switch state {
        case .sit: action = .sit
        case .walk: action = running ? .run : .walk
        case .sleep: action = .sleep
        case .purr: action = .purr
        case .meow: action = .meow
        case .held: action = .held
        case .fall: action = .fall
        case .stretch: action = .stretch
        case .crouch: action = .crouch
        case .swat: action = .swat
        case .pose(let a): action = a
        }
        let anim = species.animations[action] ?? PetAnimation(frames: 1, fps: 1)
        let frame: Int
        switch action {
        case .walk: frame = Int(walked / (5 * scale)) % anim.frames
        case .run: frame = Int(walked / (6 * scale)) % anim.frames
        case .swat: frame = min(anim.frames - 1, Int((now - stateStart) * anim.fps))
        default: frame = Int((now - stateStart) * anim.fps) % anim.frames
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

