import AppKit
import QuartzCore
import os

private let logger = Logger(subsystem: "local.snowycat.app", category: "pets")
private let echo = CommandLine.arguments.contains("--scenes")
private enum log {
    static func debug(_ message: String) {
        logger.debug("\(message)")
        if echo { FileHandle.standardError.write(Data(("[pets] " + message + "\n").utf8)) }
    }
}

/// Little scenes between the pets, every few minutes when two or more are free on one screen:
///
/// - Two pets: **snuggle** (walk up, boop noses, nap side by side with hearts) and **chase**
///   (an invitation, one runs off, the other zooms after, hearts). Biscuit also **greets** a cat
///   (bow and woof, the cat mews back, both happy).
/// - All three: **parade** (Biscuit leads, the cats follow in a line) and **pile-up nap**
///   (Biscuit sploots in the middle, a cat curled at each end).
///
/// A scene is a list of steps; each step starts something and waits until it's done (or times
/// out). If you pick up, click or stroke a pet mid-scene, the scene ends and everyone carries on.
final class PetDirector {
    private let pets: [PetController]
    private let settings: AppSettings
    private var timer: Timer?

    private struct Step {
        let start: () -> Void
        let done: () -> Bool
        let timeout: TimeInterval
    }
    private var steps: [Step] = []
    private var index = 0
    private var stepStart: TimeInterval = 0
    private var cast: [PetController] = []
    private var nextTry = CACurrentMediaTime() + 45
    private var sceneName = ""
    private var onlyScene: String?
    /// Debug: `--scenes` starts a scene every ~10 s so they can be watched (and logged).
    private let demo = CommandLine.arguments.contains("--scenes")

    init(pets: [PetController], settings: AppSettings) {
        self.pets = pets
        self.settings = settings
        if demo { nextTry = CACurrentMediaTime() + 8 }
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Start a scene right away if anyone is free (Settings button).
    func bringTogether() {
        if cast.isEmpty { tryStart(force: true) }
    }

    // MARK: Running scenes

    private func tick() {
        let now = CACurrentMediaTime()
        guard settings.config.petsTogether else {
            if !cast.isEmpty { end(pause: 60) }
            return
        }
        if cast.isEmpty {
            if now > nextTry { tryStart(force: false) }
            return
        }
        if cast.contains(where: { !$0.isShown || !$0.isDirected }) {
            log.debug("\(self.sceneName): interrupted at step \(self.index)")
            end(pause: 90); return
        }
        let s = steps[index]
        if s.done() { advance() }
        else if now - stepStart > s.timeout {
            if s.timeout >= 20 { log.debug("\(self.sceneName): step \(self.index) timed out") }
            advance()
        }
    }

    @discardableResult
    private func begin(_ name: String, _ cast: [PetController], _ steps: [Step]) -> Bool {
        if let only = onlyScene, only != name { return false }
        sceneName = name + " (" + cast.map(\.species.name).joined(separator: ", ") + ")"
        log.debug("scene \(self.sceneName) starts")
        self.cast = cast
        self.steps = steps
        index = -1
        advance()
        return true
    }

    private func advance() {
        index += 1
        guard index < steps.count else {
            log.debug("\(self.sceneName): finished")
            end(pause: demo ? 10 : .random(in: 150...300)); return
        }
        stepStart = CACurrentMediaTime()
        steps[index].start()
    }

    private func end(pause: TimeInterval) {
        cast.forEach { $0.release() }
        cast = []
        steps = []
        nextTry = CACurrentMediaTime() + (demo ? min(pause, 10) : pause)
    }

    private func wait(_ seconds: TimeInterval, then start: @escaping () -> Void = {}) -> Step {
        Step(start: start, done: { false }, timeout: seconds)
    }

    private func arrive(_ who: [PetController], timeout: TimeInterval = 40, start: @escaping () -> Void) -> Step {
        Step(start: start, done: { who.allSatisfy(\.hasArrived) }, timeout: timeout)
    }

    // MARK: Choosing a scene

    private func tryStart(force: Bool) {
        nextTry = CACurrentMediaTime() + (demo ? 3 : 25)
        var free = pets.filter(\.isFree)
        guard let screen = free.first?.screen else { return }
        free = free.filter { $0.screen == screen }
        guard free.count >= 2 else { return }
        guard force || demo || Double.random(in: 0..<1) < 0.45 else { return }

        let dog = free.first { $0.isDog }
        let bear = free.first { $0.isBear }
        let cats = free.filter { !$0.isDog && !$0.isBear }
        var options: [(weight: Double, run: () -> Bool)] = []
        if let d = dog, cats.count >= 2 {
            options.append((3, { self.parade(leader: d, followers: cats + (bear.map { [$0] } ?? [])) }))
            options.append((3, { self.pileNap(dog: d, cats: cats) }))
        }
        if let b = bear {
            let friends = free.filter { $0 !== b }
            if let f = friends.randomElement() {
                options.append((2.2, { self.bearHug(bear: b, friend: f) }))
                options.append((2.2, { self.honeyShare(bear: b, friend: f) }))
                options.append((1.2, { self.snuggle(b, f) }))
            }
            if !friends.isEmpty {
                options.append((1.8, { self.snowCatch(bear: b, friends: Array(friends.shuffled().prefix(2))) }))
            }
            if friends.count >= 2 {
                options.append((2, { self.bearNap(bear: b, friends: Array(friends.shuffled().prefix(2))) }))
                if dog == nil { options.append((1.5, { self.parade(leader: b, followers: friends) })) }
            }
            if let d = dog {
                options.append((1.5, { self.chase(chaser: d, runner: b) }))
                options.append((1.3, { self.greet(dog: d, cat: b) }))
            }
            if let c = cats.randomElement() {
                options.append((1.2, { self.chase(chaser: c, runner: b) }))
            }
        }
        if let d = dog, let c = cats.randomElement() {
            options.append((2, { self.greet(dog: d, cat: c) }))
            options.append((2, { self.chase(chaser: d, runner: c) }))
            options.append((1.5, { self.snuggle(d, c) }))
        }
        if cats.count >= 2 {
            let lana = cats.first { $0.species.id == "lana" } ?? cats[0]
            let other = cats.first { $0 !== lana } ?? cats[1]
            options.append((2, { self.snuggle(cats[0], cats[1]) }))
            options.append((1.5, { self.chase(chaser: lana, runner: other) }))
            if lana.species.id == "lana", other.species.id == "tory" {
                options.append((1.6, { self.buttNibble(lana: lana, tory: other) }))
                options.append((1.4, { self.earNibble(lana: lana, tory: other) }))
            }
        }
        // Debug: `--scene=buttNibble` (or any scene name) runs only scenes whose name matches.
        if let only = CommandLine.arguments.first(where: { $0.hasPrefix("--scene=") })?.dropFirst(8) {
            onlyScene = String(only)
        }
        // Try in a weighted-random order until one fits on screen.
        var pool = options
        while !pool.isEmpty {
            let total = pool.reduce(0) { $0 + $1.weight }
            var r = Double.random(in: 0..<total)
            let i = pool.firstIndex { r -= $0.weight; return r < 0 } ?? 0
            if pool[i].run() { return }
            pool.remove(at: i)
        }
    }

    private func fits(_ x: CGFloat, _ p: PetController) -> Bool { p.allowedX.contains(x) }

    // MARK: Scenes

    /// Walk up, boop noses, nap side by side.
    private func snuggle(_ a: PetController, _ b: PetController) -> Bool {
        let (l, r) = a.centreX <= b.centreX ? (a, b) : (b, a)
        var mid = (l.centreX + r.centreX) / 2
        mid = min(max(mid, l.allowedX.lowerBound + l.noseOffset(facingRight: true) + 2),
                  r.allowedX.upperBound + r.noseOffset(facingRight: false) - 2)
        let lx = mid - l.noseOffset(facingRight: true) + 1
        let rx = mid - r.noseOffset(facingRight: false) - 1
        guard fits(lx, l), fits(rx, r) else { return false }
        let nap = TimeInterval.random(in: 50...100)
        return begin("snuggle", [l, r], [
            arrive([l, r]) { l.goTo(x: lx, faceRight: true); r.goTo(x: rx, faceRight: false) },
            wait(2.6) { l.heart(); r.heart() },
            wait(nap) { l.nap(for: nap + 5, hearts: true); r.nap(for: nap + 5, hearts: true) },
        ])
    }

    /// An invitation (play bow or crouch), the runner dashes off, the chaser zooms after.
    private func chase(chaser c: PetController, runner r: PetController) -> Bool {
        let right = r.centreX >= c.centreX           // the runner flees away from the chaser
        let b = r.allowedX
        let rTarget = right ? b.upperBound - .random(in: 0...60) : b.lowerBound + .random(in: 0...60)
        guard abs(rTarget - r.x) > 220 else { return false }
        let cTarget = right ? rTarget + r.width * 0.2 - c.noseOffset(facingRight: true)
                            : rTarget + r.width * 0.8 - c.noseOffset(facingRight: false)
        return begin("chase", [c, r], [
            wait(1.5) {
                if c.isBear { c.hold(.wave) } else { c.hold(c.isDog ? .bow : .crouch, faceRight: right) }
                r.hold(.stand, faceRight: !right)
                c.speak()
            },
            wait(0.45) { r.goTo(x: rTarget, faceRight: right, speed: 175, run: true) },
            arrive([c, r], timeout: 25) { c.goTo(x: cTarget, faceRight: right, speed: 165, run: true) },
            wait(2.6) {
                r.hold(.stand, faceRight: !right)
                c.hold(c.isDog ? .bow : .stand, faceRight: right)
                r.heart(); c.heart()
            },
        ])
    }

    /// Biscuit trots up to a cat, bows and woofs; the cat mews back; both are delighted.
    private func greet(dog d: PetController, cat c: PetController) -> Bool {
        let dogFacesRight = c.centreX > d.centreX
        let catNose = c.x + c.noseOffset(facingRight: !dogFacesRight)
        let dx = dogFacesRight ? catNose - d.noseOffset(facingRight: true) - 3 * d.pixel
                               : catNose - d.noseOffset(facingRight: false) + 3 * d.pixel
        guard fits(dx, d) else { return false }
        return begin("greet", [d, c], [
            arrive([d], timeout: 30) {
                c.hold(.stand, faceRight: !dogFacesRight)
                d.goTo(x: dx, faceRight: dogFacesRight)
            },
            wait(1.4) { d.hold(.bow, faceRight: dogFacesRight); d.speak() },
            wait(1.2) { c.hold(.meow); c.speak(); d.hold(.stand, faceRight: dogFacesRight) },
            wait(2.6) { c.hold(.purr); d.hold(.purr); c.heart(); d.heart() },
        ])
    }

    /// Lana sneaks up behind Tory and nibbles his bottom. He jumps, turns round, she bolts and he
    /// trots after her; they end up nose to nose with hearts.
    private func buttNibble(lana l: PetController, tory t: PetController) -> Bool {
        let lanaLeft = l.centreX < t.centreX
        let tFace = lanaLeft                       // Tory looks away from Lana
        let lFace = lanaLeft                       // Lana looks at Tory
        let butt = tFace ? t.x + 6 * t.pixel : t.x + t.width - 6 * t.pixel
        let lx = butt - l.noseOffset(facingRight: lFace)
        // afterwards Lana dashes away from Tory and he follows
        let away: CGFloat = lanaLeft ? -1 : 1
        let lRun = lx + away * 170
        let tRun = lanaLeft ? lRun + l.width * 0.8 - t.noseOffset(facingRight: false)
                            : lRun + l.width * 0.2 - t.noseOffset(facingRight: true)
        guard fits(lx, l), fits(lRun, l), fits(tRun, t) else { return false }
        return begin("buttNibble", [l, t], [
            arrive([l], timeout: 40) {
                t.hold(.stand, faceRight: tFace)
                l.goTo(x: lx, faceRight: lFace, speed: CGFloat(l.species.walkSpeed) * 0.8)
            },
            wait(1.0) { l.hold(.crouch, faceRight: lFace) },
            wait(0.9) { l.hold(.nibble, faceRight: lFace) },
            wait(1.3) { t.hold(.startle, faceRight: tFace); t.hop(); t.speak() },
            wait(0.9) { t.hold(.stand, faceRight: !tFace); l.hold(.stand, faceRight: lFace) },
            wait(0.35) { l.goTo(x: lRun, faceRight: !lFace, speed: 150, run: true) },
            arrive([l, t], timeout: 15) { t.goTo(x: tRun, faceRight: !tFace, speed: 95) },
            wait(2.6) {
                l.hold(.stand, faceRight: lFace)
                t.hold(.stand, faceRight: !tFace)
                l.heart(); t.heart()
            },
        ])
    }

    /// Tory dozes off; Lana tiptoes over and gently chews his ear. He wakes with a start, gets up,
    /// and they make up with a nose boop.
    private func earNibble(lana l: PetController, tory t: PetController) -> Bool {
        let lanaRight = l.centreX > t.centreX
        let tFace = lanaRight                      // Tory's head points towards Lana
        let lFace = !lanaRight                     // Lana faces Tory
        let ear = tFace ? t.x + 29 * t.pixel : t.x + t.width - 29 * t.pixel
        let lx = ear - l.noseOffset(facingRight: lFace)
        let tNose = t.x + t.noseOffset(facingRight: tFace)
        let lBack = tNose - l.noseOffset(facingRight: lFace) + (lFace ? -1 : 1) * 2 * l.pixel
        guard fits(lx, l), fits(lBack, l) else { return false }
        return begin("earNibble", [l, t], [
            wait(2.5) { t.nap(for: 90, hearts: false, faceRight: tFace); l.hold(.sit) },
            arrive([l], timeout: 40) { l.goTo(x: lx, faceRight: lFace, speed: CGFloat(l.species.walkSpeed) * 0.7) },
            wait(0.8) { l.hold(.stand, faceRight: lFace) },
            wait(1.8) { l.hold(.nibble, faceRight: lFace) },
            wait(1.2) { t.hold(.startle, faceRight: tFace); t.hop(); t.speak() },
            arrive([l], timeout: 6) { t.hold(.stand, faceRight: tFace); l.goTo(x: lBack, faceRight: lFace, speed: 60) },
            wait(2.6) { l.heart(); t.heart(); t.hold(.stand, faceRight: tFace) },
        ])
    }

    /// Mishytka waves, walks over and gives a friend a big bear hug; the friend purrs.
    private func bearHug(bear b: PetController, friend f: PetController) -> Bool {
        let right = f.centreX > b.centreX                // Mishytka faces his friend
        // Line up his paws (column 37 of the hug pose) with the friend's middle.
        let bx = f.centreX - b.offset(column: right ? 36 : 37, facingRight: right) + (right ? -2 : 2) * b.pixel
        guard fits(bx, b) else { return false }
        return begin("bearHug", [b, f], [
            arrive([b], timeout: 40) {
                f.hold(.sit)
                b.goTo(x: bx, faceRight: right)
            },
            wait(1.6) { b.hold(.wave); b.speak() },
            wait(3.4) { b.hold(.hug, faceRight: right); f.hold(.purr); b.heart(); f.heart() },
            wait(1.6) { b.heart(); f.heart() },
            wait(2.2) { b.hold(.purr); f.hold(.purr) },
        ])
    }

    /// Mishytka is having honey; a friend wanders over, he holds out the pot, they share.
    private func honeyShare(bear b: PetController, friend f: PetController) -> Bool {
        let right = f.centreX > b.centreX
        // The pot in the "offer" pose spans columns 30–41 (facing right).
        let potEdge = right ? b.x + 41 * b.pixel : b.x + CGFloat(b.species.canvasSize.w - 41) * b.pixel
        let fx = potEdge - f.noseOffset(facingRight: !right) + (right ? 1 : -1) * f.pixel
        guard fits(fx, f) else { return false }
        return begin("honeyShare", [b, f], [
            arrive([f], timeout: 40) {
                b.hold(.honey)
                f.goTo(x: fx, faceRight: !right)
            },
            wait(1.4) { b.hold(.offer, faceRight: right); b.speak() },
            wait(3.2) { f.hold(.nibble, faceRight: !right) },
            wait(2.8) { f.hold(.purr); b.hold(.honey); f.heart(); b.heart() },
            wait(2.0) { b.heart() },
        ])
    }

    /// Everyone gathers round Mishytka and they catch snowflakes on their tongues.
    private func snowCatch(bear b: PetController, friends: [PetController]) -> Bool {
        var xs: [CGFloat] = []
        for (i, f) in friends.enumerated() {
            let left = i == 0 ? f.centreX < b.centreX : !(friends[0].centreX < b.centreX)
            xs.append(left ? b.x - f.width * 0.82 : b.x + b.width - f.width * 0.18)
        }
        guard zip(xs, friends).allSatisfy({ fits($0, $1) }) else { return false }
        let all = [b] + friends
        return begin("snowCatch", all, [
            arrive(friends, timeout: 40) {
                b.hold(.sit)
                for (f, x) in zip(friends, xs) { f.goTo(x: x, faceRight: x < b.x) }
            },
            wait(1.4) { b.hold(.wave); b.speak() },
            wait(6) { all.forEach { $0.hold(.lookUp) } },
            wait(2.8) { all.forEach { $0.hold(.purr); $0.heart() } },
        ])
    }

    /// Mishytka curls up for a nap; one friend snuggles at his back, one nose to nose.
    private func bearNap(bear b: PetController, friends: [PetController]) -> Bool {
        let sorted = friends.sorted { $0.centreX < $1.centreX }
        let lc = sorted[0], rc = sorted[sorted.count - 1]
        var bx = b.x
        func lcx(_ bx: CGFloat) -> CGFloat { bx + 5 * b.pixel - lc.noseOffset(facingRight: true) }
        func rcx(_ bx: CGFloat) -> CGFloat { bx + 45 * b.pixel - rc.noseOffset(facingRight: false) }
        if lcx(bx) < lc.allowedX.lowerBound { bx += lc.allowedX.lowerBound - lcx(bx) }
        if rcx(bx) > rc.allowedX.upperBound { bx -= rcx(bx) - rc.allowedX.upperBound }
        guard fits(bx, b), fits(lcx(bx), lc), fits(rcx(bx), rc) else { return false }
        let nap = TimeInterval.random(in: 60...110)
        let all = [b, lc, rc]
        return begin("bearNap", all, [
            arrive(all) {
                b.goTo(x: bx, faceRight: true)
                lc.goTo(x: lcx(bx), faceRight: true)
                rc.goTo(x: rcx(bx), faceRight: false)
            },
            wait(1.8) { b.hold(.wave); b.speak() },
            wait(2.0) { all.forEach { $0.heart() } },
            wait(nap) { all.forEach { $0.nap(for: nap + 5, hearts: true, faceRight: $0 === rc ? false : true) } },
        ])
    }

    /// Biscuit leads, the cats line up behind him and they all march along together.
    private func parade(leader: PetController, followers: [PetController]) -> Bool {
        let b = leader.allowedX
        let right = (b.upperBound - leader.x) >= (leader.x - b.lowerBound)
        // Line-up positions behind the leader, nose to tail.
        var xs: [CGFloat] = []
        var prevX = leader.x, prevW = leader.width, prevPixel = leader.pixel
        for f in followers {
            let x = right ? prevX + 2 * prevPixel - f.noseOffset(facingRight: true) - 4
                          : prevX + prevW - 2 * prevPixel - f.noseOffset(facingRight: false) + 4
            xs.append(x)
            prevX = x; prevW = f.width; prevPixel = f.pixel
        }
        let room = right ? b.upperBound - leader.x : leader.x - b.lowerBound
        let distance = min(room - 10, 380)
        guard distance > 150, zip(xs, followers).allSatisfy({ fits($0, $1) }) else { return false }
        let step: CGFloat = right ? distance : -distance
        let everyone = [leader] + followers
        return begin("parade", everyone, [
            arrive(followers, timeout: 40) {
                leader.hold(.stand, faceRight: right)
                for (f, x) in zip(followers, xs) { f.goTo(x: x, faceRight: right) }
            },
            wait(1.0) { leader.speak() },
            arrive(everyone, timeout: 30) {
                leader.goTo(x: leader.x + step, faceRight: right, speed: 48)
                for (f, x) in zip(followers, xs) { f.goTo(x: x + step, faceRight: right, speed: 48) }
            },
            wait(2.6) {
                if leader.isBear { leader.hold(.wave) } else { leader.hold(.bow, faceRight: right) }
                leader.speak()
                followers.forEach { $0.hold(.purr); $0.heart() }
            },
        ])
    }

    /// Biscuit sploots in the middle; one cat curls up by his fluffy bottom, the other nose to nose.
    private func pileNap(dog d: PetController, cats: [PetController]) -> Bool {
        let sorted = cats.sorted { $0.centreX < $1.centreX }
        let lc = sorted[0], rc = sorted[sorted.count - 1]
        var dx = d.x
        // left cat faces right, nose at Biscuit's bottom; right cat faces left, nose at his nose
        func lcx(_ dx: CGFloat) -> CGFloat { dx + 7 * d.pixel - lc.noseOffset(facingRight: true) }
        func rcx(_ dx: CGFloat) -> CGFloat { dx + CGFloat(42) * d.pixel - rc.noseOffset(facingRight: false) }
        if lcx(dx) < lc.allowedX.lowerBound { dx += lc.allowedX.lowerBound - lcx(dx) }
        if rcx(dx) > rc.allowedX.upperBound { dx -= rcx(dx) - rc.allowedX.upperBound }
        guard fits(dx, d), fits(lcx(dx), lc), fits(rcx(dx), rc) else { return false }
        let nap = TimeInterval.random(in: 60...110)
        let all = [d, lc, rc]
        return begin("pileNap", all, [
            arrive(all) {
                d.goTo(x: dx, faceRight: true)
                lc.goTo(x: lcx(dx), faceRight: true)
                rc.goTo(x: rcx(dx), faceRight: false)
            },
            wait(2.2) { all.forEach { $0.heart() } },
            wait(nap) { all.forEach { $0.nap(for: nap + 5, hearts: true) } },
        ])
    }
}
