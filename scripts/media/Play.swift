// README animations for the Christmas tree, chasing the pointer and climbing onto windows.
// Drawn from the app's own art, following the same rules as the app (simplified): nothing recorded.
import AppKit

/// A plain arrow pointer (white with a dark outline).
private func drawPointer(_ c: Canvas, x: CGFloat, y: CGFloat) {
    let p = CGMutablePath()
    let pts: [(CGFloat, CGFloat)] = [(0, 0), (0, 21), (5, 16), (9, 25), (13, 23), (9, 15), (16, 15)]
    p.addLines(between: pts.map { CGPoint(x: x + $0.0, y: y + $0.1) })
    p.closeSubpath()
    c.ctx.addPath(p); c.ctx.setFillColor(rgb(0xffffff)); c.ctx.fillPath()
    c.ctx.addPath(p); c.ctx.setStrokeColor(rgb(0x111111)); c.ctx.setLineWidth(1.6); c.ctx.strokePath()
}

private func ease(_ u: Double) -> Double { let v = max(0, min(1, u)); return v * v * (3 - 2 * v) }

func renderPlay() {
    // MARK: Christmas tree: lights twinkle, snow builds up, a shake, and it tumbles off.
    do {
        let W = 520, H = 360
        let ground: CGFloat = 334
        let s: CGFloat = 5
        let tw = CGFloat(TreeArt.width) * s, th = CGFloat(TreeArt.height) * s
        let x0 = (CGFloat(W) - tw) / 2
        struct Clump { var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; var r: CGFloat }
        var clumps: [Clump] = []
        var made = false
        var seed: UInt64 = 5
        func r() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
        render("tree.gif", w: W, h: H, ground: ground, fps: 12, snow: 80, segments: [
            ("Snow settles on the branches", 6.2, { sc, t in
                let level = min(4, Int(t / 1.25))
                let g = TreeArt.grid(style: .classic, frame: Int(t / 0.28) % TreeArt.lightFrames, snow: level)
                drawGrid(sc.c, g, TreeArt.palette(.classic), x: x0, bottom: ground + 4, scale: s)
                _ = th
            }),
            ("Give it a shake", 2.8, { sc, t in
                let wob = t < 0.7 ? sin(t * 30) * (1 - t / 0.7) * 10 : 0
                let level = t < 0.35 ? 4 : 0
                let g = TreeArt.grid(style: .classic, frame: Int((t + 6.2) / 0.28) % TreeArt.lightFrames, snow: level)
                drawGrid(sc.c, g, TreeArt.palette(.classic), x: x0 + CGFloat(wob), bottom: ground + 4, scale: s)
                if t >= 0.35 && !made {
                    made = true
                    for _ in 0..<70 {
                        clumps.append(Clump(x: x0 + 20 + r() * (tw - 40), y: ground - th * (0.2 + 0.7 * r()),
                                            vx: (r() - 0.5) * 160, vy: -r() * 120, r: 2 + r() * 3.5))
                    }
                }
                let dt: CGFloat = 1.0 / 12
                for k in clumps.indices {
                    clumps[k].vy += 900 * dt; clumps[k].x += clumps[k].vx * dt; clumps[k].y += clumps[k].vy * dt
                }
                clumps.removeAll { $0.y > ground + 2 }
                for cl in clumps {
                    sc.c.ctx.setFillColor(rgb(0xf9fbff)); sc.c.ctx.fillEllipse(in: CGRect(x: cl.x - cl.r, y: cl.y - cl.r, width: cl.r * 2, height: cl.r * 2))
                }
            }),
        ])
    }

    // MARK: Chasing the pointer: they run after it, pounce, and curl up when it stays still.
    do {
        let W = 760, H = 300
        let ground: CGFloat = 278
        let pets = [Pet(Cat.lana, base: 3), Pet(Corgi(), base: 3)]
        struct Runner { var x: CGFloat; var right = true; var walked: CGFloat = 0; var lastPounce = -10.0; var moving = false; var asleep = false }
        var runners = [Runner(x: 140), Runner(x: 520)]
        let dur = 10.0
        func pointerAt(_ t: Double) -> CGPoint {
            let tt = min(t, 6.4)
            return CGPoint(x: 380 + 260 * sin(tt * 0.95), y: ground - 34 - 14 * sin(tt * 2.1))
        }
        render("chase.gif", w: W, h: H, ground: ground, fps: 15, snow: 70, segments: [
            ("Bring the pointer down: they chase it and pounce", 6.6, { sc, t in
                let p = pointerAt(t)
                for (i, pet) in pets.enumerated() {
                    var rn = runners[i]
                    let centre = rn.x + pet.w / 2
                    if abs(p.x - centre) > 8 { rn.right = p.x > centre }
                    let nose = rn.x + CGFloat(rn.right ? pet.sp.noseColumn : pet.sp.canvasSize.w - pet.sp.noseColumn) * pet.s
                    let dx = p.x - nose
                    rn.moving = false
                    let pouncing = t - rn.lastPounce < 0.5
                    if abs(dx) > 10 && !pouncing {
                        let step = min(abs(dx), CGFloat(pet.sp.walkSpeed) * 3.2 * 1.2 / 15)
                        rn.x += dx > 0 ? step : -step
                        rn.walked += step
                        rn.moving = true
                    } else if abs(dx) <= 10 && t - rn.lastPounce > 1.1 {
                        rn.lastPounce = t
                    }
                    runners[i] = rn
                    let hopT = t - rn.lastPounce
                    let hop = hopT < 0.34 ? 14 * sin(.pi * hopT / 0.34) * pet.s / 2.5 : 0
                    if t - rn.lastPounce < 0.5 {
                        pet.draw(sc.c, i == 1 ? .bow : .swat, t: t, x: rn.x, bottom: ground - CGFloat(hop), right: rn.right,
                                 frame: t - rn.lastPounce < 0.2 ? 0 : 1)
                    } else if rn.moving {
                        pet.draw(sc.c, .run, t: t, x: rn.x, bottom: ground, right: rn.right, frame: Int(rn.walked / (6 * pet.s)) % 4)
                    } else {
                        pet.draw(sc.c, .stand, t: t, x: rn.x, bottom: ground, right: rn.right)
                    }
                }
                drawPointer(sc.c, x: p.x, y: p.y)
            }),
            ("Keep it still and they curl up beside it", dur - 6.6, { sc, t in
                let p = pointerAt(6.6)
                for (i, pet) in pets.enumerated() {
                    let rn = runners[i]
                    if t < 1.2 {
                        pet.draw(sc.c, .stand, t: t, x: rn.x, bottom: ground, right: rn.right)
                    } else {
                        pet.draw(sc.c, .sleep, t: t, x: rn.x, bottom: ground, right: rn.right)
                        stream(sc.c, "h", t: t - 1.2 + Double(i) * 0.6, every: 1.3, x: rn.x + pet.w * (rn.right ? 0.75 : 0.1),
                               y: ground - pet.h * 0.55, s: pet.s * 0.8)
                    }
                }
                drawPointer(sc.c, x: p.x, y: p.y)
                // walk them back to where they started for a seamless loop
                if t > 3.1 { runners = [Runner(x: 140), Runner(x: 520)] }
            }),
        ])
    }

    // MARK: Climbing onto windows (demo): up onto a low window, riding along as it moves, back down.
    do {
        let W = 760, H = 380
        let ground: CGFloat = 356
        let pet = Pet(Cat.tory, base: 3)
        let base = CGRect(x: 290, y: 196, width: 330, height: 150)
        let dur = 10.4
        func climbFrame(_ sc: Scene, _ t: Double) {
                // the window glides right and back again
                let out: Double = 120 * ease((t - 4.6) / 1.4)
                let back: Double = 120 * ease((t - 8.6) / 1.4)
                let shift = CGFloat(out - back)
                let win = base.offsetBy(dx: shift, dy: 0)
                sc.window(win)
                let top = win.minY + 3
                let takeoff: CGFloat = 170, land: CGFloat = 320, along: CGFloat = 450
                var x: CGFloat = 50
                var y: CGFloat = ground
                var action: PetAction = .sit
                var right = true
                var frame: Int? = nil
                switch t {
                case ..<1.3:
                    x = 50 + (takeoff - 50) * CGFloat(t / 1.3); action = .walk; frame = Int((x - 50) / (5 * pet.s)) % 4
                case ..<1.65:
                    x = takeoff; action = .crouch; frame = 0
                case ..<2.3:
                    let u = CGFloat((t - 1.65) / 0.65)
                    x = takeoff + (land - takeoff) * u
                    let h: CGFloat = max(36, (ground - top) * 0.3 + 46)
                    let rise: CGFloat = (top - ground) * u
                    let arc: CGFloat = h * 4 * u * (1 - u)
                    y = ground + rise - arc
                    let slope: CGFloat = (ground - top) - h * 4 * (1 - 2 * u)
                    action = .run; frame = slope < 0 ? 2 : 0
                case ..<3.4:
                    x = land; y = top; action = .sit
                case ..<4.6:
                    x = land + (along - land) * CGFloat((t - 3.4) / 1.2); y = top; action = .walk
                    frame = Int((x - land) / (5 * pet.s)) % 4
                case ..<7.0:
                    x = along + shift; y = top; action = t < 6.0 ? .stand : .sit
                case ..<7.35:
                    x = along + shift; y = top; action = .crouch; frame = 0; right = false
                case ..<8.0:
                    let u = CGFloat((t - 7.35) / 0.65)
                    let fx = along + shift, tx: CGFloat = 200
                    x = fx + (tx - fx) * u
                    let drop: CGFloat = (ground - top) * u
                    let arc2: CGFloat = 46 * 4 * u * (1 - u)
                    y = top + drop - arc2
                    let slope2: CGFloat = (ground - top) - 46 * 4 * (1 - 2 * u)
                    action = .run; frame = slope2 < 0 ? 0 : 2; right = false
                default:
                    let u = CGFloat(min(1, (t - 8.3) / 1.8))
                    x = 200 - 150 * max(0, u); action = t < 8.3 ? .sit : .walk; right = false
                    frame = action == .walk ? Int((200 - x) / (5 * pet.s)) % 4 : nil
                }
                pet.draw(sc.c, action, t: t, x: x, bottom: y, right: right, frame: frame)
                if t > 2.3 && t < 3.4 {
                    stream(sc.c, "h", t: t - 2.3, every: 1.2, x: x + pet.w * 0.4, y: y - pet.h * 0.85, s: pet.s)
                }
        }
        render("climb.gif", w: W, h: H, ground: ground, fps: 12, snow: 70,
               segments: [("Climbing onto windows (demo)", dur, climbFrame)])
    }
}
