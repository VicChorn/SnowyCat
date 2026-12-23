import CoreGraphics
import Foundation

/// Mishytka: a round little teddy-brown bear in a striped winter scarf.
/// Unique moves: honey from his pot, waving, catching snowflakes on his tongue, rolling on his
/// back, bear hugs and sharing his honey with friends.
struct Bear: PetSpecies {
    let id = "mishytka"
    let name = "Mishytka"
    let pronoun = "he"
    let canvasSize = (w: 46, h: 44)
    let sizeFactor = 1.12
    let noseColumn = 44
    let pushColumn = 39
    let walkSpeed = 34.0
    let tricks: Set<PetAction> = [.honey, .wave, .lookUp, .roll, .glass]
    let petting: [PetAction] = [.purr, .nuzzle, .roll, .wave]
    let voice = PetVoice(meowPitch: 190, meowLength: 0.55, purrRate: 2.2, kind: .bear)

    let palette: [Character: UInt32] = [
        "K": 0x2a1a10,                                  // outline
        "B": 0x9c6b44, "H": 0xbb875a, "D": 0x74492b,    // fur, highlight, shade
        "L": 0xf3dcb6, "l": 0xd9bd92,                   // muzzle, tummy, soles
        "I": 0xe6a08a, "p": 0xc58467,                   // inner ears, paw pads
        "P": 0x24140c, "W": 0xffffff,                   // eyes/nose, sparkle
        "C": 0xf08c96, "T": 0xf27a8a, "M": 0x6e1f1f,    // blush, tongue, mouth
        "R": 0xd94452, "r": 0xf6efe2, "Q": 0xa8303d,    // scarf, its stripes, its shade
        "U": 0x5b8be0, "u": 0x3b63b0,                   // honey pot
        "Y": 0xffc23a, "y": 0xe0961c,                   // honey
        "h": 0xff6f9f, "z": 0xe8f0ff,
    ]

    let animations: [PetAction: PetAnimation] = [
        .sit: PetAnimation(frames: 4, fps: 2),
        .purr: PetAnimation(frames: 2, fps: 2.5),        // happy sway while stroked
        .meow: PetAnimation(frames: 2, fps: 5),          // a little "rawr", paws up
        .walk: PetAnimation(frames: 4, fps: 6),
        .run: PetAnimation(frames: 4, fps: 9),
        .sleep: PetAnimation(frames: 2, fps: 0.5),
        .held: PetAnimation(frames: 2, fps: 3),
        .fall: PetAnimation(frames: 1, fps: 1),
        .stand: PetAnimation(frames: 2, fps: 1.5),
        .stretch: PetAnimation(frames: 2, fps: 1.5),
        .crouch: PetAnimation(frames: 2, fps: 4),
        .swat: PetAnimation(frames: 2, fps: 4),
        .bow: PetAnimation(frames: 2, fps: 3),
        .sploot: PetAnimation(frames: 2, fps: 0.5),
        .roll: PetAnimation(frames: 2, fps: 3),
        .nibble: PetAnimation(frames: 2, fps: 4),
        .startle: PetAnimation(frames: 2, fps: 6),
        .honey: PetAnimation(frames: 4, fps: 2.2),
        .wave: PetAnimation(frames: 2, fps: 4),
        .lookUp: PetAnimation(frames: 2, fps: 2.5),
        .hug: PetAnimation(frames: 2, fps: 1.6),
        .offer: PetAnimation(frames: 2, fps: 1.5),
        .nuzzle: PetAnimation(frames: 2, fps: 2),
        .glass: PetAnimation(frames: 4, fps: 1.5),
        .push: PetAnimation(frames: 2, fps: 2),
    ]

    private static let fur: Set<Character> = ["B", "H", "D", "L", "l", "I", "R", "r", "Q", "p"]
    private static let brown: Set<Character> = ["B", "H", "D"]

    func draw(_ action: PetAction, frame f: Int, mods: PetMods) -> PixelGrid {
        switch action {
        case .sit: return sitting(eyes: mods.blink ? .closed : .open, mouth: .smile, ear: mods.earTwitch, sway: 0, scarfFlip: f % 4 == 3)
        case .purr: return sitting(eyes: .happy, mouth: .smile, ear: false, sway: f % 2 == 0 ? -1 : 1, blush: true)
        case .meow: return sitting(eyes: .happy, mouth: .open, ear: false, sway: 0, arms: f % 2 == 0 ? .rawr : .rawrHigh)
        case .honey: return sitting(eyes: f == 2 ? .happy : .open, mouth: f == 2 ? .lick : (f == 1 ? .open : .smile),
                                    ear: false, sway: 0, blush: f == 2, arms: [.pot, .potDip, .potLick, .pot][f % 4])
        case .wave: return sitting(eyes: .happy, mouth: .open, ear: false, sway: 0, arms: f % 2 == 0 ? .wave : .waveHigh, standing: true)
        case .lookUp: return sitting(eyes: .up, mouth: f % 2 == 0 ? .tongue : .open, ear: false, sway: 0, lookUp: true)
        case .walk: return walking(f % 4, happy: false)
        case .stand: return walking(0, happy: true, scarfFlip: f % 2 == 1)
        case .run: return running(f % 4)
        case .sleep, .sploot: return sleeping(breathe: f % 2 == 1)
        case .roll, .belly: return rolling(f % 2 == 1)
        case .knead: return sitting(eyes: .happy, mouth: .smile, ear: false, sway: f % 2 == 0 ? -1 : 1, blush: true)
        case .nuzzle:      // paws on his cheeks, a little bashful
            return sitting(eyes: .happy, mouth: .smile, ear: f % 2 == 1, sway: f % 2 == 0 ? 0 : 1, blush: true, arms: .cheeks)
        case .nibble: return licking(f % 2 == 1)
        case .startle: return startled(f % 2 == 1)
        case .hug, .push: return upright(arms: .hug, alt: f % 2 == 1)
        case .offer: return upright(arms: .offer, alt: f % 2 == 1)
        case .bow, .crouch, .swat, .stretch: return stretching(f % 2 == 1)
        case .glass:
            var g = sitting(eyes: f % 4 == 3 ? .happy : .open, mouth: f % 4 == 3 ? .open : .smile, ear: false, sway: 0,
                            blush: true, arms: .none, standing: true)
            let (l, r) = [(0.0, 0.0), (2.5, 0), (0, 2.5), (0.0, 0.0)][f % 4]
            g.screenPaw(at: (6.5, 28.5 - l), from: (13.5, 32.5), fur: "B", paw: "B", pad: "L")
            g.screenPaw(at: (39.5, 28.5 - r), from: (32.5, 32.5), fur: "B", paw: "B", pad: "L")
            return g
        case .held: return held(scared: false, swing: f % 2)
        case .fall: return held(scared: true, swing: 0)
        }
    }

    // MARK: Pieces

    private enum Eyes { case open, closed, happy, wide, up }
    private enum Mouth { case smile, open, tongue, lick, o }
    private enum Arms { case rest, rawr, rawrHigh, pot, potDip, potLick, wave, waveHigh, cheeks, none }

    /// A filled blob with its own dark ring, so overlapping parts stay readable.
    private func blob(_ g: inout PixelGrid, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ ch: Character = "B",
                      clipBottom: Int = Int.max) {
        g.ellipse(cx, cy, rx + 1, ry + 1, "K", clipBottom: clipBottom)
        g.ellipse(cx, cy, rx, ry, ch, clipBottom: clipBottom)
    }

    private func limb(_ g: inout PixelGrid, _ pts: [(Double, Double)], _ r: Double, _ ch: Character = "B") {
        g.stroke(pts, radius: r + 1, "K")
        g.stroke(pts, radius: r, ch)
    }

    private func frontEye(_ g: inout PixelGrid, x: Int, y: Int, _ e: Eyes) {
        switch e {
        case .open: g.stamp([".KK.", "KWPK", "KPPK", ".KK."], at: x, y)
        case .wide: g.stamp([".KK.", "KWWK", "KWPK", ".KK."], at: x, y)
        case .up: g.stamp([".KK.", "KPWK", "KPPK", ".KK."], at: x, y - 1)
        case .closed: g.stamp(["K..K", ".KK."], at: x, y + 1)
        case .happy: g.stamp([".KK.", "K..K"], at: x, y + 1)
        }
    }

    /// Round ears, big head, cream muzzle, button nose. `dy` moves the whole face.
    private func frontHead(_ g: inout PixelGrid, cx: Double, cy: Double, eyes: Eyes, mouth: Mouth, ear: Bool, blush: Bool) {
        blob(&g, cx - 10.5, cy - 9.5 + (ear ? -1 : 0), 4.2, 4.2)
        blob(&g, cx + 10.5, cy - 9.5, 4.2, 4.2)
        g.ellipse(cx - 10.5, cy - 9.5 + (ear ? -1 : 0), 2.2, 2.2, "I")
        g.ellipse(cx + 10.5, cy - 9.5, 2.2, 2.2, "I")
        blob(&g, cx, cy, 12.5, 10)
        for (x, y) in [(-8, -7), (-7, -8), (-6, -8), (-5, -9), (-4, -9)] {
            g.paint(Int(cx) + x, Int(cy) + y, "H", onlyOver: ["B"])
        }
        g.paintEllipse(cx, cy + 4.6, 5.6, 4, "L", onlyOver: ["B", "H"])           // muzzle
        let x = Int(cx), y = Int(cy)
        frontEye(&g, x: x - 8, y: y - 3, eyes)
        frontEye(&g, x: x + 4, y: y - 3, eyes)
        g.stamp(["PPPP", ".PP."], at: x - 2, y + 2)                               // nose
        g[x - 2, y + 2] = "P"; g[x - 1, y + 2] = "W"
        switch mouth {
        case .smile:
            g[x - 4, y + 4] = "P"; g[x - 3, y + 5] = "P"; g[x - 2, y + 5] = "P"; g[x - 1, y + 4] = "P"
            g[x, y + 4] = "P"; g[x + 1, y + 5] = "P"; g[x + 2, y + 5] = "P"; g[x + 3, y + 4] = "P"
        case .open:
            g.stamp(["P..P", "PMMP", "PTTP", ".PP."], at: x - 2, y + 4)
        case .tongue:
            g.stamp(["P..P", "PMMP", "PTTP", "PTTP", ".TT."], at: x - 2, y + 4)
        case .lick:
            g.stamp(["PPPP", ".TTP", ".TT."], at: x - 2, y + 4)
        case .o:
            g.stamp([".PP.", "PMMP", ".PP."], at: x - 2, y + 4)
        }
        let bl: [Int] = blush ? [-11, -10, -9] : [-10, -9]
        for d in bl { g[x + d, y + 3] = "C"; g[x - 1 - d, y + 3] = "C" }
    }

    /// The striped scarf around the neck, with one end hanging down.
    private func scarf(_ g: inout PixelGrid, cx: Double, y: Double, flip: Bool = false, hangs: Bool = true) {
        if hangs {
            let side = flip ? -1.0 : 1.0
            limb(&g, [(cx + 6 * side, y + 1), (cx + 7.5 * side, y + 6.5)], 1.7, "R")
            g.stamp(["rQr"], at: Int(cx + 7.5 * side) - 1, Int(y + 8))
        }
        g.stroke([(cx - 10, y), (cx + 10, y)], radius: 2.6, "K")
        g.stroke([(cx - 10, y), (cx + 10, y)], radius: 1.7, "R")
        for x in stride(from: Int(cx) - 10, through: Int(cx) + 10, by: 4) {
            for yy in Int(y) - 1...Int(y) + 1 { g.paint(x, yy, "r", onlyOver: ["R"]) }
        }
        for x in Int(cx) - 10...Int(cx) + 10 { g.paint(x, Int(y) + 1, "Q", onlyOver: ["R"]) }
    }

    private func honeyPot(_ g: inout PixelGrid, x cx: Double, y cy: Double, dip: Bool) {
        g.ellipse(cx, cy, 5.6, 4.6, "K")
        g.ellipse(cx, cy, 4.6, 3.6, "U")
        g.rect(Int(cx) - 4, Int(cy) - 5, Int(cx) + 3, Int(cy) - 4, "K")
        g.rect(Int(cx) - 3, Int(cy) - 5, Int(cx) + 2, Int(cy) - 5, "Y")
        g.rect(Int(cx) - 4, Int(cy) - 3, Int(cx) + 3, Int(cy) - 3, "u")
        g[Int(cx) - 2, Int(cy) - 2] = "Y"; g[Int(cx) - 2, Int(cy) - 1] = "y"     // drip
        if !dip { g[Int(cx) + 1, Int(cy) - 2] = "Y" }
        g.stamp(["YY", "Yy"], at: Int(cx) - 1, Int(cy))                          // label
        g[Int(cx) - 3, Int(cy)] = "W"
    }

    // MARK: Front views

    private func sitting(eyes: Eyes, mouth: Mouth, ear: Bool, sway: Int, blush: Bool = false,
                         arms: Arms = .rest, standing: Bool = false, lookUp: Bool = false,
                         scarfFlip: Bool = false) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let s = Double(sway)
        let cx = 23.0
        // body
        if standing {
            blob(&g, cx, 32, 10.5, 9)
            limb(&g, [(cx - 5, 38), (cx - 5.5, 41.5)], 2.6)
            limb(&g, [(cx + 5, 38), (cx + 5.5, 41.5)], 2.6)
        } else {
            blob(&g, cx + s * 0.5, 33.5, 12.5, 9.5, clipBottom: 43)
            // feet stuck out in front, soles showing
            for fx in [cx - 8.5, cx + 8.5] {
                blob(&g, fx, 39.6, 4.6, 3.4, clipBottom: 43)
                g.ellipse(fx, 39.8, 2.8, 2.1, "L")
                g.stamp(["p.p.p", "..p.."], at: Int(fx) - 2, 38)
                g[Int(fx), 40] = "p"
            }
        }
        g.paintEllipse(cx + s * 0.5, 34, 6.5, 6, "L", onlyOver: ["B"])          // tummy
        for y in 30...34 { g.paint(Int(cx - 11 + s * 0.5), y, "H", onlyOver: ["B"]) }
        // arms
        switch arms {
        case .none: break
        case .rest:
            limb(&g, [(cx - 10, 28), (cx - 11, 33), (cx - 8.5, 36)], 2.6)
            limb(&g, [(cx + 10, 28), (cx + 11, 33), (cx + 8.5, 36)], 2.6)
        case .rawr, .rawrHigh:
            let up = arms == .rawrHigh ? 1.5 : 0
            limb(&g, [(cx - 10, 29), (cx - 14, 25 - up), (cx - 13, 21 - up)], 2.6)
            limb(&g, [(cx + 10, 29), (cx + 14, 25 - up), (cx + 13, 21 - up)], 2.6)
        case .cheeks:
            limb(&g, [(cx - 10, 30), (cx - 14.5, 28), (cx - 11 + s, 24)], 2.5)
            limb(&g, [(cx + 10, 30), (cx + 14.5, 28), (cx + 11 + s, 24)], 2.5)
        case .pot, .potDip, .potLick:
            honeyPot(&g, x: cx, y: 35.5, dip: arms == .potDip)
            limb(&g, [(cx - 10, 28), (cx - 10, 33), (cx - 5.5, 35)], 2.4)
            if arms == .pot {
                limb(&g, [(cx + 10, 28), (cx + 10, 33), (cx + 5.5, 35)], 2.4)
            } else if arms == .potDip {
                limb(&g, [(cx + 10, 28), (cx + 6, 30), (cx + 1.5, 31)], 2.4)
            } else {
                limb(&g, [(cx + 10, 29), (cx + 7, 27), (cx + 2.5, 26.5)], 2.4)
            }
        case .wave, .waveHigh:
            limb(&g, [(cx - 9.5, 28), (cx - 10.5, 33), (cx - 8.5, 35.5)], 2.5)
            let tip = arms == .waveHigh ? (cx + 17.5, 15.0) : (cx + 14.5, 14.0)
            limb(&g, [(cx + 9.5, 28), (cx + 14, 22), tip], 2.5)
        }
        // head
        let headY = lookUp ? 16.5 : 18.0
        frontHead(&g, cx: cx + s, cy: headY, eyes: eyes, mouth: mouth, ear: ear, blush: blush)
        scarf(&g, cx: cx + s * 0.5, y: 28.6, flip: scarfFlip)
        // paws (after the scarf so a raised paw is in front of it)
        switch arms {
        case .cheeks:
            for px in [cx - 10 + s, cx + 10 + s] {
                blob(&g, px, 23, 2.6, 2.4)
                g[Int(px) - 1, 22] = "H"
            }
        case .potDip: g.ellipse(cx + 1.5, 31, 2, 1.6, "Y")
        case .potLick: g.ellipse(cx + 2.5, 26.5, 1.6, 1.2, "Y")
        case .wave, .waveHigh:
            let tip = arms == .waveHigh ? (cx + 17.5, 15.0) : (cx + 14.5, 14.0)
            g.ellipse(tip.0, tip.1, 1.6, 1.6, "L")
            g[Int(tip.0), Int(tip.1)] = "p"
        case .rawr, .rawrHigh:
            let up = arms == .rawrHigh ? 1.5 : 0
            for t in [(cx - 13, 21 - up), (cx + 13, 21 - up)] {
                g.ellipse(t.0, t.1, 1.6, 1.6, "L"); g[Int(t.0), Int(t.1)] = "p"
            }
        default: break
        }
        return g
    }

    private func held(scared: Bool, swing: Int) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let sw = Double(swing) * 0.7, cx = 23.0
        limb(&g, [(cx - 5, 36), (cx - 5.5 - sw, 41.5)], 2.6)
        limb(&g, [(cx + 5, 36), (cx + 5.5 - sw, 41.5)], 2.6)
        blob(&g, cx, 31.5, 9.5, 8.5)
        g.paintEllipse(cx, 32.5, 5.5, 5.5, "L", onlyOver: ["B"])
        limb(&g, [(cx - 9, 27), (cx - 13, 22), (cx - 13.5, 18.5)], 2.4)
        limb(&g, [(cx + 9, 27), (cx + 13, 22), (cx + 13.5, 18.5)], 2.4)
        frontHead(&g, cx: cx, cy: 17, eyes: scared ? .wide : .happy, mouth: scared ? .o : .smile, ear: false, blush: !scared)
        scarf(&g, cx: cx, y: 27.4, hangs: false)
        for t in [(cx - 13.5, 18.5), (cx + 13.5, 18.5)] { g.ellipse(t.0, t.1, 1.6, 1.6, "L") }
        return g
    }

    // MARK: Side views (facing right)

    private typealias Leg = (top: (Double, Double), foot: (Double, Double))

    /// On all fours: round body, chunky legs, big head, little tail, scarf end flying behind.
    private func profile(far: [Leg], near: [Leg], body: (x: Double, y: Double), headAt hc: (Double, Double),
                         eyes: Eyes, mouth: Mouth = .smile, earsBack: Bool = false, scarfFly: Double = 0,
                         headDown: Double = 0) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        for l in far { limb(&g, [l.top, l.foot], 2.3, "D") }
        g.ellipse(body.x - 12.5, body.y - 4, 2.4, 2.2, "B")                     // tail
        blob(&g, body.x, body.y, 13, 8)
        for l in near { limb(&g, [l.top, l.foot], 2.5, "B") }
        for x in Int(body.x - 9)...Int(body.x + 2) { g.paint(x, Int(body.y - 7), "H", onlyOver: ["B"]) }
        let (hx, hy) = (hc.0, hc.1 + headDown)
        let eb = earsBack ? 2.0 : 0
        blob(&g, hx - 3 - eb, hy - 7.6 + eb * 0.5, 3.2, 3.2)                    // ear
        g.ellipse(hx - 3 - eb, hy - 7.6 + eb * 0.5, 1.6, 1.6, "I")
        // scarf: a band round the neck, its end hanging (or flying back when moving fast)
        let end: (Double, Double) = scarfFly > 1.5 ? (hx - 13, hy + 4) : (hx - 8 - scarfFly, hy + 11 - scarfFly)
        limb(&g, [(hx - 6, hy + 7), end], 1.5, "R")
        g.paint(Int(end.0), Int(end.1), "r", onlyOver: ["R"])
        g.stroke([(hx - 6.5, hy + 1.5), (hx - 3.5, hy + 8.5)], radius: 2.8, "K")
        g.stroke([(hx - 6.5, hy + 1.5), (hx - 3.5, hy + 8.5)], radius: 1.9, "R")
        for (x, y) in [(Int(hx - 6), Int(hy + 3)), (Int(hx - 5), Int(hy + 6))] { g.paint(x, y, "r", onlyOver: ["R"]) }
        blob(&g, hx, hy, 8, 7.2)
        blob(&g, hx + 7.6, hy + 2.6, 4, 3.2, "L")                                // snout
        g.ellipse(hx + 6.4, hy + 1.6, 4, 3, "L")
        for x in Int(hx - 4)...Int(hx) { g.paint(x, Int(hy - 6), "H", onlyOver: ["B"]) }
        let ex = Int(hx + 1.5), ey = Int(hy - 2.5)
        switch eyes {
        case .open, .up: g.stamp([".KK", "KWP", "KPP", ".KK"], at: ex, ey)
        case .wide: g.stamp([".KK", "KWW", "KWP", ".KK"], at: ex, ey)
        case .happy: g.stamp([".KK", "K.."], at: ex, ey + 1)
        case .closed: g.stamp(["K..", ".KK"], at: ex, ey + 1)
        }
        g.stamp(["PP", "PP"], at: Int(hx + 10.5), Int(hy + 0.6))               // nose
        let mx = Int(hx + 7), my = Int(hy + 4.4)
        switch mouth {
        case .smile: g[mx, my] = "P"; g[mx + 1, my + 1] = "P"; g[mx + 2, my + 1] = "P"; g[mx + 3, my] = "P"
        case .open, .o: g.stamp(["PPP", "PMP", ".P."], at: mx, my)
        case .tongue, .lick: g.stamp(["PPPP", ".TTP", ".TT."], at: mx, my)
        }
        g[Int(hx - 1), Int(hy + 2.5)] = "C"; g[Int(hx), Int(hy + 2.5)] = "C"
        return g
    }

    private func walking(_ f: Int, happy: Bool, scarfFlip: Bool = false) -> PixelGrid {
        let bob = (f % 2 == 1) ? -1.0 : 0
        let a = [-1.6, 0, 1.6, 0][f], b = -a
        return profile(
            far: [((10, 34 + bob), (10 + b, 41.4)), ((25, 34 + bob), (25 + a, 41.4))],
            near: [((13, 35 + bob), (13 + a, 41.4)), ((28, 35 + bob), (28 + b, 41.4))],
            body: (19, 30 + bob), headAt: (33.5, 23 + bob), eyes: happy ? .happy : .open,
            scarfFly: scarfFlip ? 1 : (f % 2 == 1 ? 0.6 : 0))
    }

    /// A happy bouncy lollop.
    private func running(_ f: Int) -> PixelGrid {
        switch f {
        case 0:
            return profile(far: [((10, 33), (4.5, 38.5)), ((25, 33), (31, 38))],
                           near: [((13, 34), (7, 39.5)), ((28, 34), (34, 39))],
                           body: (19, 28.5), headAt: (33.5, 21.5), eyes: .happy, mouth: .open, earsBack: true, scarfFly: 3)
        case 2:
            return profile(far: [((11, 35), (15.5, 41.4)), ((24, 35), (20, 41.4))],
                           near: [((14, 35.5), (18, 41.4)), ((27, 35.5), (23, 41.4))],
                           body: (19, 31), headAt: (33, 24), eyes: .happy, mouth: .open, earsBack: true, scarfFly: 1)
        default:
            return profile(far: [((10, 34), (9, 41.4)), ((25, 34), (26, 41.4))],
                           near: [((13, 35), (12, 41.4)), ((28, 35), (29, 41.4))],
                           body: (19, 30), headAt: (33.5, 23), eyes: .happy, mouth: .open, earsBack: true, scarfFly: 2)
        }
    }

    /// Head down and forward, licking (honey, or a friend's ear).
    private func licking(_ alt: Bool) -> PixelGrid {
        profile(far: [((10, 34), (10, 41.4)), ((25, 34), (26, 41.4))],
                near: [((13, 35), (13, 41.4)), ((28, 35), (29.5, 41.4))],
                body: (19, 30), headAt: (34, 24), eyes: .happy, mouth: alt ? .smile : .tongue, headDown: alt ? 1.5 : 2.5)
    }

    private func startled(_ alt: Bool) -> PixelGrid {
        profile(far: [((10, 32), (9, 41.4)), ((25, 32), (26, 41.4))],
                near: [((13, 33), (12, 41.4)), ((28, 33), (29, 41.4))],
                body: (19, 28), headAt: (33.5, 20.5), eyes: .wide, mouth: .o, earsBack: true, scarfFly: alt ? 2 : 1)
    }

    /// A big front stretch, bottom in the air (also his play bow).
    private func stretching(_ alt: Bool) -> PixelGrid {
        profile(far: [((10, 28), (10, 41.4)), ((26, 36), (33, 41.4))],
                near: [((13, 29), (13, 41.4)), ((28, 37), (36, 41.6))],
                body: (19, 30), headAt: (34, 30), eyes: alt ? .closed : .happy, mouth: alt ? .open : .smile)
    }

    /// Curled up on his tummy, chin on his paws.
    private func sleeping(breathe: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let ry = breathe ? 7.0 : 6.5
        g.ellipse(4.5, 43 - ry * 1.6, 2.2, 2, "B")                                // tail
        blob(&g, 19, 43 - ry, 14, ry, clipBottom: 43)
        for x in 10...24 { g.paint(x, Int(43 - ry * 2 + 1), "H", onlyOver: ["B"]) }
        limb(&g, [(30, 41), (38, 41.4)], 2, "B")                                  // front paws
        blob(&g, 33, 33.5, 3, 3)                                                  // ear
        g.ellipse(33, 33.5, 1.5, 1.5, "I")
        blob(&g, 35, 37.5, 7, 5.6)
        blob(&g, 41, 39.4, 3.4, 2.6, "L")
        g.ellipse(40, 38.6, 3, 2.2, "L")
        g.stamp(["PP"], at: 43, 38)
        g.stamp(["K.K", ".K."], at: 35, 37)                                       // closed eye
        g[36, 40] = "C"; g[37, 40] = "C"
        // scarf as a little pillow under the chin
        g.stroke([(28, 42.2), (33, 42.6)], radius: 1.3, "R")
        g[30, 42] = "r"
        g.ellipse(37.5, 42, 2, 1.2, "L")
        g.outline(Self.fur)
        return g
    }

    /// On his back, paws in the air, soles showing, wriggling.
    private func rolling(_ alt: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let w = alt ? 1.0 : 0
        for (x, top) in [(12.0, 24.0), (18.0, 23.0), (26.0, 23.0), (31.0, 24.0)] {
            limb(&g, [(x, 33), (x - 1 + w * (x < 22 ? 1 : -1), top)], 2.4)
        }
        blob(&g, 21, 36, 14, 6.8, clipBottom: 43)
        g.paintEllipse(21, 33.5, 10, 3.6, "L", onlyOver: ["B"])
        for (x, top) in [(12.0, 24.0), (18.0, 23.0), (26.0, 23.0), (31.0, 24.0)] {
            let fx = x - 1 + w * (x < 22 ? 1 : -1)
            g.ellipse(fx, top - 0.4, 1.8, 1.4, "L")
            g[Int(fx), Int(top - 0.4)] = "p"
        }
        blob(&g, 38, 36.5, 6.6, 6)
        blob(&g, 38, 30.5 + w, 2.6, 2.6)                                          // ears (upside down)
        blob(&g, 43, 38.5, 2.4, 2.4)
        g.ellipse(36, 39.5, 3.6, 2.4, "L")
        g.stamp(["PP"], at: 35, 41)
        g.stamp([".KK.", "K..K"], at: 37, 35)
        g.stamp(["TT"], at: 35, 38)
        g[41, 38] = "C"
        g.stroke([(31, 36), (33, 40)], radius: 1.4, "R")
        g[32, 38] = "r"
        return g
    }

    /// Sitting up in profile, front paws reaching forward: a hug, or holding out the honey pot.
    private enum Reach { case hug, offer }
    private func upright(arms: Reach, alt: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        g.ellipse(8.5, 39, 2.2, 2, "B")                                          // tail
        blob(&g, 18, 33, 9.5, 9.5, clipBottom: 43)
        limb(&g, [(20, 39), (27, 41.4)], 2.4, "D")                               // feet forward
        limb(&g, [(16, 40), (24, 41.6)], 2.5)
        g.paintEllipse(21, 34, 5.5, 6, "L", onlyOver: ["B"])
        let hx = 24.0, hy = 17.0 + (alt && arms == .hug ? 1 : 0)
        blob(&g, hx - 3, hy - 7.6, 3.2, 3.2)
        g.ellipse(hx - 3, hy - 7.6, 1.6, 1.6, "I")
        blob(&g, hx, hy, 8, 7.2)
        blob(&g, hx + 7.6, hy + 2.6, 4, 3.2, "L")
        g.ellipse(hx + 6.4, hy + 1.6, 4, 3, "L")
        g.stroke([(hx - 6, hy + 6.5), (hx + 2, hy + 8.5)], radius: 2.6, "K")
        g.stroke([(hx - 6, hy + 6.5), (hx + 2, hy + 8.5)], radius: 1.7, "R")
        g.paint(Int(hx - 3), Int(hy + 7), "r", onlyOver: ["R"]); g.paint(Int(hx + 1), Int(hy + 8), "r", onlyOver: ["R"])
        switch arms {
        case .hug:
            let reach = alt ? 1.0 : 0
            limb(&g, [(21, 27), (29 + reach, 25), (35 + reach, 28)], 2.3, "D")
            limb(&g, [(20, 29), (29 + reach, 29), (36 + reach, 32)], 2.4)
            g.stamp([".KK", "K.."], at: Int(hx + 1.5), Int(hy - 1.5))                        // happy eye
            g.stamp(["PPP", ".TT", ".TT"], at: Int(hx + 7), Int(hy + 4.4))
        case .offer:
            honeyPot(&g, x: 36, y: 31, dip: alt)
            limb(&g, [(20, 28), (27, 30), (31.5, 30)], 2.3)
            g.stamp([".KK", alt ? "K.." : "KWP", alt ? "" : "KPP", alt ? "" : ".KK"], at: Int(hx + 1.5), Int(hy - 2.5))
            g[Int(hx + 7), Int(hy + 4.4)] = "P"; g[Int(hx + 8), Int(hy + 5.4)] = "P"; g[Int(hx + 9), Int(hy + 5.4)] = "P"; g[Int(hx + 10), Int(hy + 4.4)] = "P"
        }
        g.stamp(["PP", "PP"], at: Int(hx + 10.5), Int(hy + 0.6))
        g[Int(hx - 1), Int(hy + 2.5)] = "C"; g[Int(hx), Int(hy + 2.5)] = "C"
        return g
    }
}
