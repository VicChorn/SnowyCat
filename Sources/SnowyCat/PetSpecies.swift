import CoreGraphics
import Foundation

/// What a pet can be doing. Each species draws every action it supports.
///
/// To add a new animation: add a case here, draw it in the species' `draw`, give it an entry in
/// `animations`, and (if it's a trick the pet chooses by itself) list it in the species' `tricks`
/// and handle it in `PetController.decideNext`.
enum PetAction: String, CaseIterable {
    case sit, purr, meow, walk, run, sleep, held, fall
    case stretch, crouch, swat, stand
    case bow, sploot, roll          // dog moves
    case nibble, startle            // playful nibbles (and the surprised reaction)
    case honey, wave, lookUp        // bear: honey pot, waving, catching snowflakes
    case hug, offer                 // bear: hugging a friend, holding out the honey pot
    case knead, nuzzle, belly       // while stroked: making biscuits, leaning into your hand, tummy up
    case glass                      // up on the back legs, front paws pressed against the screen
    case push                       // up on the back legs, leaning into a window's edge
}

/// Small per-frame tweaks layered on top of an animation.
struct PetMods: Hashable {
    var blink = false
    var earTwitch = false
}

struct PetAnimation {
    let frames: Int
    let fps: Double
}

/// A species = pixel art + palette + animation table + voice + personality.
protocol PetSpecies {
    var id: String { get }
    var name: String { get }
    var pronoun: String { get }              // "she" / "he"
    var canvasSize: (w: Int, h: Int) { get }
    /// Size relative to the others (1 = standard).
    var sizeFactor: Double { get }
    /// Column of the nose in side views facing right (used to line up nose boops and toys).
    var noseColumn: Int { get }
    /// Column the front paws reach when pushing a window.
    var pushColumn: Int { get }
    var palette: [Character: UInt32] { get }
    var animations: [PetAction: PetAnimation] { get }
    /// Things this pet likes to do on its own, beyond sitting, walking and napping.
    var tricks: Set<PetAction> { get }
    /// What this pet does while you stroke it; the controller switches between them.
    var petting: [PetAction] { get }
    var walkSpeed: Double { get }            // points per second
    /// Side views (walk, run, sleep, stretch, crouch, swat, stand) are drawn facing right;
    /// the controller mirrors them.
    func draw(_ action: PetAction, frame: Int, mods: PetMods) -> PixelGrid
    var voice: PetVoice { get }
}

extension PetAction {
    /// Drawn in profile (and mirrored when facing left).
    var isSideView: Bool { [.walk, .run, .sleep, .stretch, .crouch, .swat, .stand, .bow, .sploot, .roll, .nibble, .startle, .hug, .offer, .belly, .push].contains(self) }
}

/// Sound settings for a species' synthesised voice.
struct PetVoice {
    enum Kind { case cat, dog, bear }
    var meowPitch: Double      // Hz at the start of a meow (dogs: of a bark)
    var meowLength: Double     // seconds
    var purrRate: Double       // pulses per second (dogs: pants per second)
    var kind: Kind = .cat
}

// MARK: - Cats

/// Colours and markings for a cat. Lana and Tory share one drawing.
struct CatLook {
    var palette: [Character: UInt32]
    var stripes = false
    var cream = false          // cream chest and muzzle
    var chub = 1.0             // body width (1 = slim)
}

struct Cat: PetSpecies {
    let id: String
    let name: String
    let pronoun: String
    let look: CatLook
    let voice: PetVoice
    let sizeFactor: Double
    let tricks: Set<PetAction>
    let walkSpeed: Double

    /// Lana: a slim black cat with warm brown eyes and a red collar. Stretches, gets the zoomies.
    static let lana = Cat(
        id: "lana", name: "Lana", pronoun: "she",
        look: CatLook(palette: [
            "K": 0x15121d,                 // outline
            "B": 0x2e2b3b, "H": 0x4b4763, "D": 0x211f2b, "I": 0xf093b0, // fur, highlight, shade, inner ear
            "E": 0xc98a3e, "e": 0x8a5523, "P": 0x0d0b12, "W": 0xffffff, // eyes (brown)
            "C": 0xd8668a, "N": 0xf7a1bc, "M": 0x7a1f33, "T": 0xf28ca8, // blush, nose, mouth, tongue
            "R": 0xe0404c, "G": 0xffd35a, "g": 0xc99a2e,                // collar, bell
            "L": 0x4b4763,
            "h": 0xff6f9f, "z": 0xe8f0ff,                               // particles: hearts, z's/notes
        ]),
        voice: PetVoice(meowPitch: 720, meowLength: 0.42, purrRate: 24),
        sizeFactor: 1, tricks: [.stretch, .run, .glass], walkSpeed: 46
    )

    /// Tory: a bigger, rounder brown tabby with green eyes and a blue collar. Loves his yarn ball.
    static let tory = Cat(
        id: "tory", name: "Tory", pronoun: "he",
        look: CatLook(palette: [
            "K": 0x2b170b,
            "B": 0x9a6438, "H": 0xc08a58, "D": 0x6a3f22, "I": 0xf2a0b4,
            "E": 0x8fd45a, "e": 0x4f9a35, "P": 0x140a04, "W": 0xffffff,
            "C": 0xe2788a, "N": 0xf2a0b4, "M": 0x6e2418, "T": 0xf28ca8,
            "R": 0x3f7fe0, "G": 0xffd35a, "g": 0xc99a2e,
            "L": 0xf0d8b0,                                              // cream chest/muzzle
            "h": 0xff6f9f, "z": 0xe8f0ff,
        ], stripes: true, cream: true, chub: 1.16),
        voice: PetVoice(meowPitch: 540, meowLength: 0.5, purrRate: 22),
        sizeFactor: 1.18, tricks: [.crouch, .glass], walkSpeed: 38
    )

    let petting: [PetAction] = [.purr, .knead, .nuzzle, .belly]
    let canvasSize = (w: 36, h: 44)
    let noseColumn = 34
    let pushColumn = 35
    var palette: [Character: UInt32] { look.palette }

    let animations: [PetAction: PetAnimation] = [
        .sit: PetAnimation(frames: 6, fps: 3.5),
        .purr: PetAnimation(frames: 4, fps: 2),
        .meow: PetAnimation(frames: 1, fps: 1),
        .walk: PetAnimation(frames: 4, fps: 8),
        .run: PetAnimation(frames: 4, fps: 12),
        .sleep: PetAnimation(frames: 2, fps: 0.6),
        .held: PetAnimation(frames: 2, fps: 3),
        .fall: PetAnimation(frames: 1, fps: 1),
        .stretch: PetAnimation(frames: 2, fps: 0.8),
        .crouch: PetAnimation(frames: 2, fps: 5),
        .swat: PetAnimation(frames: 2, fps: 8),
        .stand: PetAnimation(frames: 2, fps: 1.2),
        .nibble: PetAnimation(frames: 2, fps: 5),
        .startle: PetAnimation(frames: 2, fps: 6),
        .knead: PetAnimation(frames: 2, fps: 2.4),
        .nuzzle: PetAnimation(frames: 4, fps: 2.5),
        .belly: PetAnimation(frames: 2, fps: 2.2),
        .glass: PetAnimation(frames: 4, fps: 1.8),
        .push: PetAnimation(frames: 2, fps: 2),
    ]

    private static let fur: Set<Character> = ["B", "H", "D", "I"]
    private static let coat: Set<Character> = ["B", "H"]

    func draw(_ action: PetAction, frame f: Int, mods: PetMods) -> PixelGrid {
        switch action {
        case .sit:
            let tail = [0, 1, 2, 3, 2, 1][f % 6]
            return sitting(tail: tail, eyes: mods.blink ? .closed : .open, mouth: .smile, ear: mods.earTwitch)
        case .purr:
            return sitting(tail: [0, 1, 0, 3][f % 4], eyes: .happy, mouth: .smile, ear: false, blushMore: true)
        case .meow:
            return sitting(tail: 2, eyes: .happy, mouth: .open, ear: false)
        case .walk: return walking(f % 4)
        case .run: return running(f % 4)
        case .sleep: return sleeping(breathIn: f % 2 == 1)
        case .held: return held(swing: f % 2, scared: false)
        case .fall: return held(swing: 0, scared: true)
        case .stretch: return stretching(yawn: f % 2 == 1)
        case .crouch: return crouching(wiggle: f % 2 == 1, swat: 0)
        case .swat: return crouching(wiggle: false, swat: 1 + f % 2)
        case .stand: return standing(tailUp: f % 2 == 1)
        case .bow: return crouching(wiggle: f % 2 == 1, swat: 0)
        case .sploot: return sleeping(breathIn: f % 2 == 1)
        case .roll: return sitting(tail: 1, eyes: .happy, mouth: .smile, ear: false)
        case .nibble: return nibbling(chomp: f % 2 == 1)
        case .startle: return startled(f % 2 == 1)
        case .wave, .hug: return standing(tailUp: f % 2 == 1)
        case .honey, .offer: return nibbling(chomp: f % 2 == 1)
        case .lookUp: return sitting(tail: 2, eyes: .happy, mouth: .open, ear: false)
        case .knead: return kneading(f % 2 == 1)
        case .nuzzle:
            return sitting(tail: [0, 1, 2, 1][f % 4], eyes: .happy, mouth: .smile, ear: false, blushMore: true)
                .leaning([-1, 0, 1, 0][f % 4], top: 10, neck: 30)
        case .belly: return bellyUp(f % 2 == 1)
        case .push: return pushing(f % 2 == 1)
        case .glass:      // peeking out at you, patting the screen
            var g = held(swing: 0, scared: false, happy: f % 4 == 3)
            let (l, r) = [(0.0, 0.0), (2.5, 0), (0, 2.5), (0.0, 0.0)][f % 4]
            g.screenPaw(at: (6.5, 30.5 - l), from: (12, 34.5), fur: "B", paw: "B", pad: "I")
            g.screenPaw(at: (29.5, 30.5 - r), from: (24, 34.5), fur: "B", paw: "B", pad: "I")
            return g
        }
    }

    // MARK: Faces

    private enum Eyes { case open, closed, happy, wide }
    private enum Mouth { case smile, open, o }

    private func eye(_ g: inout PixelGrid, x: Int, y: Int, _ kind: Eyes) {
        switch kind {
        case .open:
            g.stamp([".KKK.",
                     "KWWEK",
                     "KWPEK",
                     "KePeK",
                     ".KKK."], at: x, y)
        case .wide:
            g.stamp([".KKK.",
                     "KWEEK",
                     "KEPEK",
                     "KeeeK",
                     ".KKK."], at: x, y)
        case .closed:      // relaxed blink: ‿
            g.stamp(["K...K",
                     ".KKK."], at: x, y + 2)
        case .happy:       // ^ ^
            g.stamp([".KKK.",
                     "K...K"], at: x, y + 1)
        }
    }

    private func mouth(_ g: inout PixelGrid, cx: Int, y: Int, _ kind: Mouth) {
        // cx = left of the two centre columns
        switch kind {
        case .smile:
            g[cx - 1, y] = "K"; g[cx, y + 1] = "K"; g[cx + 1, y + 1] = "K"; g[cx + 2, y] = "K"
        case .open:
            g.stamp(["K..K",
                     "KMMK",
                     ".TT.",
                     ".KK."], at: cx - 1, y)
            g[cx - 1, y + 2] = "K"; g[cx + 2, y + 2] = "K"
        case .o:
            g.stamp([".KK.",
                     "KMMK",
                     ".KK."], at: cx - 1, y)
        }
    }

    /// A head with its own outline, so it reads clearly in front of the body.
    private func head(_ g: inout PixelGrid, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) {
        g.ellipse(cx, cy, rx + 1, ry + 1, "K")
        g.ellipse(cx, cy, rx, ry, "B")
    }

    // MARK: Front views

    private func tailPoints(_ phase: Int) -> [(Double, Double)] {
        let base: [(Double, Double)] = [(23.5, 41), (27.5, 40.6), (30.2, 38.3), (31.3, 35)]
        let tips: [[(Double, Double)]] = [
            [(31.4, 31.5), (30.2, 28.8)],
            [(32.2, 31.5), (32.0, 28.4)],
            [(32.6, 31.8), (33.6, 29.2)],
            [(31.8, 31.4), (30.9, 28.2)],
        ]
        return base + tips[phase % 4]
    }

    private func sitting(tail: Int, eyes: Eyes, mouth m: Mouth, ear: Bool, blushMore: Bool = false) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let ch = look.chub
        g.ellipse(18, 35.5 - (ch - 1) * 4, 8.2 * ch, 8 + (ch - 1) * 4, "B", clipBottom: 42)  // body
        g.stroke(tailPoints(tail), radius: 1.3 * ch, "B")
        g.ellipse(14.6 - (ch - 1) * 6, 42.2, 3, 1.6, "B"); g.ellipse(21.4 + (ch - 1) * 6, 42.2, 3, 1.6, "B") // paws
        head(&g, 18, 22.5, 11.5, 9)
        g.triangle((7.4, 18), (9, ear ? 8.5 : 7.4), (15, 14), "B")      // ears
        g.triangle((28.6, 18), (27, 7.4), (21, 14), "B")
        g.outline(Self.fur)
        g.triangle((9.6, 16), (10.2, ear ? 11.4 : 10.4), (13.4, 14), "I")
        g.triangle((26.4, 16), (25.8, 10.4), (22.6, 14), "I")
        for (x, y) in [(10, 17), (11, 16), (12, 15), (13, 15)] { g.paint(x, y, "H", onlyOver: ["B"]) }
        let bodyLeft = Int(18 - 8.2 * ch) + 1
        for y in 33...36 { g.paint(bodyLeft, y, "H", onlyOver: ["B"]) }
        for y in 39...42 { g.paint(17, y, "D", onlyOver: ["B"]); g.paint(18, y, "D", onlyOver: ["B"]) }
        if look.stripes { stripesFront(&g) }
        if look.cream {
            g.paintEllipse(18, 37.5, 4.2 * ch, 4.6, "L", onlyOver: Self.coat)
            g.paintEllipse(18, 27.2, 3.6, 2.1, "L", onlyOver: Self.coat.union(["D"]))
        }
        eye(&g, x: 11, y: 20, eyes)
        eye(&g, x: 20, y: 20, eyes)
        for x in (blushMore ? [9, 10, 11] : [10, 11]) { g[x, 26] = "C" }
        for x in (blushMore ? [24, 25, 26] : [24, 25]) { g[x, 26] = "C" }
        g[17, 26] = "N"; g[18, 26] = "N"
        mouth(&g, cx: 17, y: 27, m)
        for x in 8...27 { g.paint(x, 32, "R", onlyOver: ["B", "H", "D", "L"]) }  // collar
        g.stamp(["GG", "gg"], at: 17, 33)
        return g
    }

    /// Making biscuits: the front paws press down one after the other.
    private func kneading(_ alt: Bool) -> PixelGrid {
        var g = sitting(tail: alt ? 1 : 0, eyes: .happy, mouth: .smile, ear: false, blushMore: true)
        for (x, up) in [(13.5, alt), (22.5, !alt)] {
            let y = up ? 36.0 : 40.0
            g.stroke([(x, y - 1.5), (x, y)], radius: 3.3, "K")
            g.stroke([(x, y - 1.5), (x, y)], radius: 2.3, "B")
            g[Int(x) - 1, Int(y) + 1] = "K"; g[Int(x) + 1, Int(y) + 1] = "K"       // toes
            g[Int(x) - 1, Int(y) - 3] = "H"
        }
        return g
    }

    /// Flopped over with the tummy up and the paws in the air (facing right).
    private func bellyUp(_ alt: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let w = alt ? 1.0 : 0, ch = look.chub
        g.stroke([(6, 41), (3, 40), (1.8, alt ? 35.5 : 36.5)], radius: 1.2 * ch, "B")      // tail
        g.ellipse(14.5, 38.4, 10.5, 4.6 * ch, "B", clipBottom: 42)
        for (x, top) in [(7.0, 30.0), (11.0, 29.0), (17.0, 28.6), (21.0, 29.6)] {
            g.stroke([(x, 36), (x + (x < 14 ? w : -w), top + (alt ? 0.8 : 0))], radius: 1.3, "B")
        }
        g.triangle((28, 31.6), (34.8, 28.6), (32, 36.4), "B")                              // ears
        g.triangle((31.6, 36.4), (35, 42.8), (27, 42), "B")
        head(&g, 26, 36.4, 6.6, 5.6)
        g.outline(Self.fur)
        g.triangle((31.6, 32), (33.8, 30.2), (32.8, 34), "I")
        g.triangle((32.6, 38), (33.8, 41.4), (30.6, 41.4), "I")
        g.paintEllipse(14.5, 36.6, 7.6, 2.6 * ch, "L", onlyOver: Self.coat)                // tummy
        for (x, top) in [(7.0, 30.0), (11.0, 29.0), (17.0, 28.6), (21.0, 29.6)] {
            g.paint(Int(x + (x < 14 ? w : -w)), Int(top + (alt ? 0.8 : 0)), "I", onlyOver: Self.coat)   // paw pads
        }
        if look.stripes {
            for x in [8, 12, 16] { for y in 40...41 { g.paint(x, y, "D", onlyOver: ["B", "H"]) } }
            for x in [25, 27] { g.paint(x, 40, "D", onlyOver: ["B", "H"]); g.paint(x, 41, "D", onlyOver: ["B", "H"]) }
        }
        if look.cream { g.paintEllipse(26, 33.4, 2.8, 1.6, "L", onlyOver: Self.coat) }
        for y in 34...39 { g.paint(19, y, "R", onlyOver: ["B", "H", "L", "D"]) }           // collar
        g.stamp(["K..K", ".KK."], at: 21, 36)                                             // happy eyes, upside down
        g.stamp(["K..K", ".KK."], at: 27, 36)
        g[25, 34] = "N"; g[26, 34] = "N"
        g[24, 33] = "K"; g[25, 32] = "K"; g[26, 32] = "K"; g[27, 33] = "K"
        g[21, 34] = "C"; g[30, 34] = "C"
        return g
    }

    private func held(swing: Int, scared: Bool, happy: Bool = false) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let s = Double(swing) * 0.6, ch = look.chub
        g.stroke([(14.5, 37), (14 - s, 42.6)], radius: 1.4, "B")        // dangling legs
        g.stroke([(21.5, 37), (22 - s, 42.6)], radius: 1.4, "B")
        g.stroke([(23, 37), (25.5 - s, 40), (26.5 - s, 43)], radius: 1.1, "B") // tail
        g.ellipse(18, 33, 6.8 * ch, 7, "B")
        head(&g, 18, 21.5, 11.5, 9)
        g.triangle((7.4, 17), (8.4, 6.4), (15, 13), "B")
        g.triangle((28.6, 17), (27.6, 6.4), (21, 13), "B")
        g.outline(Self.fur)
        g.triangle((9.6, 15), (9.8, 9.4), (13.4, 13), "I")
        g.triangle((26.4, 15), (26.2, 9.4), (22.6, 13), "I")
        for (x, y) in [(10, 16), (11, 15), (12, 14), (13, 14)] { g.paint(x, y, "H", onlyOver: ["B"]) }
        if look.stripes { stripesFront(&g, dy: -1) }
        if look.cream {
            g.paintEllipse(18, 35, 3.8 * ch, 4.5, "L", onlyOver: Self.coat)
            g.paintEllipse(18, 26.2, 3.6, 2.1, "L", onlyOver: Self.coat.union(["D"]))
        }
        eye(&g, x: 11, y: 19, scared ? .wide : (happy ? .happy : .open))
        eye(&g, x: 20, y: 19, scared ? .wide : (happy ? .happy : .open))
        g[10, 25] = "C"; g[11, 25] = "C"; g[24, 25] = "C"; g[25, 25] = "C"
        g[17, 25] = "N"; g[18, 25] = "N"
        mouth(&g, cx: 17, y: 26, scared ? .o : .smile)
        for x in 9...26 { g.paint(x, 31, "R", onlyOver: ["B", "H", "D", "L"]) }
        g.stamp(["GG", "gg"], at: 17, 32)
        return g
    }

    // MARK: Side views (facing right)

    private enum SideEyes { case open, happy, closed, wide }
    private typealias Leg = (top: (Double, Double), foot: (Double, Double))

    /// One profile drawing used by walking, running, crouching, swatting and standing.
    /// Head features are placed relative to the head centre.
    private func side(farLegs: [Leg], nearLegs: [Leg], body: (x: Double, y: Double, rx: Double, ry: Double),
                      rump: (x: Double, y: Double, r: Double)? = nil,
                      tail: [(Double, Double)], headAt hc: (Double, Double),
                      eyes: SideEyes, mouthOpen: Bool = false, earsBack: Bool = false,
                      teeth: Bool = false, tailRadius: Double = 1.25) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let ch = look.chub
        for l in farLegs { g.stroke([l.top, l.foot], radius: 1.15, "D") }
        g.stroke(tail, radius: tailRadius * (ch > 1 ? 1.15 : 1), "B")
        g.ellipse(body.x, body.y, body.rx * ch, body.ry * (1 + (ch - 1) * 0.8), "B")
        if let r = rump { g.ellipse(r.x, r.y, r.r * ch, r.r, "B") }
        for l in nearLegs { g.stroke([l.top, l.foot], radius: 1.2, "B") }
        let (hx, hy) = hc
        let ox = Int((hx - 25.5).rounded()), oy = Int((hy - 26).rounded())
        for y in 30...34 { g.paint(19 + ox, y + oy, "R", onlyOver: ["B"]); g.paint(20 + ox, y + oy, "R", onlyOver: ["B"]) }
        head(&g, hx, hy, 8.6, 7.4)
        let eb = earsBack ? 2.0 : 0
        g.triangle((hx - 6.9, hy - 3), (hx - 5.7 - eb, hy - 11.4 + eb), (hx - 0.7, hy - 6.4), "B")
        g.triangle((hx + 0.7, hy - 6.6), (hx + 5.1 - eb, hy - 11.4 + eb), (hx + 7.1, hy - 3), "B")
        g.outline(Self.fur)
        g.triangle((hx - 5.1, hy - 4.8), (hx - 4.7 - eb, hy - 9 + eb), (hx - 1.9, hy - 6.2), "I")
        g.triangle((hx + 2.3, hy - 6.2), (hx + 4.7 - eb, hy - 9 + eb), (hx + 5.7, hy - 4.6), "I")
        for (x, y) in [(20, 22), (21, 21), (22, 21)] { g.paint(x + ox, y + oy, "H", onlyOver: ["B"]) }
        let top = Int(body.y - body.ry * (1 + (ch - 1) * 0.8)) + 1
        for x in Int(body.x - 6)...Int(body.x - 3) { g.paint(x, top, "H", onlyOver: ["B"]) }
        if look.stripes {
            for x in [Int(body.x) - 6, Int(body.x) - 3, Int(body.x)] {
                for y in (top + 1)...(top + 3) { g.paint(x, y, "D", onlyOver: ["B", "H"]) }
            }
            for x in 25...27 { g.paint(x + ox, 21 + oy, "D", onlyOver: ["B", "H"]) }
        }
        if look.cream {
            g.paintEllipse(31.5 + Double(ox), 29.4 + Double(oy), 2.6, 1.8, "L", onlyOver: Self.coat.union(["D"]))
            g.paintEllipse(body.x + body.rx * ch - 3, body.y + 1.5, 2.6, 2.6, "L", onlyOver: Self.coat.union(["D"]))
        }
        let ey = 23 + oy
        for exBase in [21, 27] {
            let ex = exBase + ox
            switch eyes {
            case .open: g.stamp([".KKK", "KWWK", "KWPK", "KePK", ".KK."], at: ex, ey)
            case .wide: g.stamp([".KKK", "KWEK", "KEPK", "KeeK", ".KK."], at: ex, ey)
            case .happy: g.stamp([".KK.", "K..K"], at: ex, ey + 1)
            case .closed: g.stamp(["K..K", ".KK."], at: ex, ey + 2)
            }
        }
        g[32 + ox, 28 + oy] = "N"; g[33 + ox, 28 + oy] = "N"
        if mouthOpen {
            g.stamp(["KK", "MK", "KK"], at: 31 + ox, 29 + oy)
            if teeth { g[32 + ox, 30 + oy] = "W" }
        } else {
            g[31 + ox, 30 + oy] = "K"; g[32 + ox, 30 + oy] = "K"
        }
        g[20 + ox, 28 + oy] = "C"; g[21 + ox, 28 + oy] = "C"; g[30 + ox, 29 + oy] = "C"
        g.stamp(["GG", "gg"], at: 19 + ox, 34 + oy)
        return g
    }

    private func walking(_ f: Int) -> PixelGrid {
        let bob = (f % 2 == 1) ? -1.0 : 0.0
        let a = [-1.6, 0, 1.6, 0][f], b = -a
        let sway = [0.0, 0.8, 0, -0.8][f]
        return side(
            farLegs: [((10, 36 + bob), (10 + b, 42.4)), ((21, 36 + bob), (21 + a, 42.4))],
            nearLegs: [((8, 36 + bob), (8 + a, 42.4)), ((19, 36 + bob), (19 + b, 42.4))],
            body: (15, 33.5 + bob, 9.5, 5),
            tail: [(6.5, 32 + bob), (3.6, 28 + bob), (3.4, 23.5 + bob), (5 + sway, 20.5 + bob)],
            headAt: (25.5, 26 + bob), eyes: .open)
    }

    /// A happy gallop: legs stretched out, then gathered under.
    private func running(_ f: Int) -> PixelGrid {
        switch f {
        case 0:   // stretched
            return side(
                farLegs: [((9, 34), (3, 39.5)), ((21, 34), (28, 39))],
                nearLegs: [((7.5, 34.5), (1.5, 40.5)), ((19.5, 35), (27, 41))],
                body: (15, 32, 10.5, 4.4),
                tail: [(6, 30.5), (2.5, 29), (0.8, 26.5)],
                headAt: (26, 25.5), eyes: .happy, earsBack: true)
        case 2:   // gathered
            return side(
                farLegs: [((10, 35.5), (14, 42.4)), ((20, 35.5), (17, 42.4))],
                nearLegs: [((8.5, 36), (12.5, 42.4)), ((18.5, 36), (15.5, 42.4))],
                body: (14.5, 34, 9, 5),
                rump: (9, 32.5, 4.5),
                tail: [(5.5, 31), (2.5, 28), (1.5, 25)],
                headAt: (25, 27.5), eyes: .happy, earsBack: true)
        default:  // passing
            return side(
                farLegs: [((10, 35), (8, 42.4)), ((21, 35), (23, 42.2))],
                nearLegs: [((8, 35.5), (6, 42.4)), ((19, 35.5), (21, 42.4))],
                body: (15, 33, 10, 4.7),
                tail: [(6, 31), (2.5, 29.5), (1, 27)],
                headAt: (25.8, 26.5), eyes: .happy, earsBack: true)
        }
    }

    /// Front down, bottom up, tail high: a big contented stretch (and a yawn).
    private func stretching(yawn: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let ch = look.chub
        g.stroke([(10, 33), (8.5, 42.4)], radius: 1.15, "D")
        g.stroke([(23, 40.5), (32, 42.4)], radius: 1.1, "D")
        g.stroke([(8.5, 30), (5.5, 24), (6.5, 18.5), (yawn ? 9.5 : 8.5, 16)], radius: 1.25, "B")
        g.stroke([(11, 31.5), (17, 35), (22, 38.6)], radius: 4.2 * ch, "B")
        g.stroke([(12, 33), (12.5, 42.4)], radius: 1.2, "B")
        g.stroke([(22, 41), (33.5, 42.6)], radius: 1.2, "B")
        head(&g, 27.5, 35.2, 7.6, 6.4)
        g.triangle((21.4, 33.6), (21.2, 26.4), (26.4, 29.8), "B")
        g.triangle((28.6, 29.4), (32.6, 26.4), (34.2, 33), "B")
        g.outline(Self.fur)
        g.triangle((22.6, 32), (22.6, 28.6), (25.2, 30.4), "I")
        g.triangle((29.8, 30.4), (32.2, 28.4), (33, 31.8), "I")
        for (x, y) in [(9, 28), (10, 28), (11, 28), (12, 29)] { g.paint(x, y, "H", onlyOver: ["B"]) }
        if look.stripes { for x in [11, 14, 17] { for y in 30...33 { g.paint(x, y + (x - 11) / 3, "D", onlyOver: ["B", "H"]) } } }
        if look.cream { g.paintEllipse(32.5, 37.6, 2.4, 1.7, "L", onlyOver: Self.coat.union(["D"])) }
        g.stamp([".KK.", "K..K"], at: 23, 33)   // content closed eyes
        g.stamp([".KK.", "K..K"], at: 28, 33)
        g[33, 36] = "N"; g[34, 36] = "N"
        if yawn { g.stamp(["KK", "MK", "TK", "KK"], at: 32, 37) } else { g[32, 38] = "K"; g[33, 38] = "K" }
        g[22, 36] = "C"; g[30, 37] = "C"
        return g
    }

    /// Low, focused hunting crouch; `swat` 1–2 lifts a front paw at the toy.
    private func crouching(wiggle: Bool, swat: Int) -> PixelGrid {
        let w = wiggle ? -1.0 : 0
        let near: Leg = swat == 0 ? ((20, 38), (23.5, 42.4))
            : (swat == 1 ? ((20, 37), (27, 35)) : ((20, 37), (31.5, 39.5)))
        return side(
            farLegs: [((10, 38), (7.5, 42.4)), ((21, 38.5), (25, 42.4))],
            nearLegs: [((8, 38), (5.5, 42.4)), near],
            body: (14, 37.2, 9.5, 4.2),
            rump: (8.5, 35.5 + w, 4.2),
            tail: [(5, 36 + w), (1.8, 34.5 + w * 2), (1.2, 31.5 + w * 3)],
            headAt: (25.5, 32), eyes: .wide)
    }

    /// Leaning in with the head stretched forward: open (tiny tooth showing), then chomp.
    private func nibbling(chomp: Bool) -> PixelGrid {
        side(
            farLegs: [((10, 36), (10, 42.4)), ((21, 36), (22.5, 42.4))],
            nearLegs: [((8, 36), (8, 42.4)), ((19, 36), (20.5, 42.4))],
            body: (15.5, 33.5, 9.5, 5),
            tail: [(6.5, 32), (3.6, 28), (3.6, 23), (chomp ? 6.5 : 5.5, 20)],
            headAt: (27, chomp ? 24.5 : 24), eyes: .happy, mouthOpen: !chomp, teeth: true)
    }

    /// Surprised: eyes wide, ears flat, back up, tail puffed like a bottle brush.
    /// Up on the back legs, both front paws on the window: getting ready, then a big push.
    private func pushing(_ effort: Bool) -> PixelGrid {
        let d = effort ? 1.5 : 0
        return side(
            farLegs: [((18 + d, 30), (33.4, 27)), ((11, 38), (effort ? 9 : 13, 42.4))],
            nearLegs: [((17 + d, 32), (33.6, 32)), ((9, 38), (effort ? 4.5 : 8, 42.4))],
            body: (13.5 + d, 32, 6.2, 7.2),
            rump: (10 + d * 0.5, 36.6, 4.8),
            tail: effort ? [(6, 38), (2.5, 35), (2.4, 30)] : [(6, 38), (2.6, 37), (1.6, 33.5)],
            headAt: (20.5 + d, 20 + d * 0.5), eyes: effort ? .closed : .happy, earsBack: effort)
    }

    private func startled(_ alt: Bool) -> PixelGrid {
        side(
            farLegs: [((10, 34), (9, 42.4)), ((21, 34), (22, 42.4))],
            nearLegs: [((8, 34.5), (7, 42.4)), ((19, 34.5), (20, 42.4))],
            body: (15, 31.5, 9.5, 5.2),
            rump: (10, 30, 4.6),
            tail: [(6.5, 30), (4, 24), (alt ? 5.2 : 4.4, 18.5), (6, 15)],
            headAt: (25.5, 25.5), eyes: .wide, mouthOpen: true, earsBack: true, tailRadius: 2.1)
    }

    /// Standing in profile, happy: used for greetings and nose boops.
    private func standing(tailUp: Bool) -> PixelGrid {
        side(
            farLegs: [((10, 36), (10, 42.4)), ((21, 36), (21, 42.4))],
            nearLegs: [((8, 36), (8, 42.4)), ((19, 36), (19, 42.4))],
            body: (15, 33.5, 9.5, 5),
            tail: tailUp ? [(6.5, 32), (3.8, 27.5), (4, 22.5), (6.5, 19.5)]
                         : [(6.5, 32), (3.6, 28), (3.4, 23.5), (5, 20.5)],
            headAt: (25.5, 26), eyes: .happy)
    }

    private func sleeping(breathIn: Bool) -> PixelGrid {
        var g = PixelGrid(w: canvasSize.w, h: canvasSize.h)
        let ry = breathIn ? 6.0 : 5.5, ch = look.chub
        g.ellipse(16, 43.5 - ry * (1 + (ch - 1) * 0.6), 11.5 * ch, ry * (1 + (ch - 1) * 0.6) + 0.5, "B", clipBottom: 43)
        g.stroke([(5.5 - (ch - 1) * 10, 40), (8, 42.8), (15, 43.2), (21, 42.6)], radius: 1.2, "B")
        head(&g, 26, 37, 7.2, 5.8)
        g.triangle((19.8, 34.6), (21, 28.4), (25, 32.4), "B")
        g.triangle((27, 32.2), (30.8, 28.4), (32.2, 34.6), "B")
        g.outline(Self.fur)
        g.triangle((21.4, 33.2), (21.8, 30.4), (23.8, 32.2), "I")
        let top = Int(43.5 - 2 * ry * (1 + (ch - 1) * 0.6)) + 1
        for x in 9...13 { g.paint(x, top + 1, "H", onlyOver: ["B"]) }
        if look.stripes {
            for x in [8, 12, 16] { for y in (top + 2)...(top + 5) { g.paint(x, y, "D", onlyOver: ["B", "H"]) } }
            for x in 25...27 { g.paint(x, 32, "D", onlyOver: ["B", "H"]) }
        }
        if look.cream { g.paintEllipse(27, 40.4, 2.8, 1.6, "L", onlyOver: Self.coat.union(["D"])) }
        g.stamp(["K.K", ".K."], at: 23, 37)     // closed eyes (‿ ‿)
        g.stamp(["K.K", ".K."], at: 28, 37)
        g[26, 39] = "N"; g[27, 39] = "N"
        g[22, 39] = "C"; g[31, 39] = "C"
        return g
    }

    // MARK: Tabby stripes (front)

    private func stripesFront(_ g: inout PixelGrid, dy: Int = 0) {
        for (x, y) in [(16, 14), (16, 15), (18, 13), (18, 14), (18, 15), (20, 14), (20, 15),
                       (8, 22), (9, 22), (8, 24), (27, 22), (28, 22), (28, 24)] {
            g.paint(x, y + dy, "D", onlyOver: ["B", "H"])
        }
        for (x, y) in [(9, 36), (10, 36), (26, 36), (27, 36), (9, 39), (10, 39), (26, 39), (27, 39)] {
            g.paint(x, y + dy, "D", onlyOver: ["B", "H"])
        }
    }
}

// MARK: - Toys

/// A ball of yarn, 9 × 9 pixels, with 4 rolling frames.
enum YarnBall {
    static let size = 9
    static let palette: [Character: UInt32] = ["K": 0x3a1020, "r": 0xe0567a, "q": 0xa83258, "w": 0xff9cb5]

    static let frames: [CGImage] = (0..<4).map { f in
        var g = PixelGrid(w: size, h: size)
        g.ellipse(4.5, 4.5, 3.6, 3.6, "r")
        let a = Double(f) * .pi / 4
        for y in 0..<size { for x in 0..<size where g[x, y] == "r" {
            let u = (Double(x) - 4) * cos(a) + (Double(y) - 4) * sin(a)
            if abs(u.truncatingRemainder(dividingBy: 3)) < 0.7 { g[x, y] = "q" }
        }}
        g.outline(["r", "q"])
        g[3, 2] = "w"; g[2, 3] = "w"
        return g.image(palette)
    }
}

extension PixelGrid {
    /// Mirror left↔right (side views face right; facing left uses this).
    func flipped() -> PixelGrid {
        var out = self
        for y in 0..<h { for x in 0..<w { out[x, y] = self[w - 1 - x, y] } }
        return out
    }
}
