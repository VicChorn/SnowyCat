import CoreGraphics
import Foundation

/// Biscuit: a cheerful Pembroke corgi. Big ears, white socks and chest, fluffy bottom, no tail.
/// Unique moves: the sploot, rolling over, play bows, barking and zoomies.
struct Corgi: PetSpecies {
    let id = "biscuit"
    let name = "Biscuit"
    let pronoun = "he"
    let canvasSize = (w: 44, h: 40)
    let sizeFactor = 1.0
    let noseColumn = 42
    let pushColumn = 43
    let walkSpeed = 52.0
    let tricks: Set<PetAction> = [.sploot, .roll, .bow, .run, .glass]
    let petting: [PetAction] = [.purr, .nuzzle, .roll, .stand]
    let voice = PetVoice(meowPitch: 520, meowLength: 0.5, purrRate: 3, kind: .dog)

    let palette: [Character: UInt32] = [
        "K": 0x2a1508,                                  // outline
        "B": 0xe08a3c, "H": 0xf4aa62, "D": 0xb0652a,    // ginger fur, highlight, shade
        "L": 0xfbf4e8, "l": 0xdcd0c0,                   // white fur, its shade
        "I": 0xf2a8a8,                                  // inner ear
        "P": 0x1b100c, "W": 0xffffff,                   // eyes/nose, sparkle
        "T": 0xf27a8a, "M": 0x6e1f1f, "C": 0xf3909a,    // tongue, mouth, blush
        "R": 0x2fb67a, "G": 0xffd35a,                   // collar, tag
        "h": 0xff6f9f, "z": 0xe8f0ff,
    ]

    let animations: [PetAction: PetAnimation] = [
        .sit: PetAnimation(frames: 4, fps: 3),
        .purr: PetAnimation(frames: 2, fps: 4),         // happy wiggle while petted
        .meow: PetAnimation(frames: 2, fps: 5),         // bark
        .walk: PetAnimation(frames: 4, fps: 8),
        .run: PetAnimation(frames: 4, fps: 12),
        .sleep: PetAnimation(frames: 2, fps: 0.6),
        .held: PetAnimation(frames: 2, fps: 3),
        .fall: PetAnimation(frames: 1, fps: 1),
        .stand: PetAnimation(frames: 2, fps: 3),
        .bow: PetAnimation(frames: 2, fps: 4),
        .sploot: PetAnimation(frames: 2, fps: 1),
        .roll: PetAnimation(frames: 2, fps: 4),
        .stretch: PetAnimation(frames: 2, fps: 4),
        .crouch: PetAnimation(frames: 2, fps: 4),
        .swat: PetAnimation(frames: 2, fps: 4),
        .nibble: PetAnimation(frames: 2, fps: 4),
        .startle: PetAnimation(frames: 1, fps: 1),
        .nuzzle: PetAnimation(frames: 4, fps: 2.5),
        .glass: PetAnimation(frames: 4, fps: 2.2),
        .push: PetAnimation(frames: 2, fps: 2),
    ]

    private static let fur: Set<Character> = ["B", "H", "D", "L", "l", "I"]
    private static let ginger: Set<Character> = ["B", "H", "D"]

    func draw(_ action: PetAction, frame f: Int, mods: PetMods) -> PixelGrid {
        switch action {
        case .sit: return sitting(eyes: mods.blink ? .closed : .open, tongue: f % 4 < 2, shift: 0, ear: mods.earTwitch)
        case .purr: return sitting(eyes: .happy, tongue: true, shift: f % 2 == 0 ? -1 : 1, ear: false, blush: true)
        case .meow: return sitting(eyes: .happy, tongue: false, shift: 0, ear: false, bark: true)
        case .walk: return walking(f % 4, tongue: false)
        case .stand: return walking(0, tongue: true, happy: true, wiggle: f % 2 == 1)
        case .run: return running(f % 4)
        case .sleep: return sploot(sleeping: true, breathe: f % 2 == 1)
        case .sploot: return sploot(sleeping: false, breathe: f % 2 == 1)
        case .bow, .crouch, .stretch, .swat: return bowing(f % 2 == 1)
        case .roll, .belly: return rolling(f % 2 == 1)
        case .knead: return sitting(eyes: .happy, tongue: true, shift: f % 2 == 0 ? -1 : 1, ear: false, blush: true)
        case .nuzzle:      // tilting his head into your hand
            return sitting(eyes: .happy, tongue: f % 4 != 1, shift: 0, ear: false, blush: true)
                .leaning([-1, 0, 1, 0][f % 4], top: 6, neck: 26)
        case .nibble: return walking(0, tongue: f % 2 == 0, happy: true)
        case .startle: return walking(0, tongue: false)
        case .wave, .hug: return walking(0, tongue: true, happy: true, wiggle: f % 2 == 1)
        case .honey, .offer: return walking(0, tongue: f % 2 == 0, happy: true)
        case .lookUp: return sitting(eyes: .happy, tongue: true, shift: 0, ear: false)
        case .push:        // up on the back legs, both front paws on the window
            let d = f % 2 == 1 ? 1.5 : 0.0
            return profile(legs: [((10, 32), (9 - d, 38.6)), ((26 + d, 24), (40.5, 25))],
                           near: [((12.5, 32), (12 - d, 38.6)), ((26 + d, 27), (41, 30))],
                           bodyY: 27.5, headAt: (28 + d, 17 + d * 0.5), eyes: d > 0 ? .closed : .happy,
                           tongue: d == 0, earsBack: d > 0, bodyTilt: -4)
        case .glass:
            var g = held(scared: false, swing: 0, open: f % 4 != 3)
            let (l, r) = [(0.0, 0.0), (2.5, 0), (0, 2.5), (0.0, 0.0)][f % 4]
            g.screenPaw(at: (8.5, 26.5 - l), from: (15, 31), fur: "B", paw: "L", pad: "I")
            g.screenPaw(at: (35.5, 26.5 - r), from: (29, 31), fur: "B", paw: "L", pad: "I")
            return g
        case .held: return held(scared: false, swing: f % 2)
        case .fall: return held(scared: true, swing: 0)
        }
    }

    private enum Eyes { case open, closed, happy, wide }

    private func frontEye(_ g: inout PixelGrid, x: Int, y: Int, _ e: Eyes) {
        switch e {
        case .open: g.stamp([".KK.", "KWPK", "KPPK", ".KK."], at: x, y)
        case .wide: g.stamp([".KK.", "KWWK", "KWPK", ".KK."], at: x, y)
        case .closed: g.stamp(["K..K", ".KK."], at: x, y + 1)
        case .happy: g.stamp([".KK.", "K..K"], at: x, y + 1)
        }
    }

    // MARK: Front views

    private func sitting(eyes: Eyes, tongue: Bool, shift: Int, ear: Bool, blush: Bool = false, bark: Bool = false) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let s = Double(shift)
        g.ellipse(22 + s, 30.5, 10, 8, "B", clipBottom: 38)                 // body
        g.ellipse(16.5 + s, 37.6, 3.6, 1.8, "B"); g.ellipse(27.5 + s, 37.6, 3.6, 1.8, "B") // back feet
        g.stroke([(18.5, 33), (18.5, 38.4)], radius: 1.7, "L")             // front legs (white socks)
        g.stroke([(25.5, 33), (25.5, 38.4)], radius: 1.7, "L")
        g.ellipse(22, 18.5, 10.5, 8, "B")                                   // head
        g.triangle((12, 15), (ear ? 10.5 : 11.4, ear ? 3 : 1.6), (19, 11), "B")  // big ears
        g.triangle((32, 15), (32.6, 1.6), (25, 11), "B")
        g.outline(Self.fur)
        g.paintEllipse(22, 29.5, 5.6, 6.4, "L", onlyOver: Self.ginger)      // chest
        g.paintEllipse(16.5 + s, 37.8, 2.6, 1.2, "L", onlyOver: Self.ginger) // white back toes
        g.paintEllipse(27.5 + s, 37.8, 2.6, 1.2, "L", onlyOver: Self.ginger)
        g.triangle((13.6, 13), (ear ? 12 : 12.8, ear ? 5.6 : 4.4), (17.6, 11), "I")
        g.triangle((30.4, 13), (31.2, 4.4), (26.4, 11), "I")
        g.paintEllipse(22, 17, 1.6, 6, "L", onlyOver: Self.ginger)          // blaze
        g.paintEllipse(22, 22.8, 5.6, 3.4, "L", onlyOver: Self.ginger)      // muzzle
        for (x, y) in [(14, 13), (15, 12), (16, 12)] { g.paint(x, y, "H", onlyOver: ["B"]) }
        for y in 28...33 { g.paint(13 + shift, y, "H", onlyOver: ["B"]) }
        for x in 19...24 { g.paint(x, 37, "l", onlyOver: ["L"]) }
        frontEye(&g, x: 15, y: 16, eyes)
        frontEye(&g, x: 25, y: 16, eyes)
        g.stamp(["PP", "PP"], at: 21, 20)                                   // nose
        if bark {
            g.stamp(["K..K", "KMMK", "KTTK", ".KK."], at: 20, 22)
        } else {
            g[19, 22] = "K"; g[20, 23] = "K"; g[23, 23] = "K"; g[24, 22] = "K"
            if tongue { g.stamp(["TT", "TT", "KK"], at: 21, 23) } else { g[21, 23] = "K"; g[22, 23] = "K" }
        }
        let bl: [Int] = blush ? [12, 13, 14] : [13, 14]
        for x in bl { g[x, 21] = "C"; g[43 - x, 21] = "C" }
        for x in 13...31 { g.paint(x, 26, "R", onlyOver: ["B", "H", "D", "L", "l"]) }  // collar
        g.stamp(["GG", "GG"], at: 21, 27)
        return g
    }

    private func held(scared: Bool, swing: Int, open: Bool = false) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let sw = Double(swing) * 0.6
        g.stroke([(17, 32), (16.4 - sw, 38.6)], radius: 1.6, "L")
        g.stroke([(27, 32), (27.6 - sw, 38.6)], radius: 1.6, "L")
        g.ellipse(22, 29, 8.5, 8, "B")
        g.ellipse(22, 17.5, 10.5, 8, "B")
        g.triangle((12, 14), (11.4, 0.8), (19, 10), "B")
        g.triangle((32, 14), (32.6, 0.8), (25, 10), "B")
        g.outline(Self.fur)
        g.paintEllipse(22, 29, 5, 6, "L", onlyOver: Self.ginger)
        g.triangle((13.6, 12), (12.8, 3.6), (17.6, 10), "I")
        g.triangle((30.4, 12), (31.2, 3.6), (26.4, 10), "I")
        g.paintEllipse(22, 16, 1.6, 6, "L", onlyOver: Self.ginger)
        g.paintEllipse(22, 21.8, 5.6, 3.4, "L", onlyOver: Self.ginger)
        frontEye(&g, x: 15, y: 15, scared ? .wide : (open ? .open : .happy))
        frontEye(&g, x: 25, y: 15, scared ? .wide : (open ? .open : .happy))
        g.stamp(["PP", "PP"], at: 21, 19)
        if scared { g.stamp([".KK.", "KMMK", ".KK."], at: 20, 21) }
        else { g[19, 21] = "K"; g[20, 22] = "K"; g[23, 22] = "K"; g[24, 21] = "K"; g.stamp(["TT", "TT", "KK"], at: 21, 22) }
        for x in [13, 14, 29, 30] { g[x, 20] = "C" }
        for x in 13...31 { g.paint(x, 25, "R", onlyOver: ["B", "H", "D", "L", "l"]) }
        g.stamp(["GG", "GG"], at: 21, 26)
        return g
    }

    // MARK: Side views (facing right)

    /// The long low body with the fluffy bottom, short legs and big head.
    private func profile(legs far: [((Double, Double), (Double, Double))], near: [((Double, Double), (Double, Double))],
                         bodyY: Double, headAt hc: (Double, Double), eyes: Eyes, tongue: Bool,
                         earsBack: Bool = false, mouthOpen: Bool = false, bodyTilt: Double = 0, butt: Double = 0) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        for l in far { g.stroke([l.0, l.1], radius: 1.5, "D") }
        g.stroke([(9, bodyY - bodyTilt + butt), (20, bodyY), (28, bodyY + bodyTilt)], radius: 6, "B")   // long body
        g.ellipse(7.5, bodyY - 1 - bodyTilt + butt, 4.6, 5, "B")                                        // fluffy bottom
        for l in near { g.stroke([l.0, l.1], radius: 1.6, "B") }
        let (hx, hy) = hc
        g.ellipse(hx, hy, 8.4, 7.2, "B")                                    // head
        g.ellipse(hx + 7, hy + 3.2, 3.8, 2.8, "B")                         // snout
        let back = earsBack ? 3.0 : 0
        g.triangle((hx - 5.6, hy - 3.6), (hx - 5 - back, hy - 16 + back * 1.6), (hx + 0.4, hy - 7), "B")
        g.triangle((hx - 0.6, hy - 7), (hx + 3 - back, hy - 16 + back * 1.6), (hx + 5.4, hy - 3.8), "B")
        g.outline(Self.fur)
        g.triangle((hx - 4.2, hy - 4.8), (hx - 4 - back, hy - 12.6 + back * 1.6), (hx - 0.8, hy - 6.6), "I")
        g.triangle((hx + 0.8, hy - 6.4), (hx + 2.8 - back, hy - 12.6 + back * 1.6), (hx + 4, hy - 4.6), "I")
        // white parts: chest, belly, socks, muzzle, fluff
        g.paintEllipse(hx - 3.5, hy + 7.5, 4, 4.5, "L", onlyOver: Self.ginger)
        g.paintEllipse(19, bodyY + 4.6, 9, 2.2, "L", onlyOver: Self.ginger)
        g.paintEllipse(hx + 6.2, hy + 4.2, 4.2, 2.2, "L", onlyOver: Self.ginger)
        g.paintEllipse(hx + 1, hy + 2, 2, 2.2, "L", onlyOver: Self.ginger)
        g.paintEllipse(5, bodyY + 1.4 - bodyTilt + butt, 2, 2.6, "L", onlyOver: Self.ginger)
        for l in far + near { g.paintEllipse(l.1.0, l.1.1 - 0.6, 1.8, 1.8, "L", onlyOver: ["B", "D"]) }
        for x in 10...20 { g.paint(x, Int(bodyY - 5.2), "H", onlyOver: ["B"]) }
        for x in Int(hx - 4)...Int(hx - 1) { g.paint(x, Int(hy - 5.6), "H", onlyOver: ["B"]) }
        // collar
        for y in Int(hy + 3)...Int(hy + 9) {
            g.paint(Int(hx - 6), y, "R", onlyOver: ["B", "H", "L", "D"]); g.paint(Int(hx - 5), y, "R", onlyOver: ["B", "H", "L", "D"])
        }
        g.stamp(["G"], at: Int(hx - 5), Int(hy + 10))
        // face
        let ex = Int(hx + 0.5), ey = Int(hy - 2)
        switch eyes {
        case .open: g.stamp([".KK", "KWP", "KPP", ".KK"], at: ex, ey)
        case .wide: g.stamp([".KK", "KWW", "KWP", ".KK"], at: ex, ey)
        case .happy: g.stamp([".KK", "K.."], at: ex, ey + 1)
        case .closed: g.stamp(["K..", ".KK"], at: ex, ey + 1)
        }
        g.stamp(["PP", "PP"], at: Int(hx + 9.4), Int(hy + 1.4))
        let mx = Int(hx + 5.6), my = Int(hy + 5.4)
        if mouthOpen { g.stamp(["KKKK", "KMMK", ".KK."], at: mx, my) }
        else { g[mx, my] = "K"; g[mx + 1, my] = "K"; g[mx + 2, my] = "K" }
        if tongue { g.stamp(["TT", "TT"], at: mx + 1, my + 1) }
        g[Int(hx - 1), Int(hy + 3)] = "C"
        return g
    }

    private func walking(_ f: Int, tongue: Bool, happy: Bool = false, wiggle: Bool = false) -> PixelGrid {
        let bob = (f % 2 == 1) ? -1.0 : 0
        let a = [-1.4, 0, 1.4, 0][f], b = -a
        return profile(
            legs: [((10, 32 + bob), (10 + b, 38.6)), ((26, 32 + bob), (26 + a, 38.6))],
            near: [((12.5, 32 + bob), (12.5 + a, 38.6)), ((28.5, 32 + bob), (28.5 + b, 38.6))],
            bodyY: 29 + bob, headAt: (32, 21 + bob), eyes: happy ? .happy : .open, tongue: tongue,
            butt: wiggle ? -1 : 0)
    }

    private func running(_ f: Int) -> PixelGrid {
        switch f {
        case 0:
            return profile(legs: [((10, 31), (4, 36)), ((26, 31), (33, 35.5))],
                           near: [((12, 31.5), (6, 37)), ((28, 31.5), (35, 36.5))],
                           bodyY: 28, headAt: (32.5, 20.5), eyes: .happy, tongue: true, earsBack: true)
        case 2:
            return profile(legs: [((11, 32), (15, 38.6)), ((25, 32), (21, 38.6))],
                           near: [((13, 32.5), (17, 38.6)), ((27, 32.5), (23, 38.6))],
                           bodyY: 29.5, headAt: (31.5, 22), eyes: .happy, tongue: true, earsBack: true, butt: -1.5)
        default:
            return profile(legs: [((10, 32), (9, 38.6)), ((26, 32), (27, 38.6))],
                           near: [((12, 32), (11, 38.6)), ((28, 32), (29, 38.6))],
                           bodyY: 29, headAt: (32, 21), eyes: .happy, tongue: true, earsBack: true)
        }
    }

    /// Play bow: chest down, bottom up and wiggling, mouth open.
    private func bowing(_ alt: Bool) -> PixelGrid {
        profile(legs: [((10, 28), (10, 38.6)), ((27, 34), (35, 38.6))],
                near: [((12.5, 28), (12.5, 38.6)), ((29, 35), (37, 38.8))],
                bodyY: 30, headAt: (33, 27.5), eyes: .happy, tongue: !alt, mouthOpen: alt,
                bodyTilt: 4, butt: alt ? -1 : 0)
    }

    /// The sploot: belly down, back legs stretched flat behind. Also his sleeping pose.
    private func sploot(sleeping: Bool, breathe: Bool) -> PixelGrid {
        var g = profile(legs: [((10, 35), (1.8, 37.4)), ((28, 35), (36, 38.2))],
                        near: [((12, 35.5), (3, 38.4)), ((29, 36), (37.5, 38.8))],
                        bodyY: breathe ? 32.6 : 33, headAt: (33, sleeping ? 30.5 : 28.5),
                        eyes: sleeping ? .closed : .open, tongue: !sleeping && breathe)
        if sleeping { for x in 6...30 where g[x, 39] == "." { g[x, 39] = "." } }
        return g
    }

    /// Belly up, paws in the air, wriggling.
    private func rolling(_ alt: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let w = alt ? 1.0 : 0
        g.ellipse(21, 33, 12.5, 6, "B", clipBottom: 38)
        for (x, top) in [(12.0, 21.0), (16.0, 20.0), (25.0, 20.0), (29.0, 21.0)] {
            g.stroke([(x, 29), (x - 1 + w * (x < 20 ? 1 : -1), top)], radius: 1.5, "B")
        }
        g.ellipse(33.5, 32.5, 7, 6, "B")
        g.triangle((37, 33), (43.4, 35 + w), (39, 38.5), "B")              // flopped ears
        g.triangle((36, 29), (42.6, 27 - w), (40.6, 31.6), "B")
        g.outline(Self.fur)
        g.paintEllipse(21, 30, 9.6, 3.4, "L", onlyOver: Self.ginger)       // belly
        for (x, top) in [(12.0, 21.0), (16.0, 20.0), (25.0, 20.0), (29.0, 21.0)] {
            g.paintEllipse(x - 1 + w * (x < 20 ? 1 : -1), top + 0.4, 1.8, 1.8, "L", onlyOver: Self.ginger)
        }
        g.paintEllipse(30, 34, 3.6, 2.2, "L", onlyOver: Self.ginger)
        g.stamp([".KK.", "K..K"], at: 31, 32)                                // happy eyes (upside down)
        g.stamp(["PP"], at: 28, 30)
        g.stamp(["TT", "TT"], at: 26, 27)
        g[34, 35] = "C"
        return g
    }
}
