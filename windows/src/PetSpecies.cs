using System;
using System.Collections.Generic;
using System.Linq;

namespace SnowyCat
{
    /// What a pet can be doing. Each species draws every action it supports.
    internal enum PetAction
    {
        Sit, Purr, Meow, Walk, Run, Sleep, Held, Fall,
        Stretch, Crouch, Swat, Stand,
        Bow, Sploot, Roll,            // dog moves
        Nibble, Startle,              // playful nibbles (and the surprised reaction)
        Honey, Wave, LookUp,          // bear: honey pot, waving, catching snowflakes
        Hug, Offer,                   // bear: hugging a friend, holding out the honey pot
        Knead, Nuzzle, Belly,         // while stroked: making biscuits, leaning into your hand, tummy up
        Glass,                        // up on the back legs, front paws pressed against the screen
        Push,                         // up on the back legs, leaning into a window's edge
    }

    internal static class PetActionExt
    {
        /// Drawn in profile (and mirrored when facing left).
        public static bool IsSideView(this PetAction a) =>
            a == PetAction.Walk || a == PetAction.Run || a == PetAction.Sleep || a == PetAction.Stretch ||
            a == PetAction.Crouch || a == PetAction.Swat || a == PetAction.Stand || a == PetAction.Bow ||
            a == PetAction.Sploot || a == PetAction.Roll || a == PetAction.Nibble || a == PetAction.Startle ||
            a == PetAction.Hug || a == PetAction.Offer || a == PetAction.Belly || a == PetAction.Push;
    }

    /// Small per-frame tweaks layered on top of an animation.
    internal struct PetMods
    {
        public bool Blink, EarTwitch;
    }

    internal struct PetAnimation
    {
        public int Frames;
        public double Fps;
        public PetAnimation(int frames, double fps) { Frames = frames; Fps = fps; }
    }

    internal enum VoiceKind { Cat, Dog, Bear }

    /// Sound settings for a species' synthesised voice.
    internal sealed class PetVoice
    {
        public double MeowPitch;     // Hz at the start of a meow (dogs: of a bark)
        public double MeowLength;    // seconds
        public double PurrRate;      // pulses per second (dogs: pants per second)
        public VoiceKind Kind = VoiceKind.Cat;
    }

    /// A species = pixel art + palette + animation table + voice + personality.
    internal interface IPetSpecies
    {
        string Id { get; }
        string Name { get; }
        string Pronoun { get; }
        int CanvasW { get; }
        int CanvasH { get; }
        /// Size relative to the others (1 = standard).
        double SizeFactor { get; }
        /// Column of the nose in side views facing right (lines up nose boops and toys).
        int NoseColumn { get; }
        /// Column the front paws reach when pushing a window.
        int PushColumn { get; }
        uint[] Palette { get; }
        Dictionary<PetAction, PetAnimation> Animations { get; }
        /// Things this pet likes to do on its own, beyond sitting, walking and napping.
        HashSet<PetAction> Tricks { get; }
        /// What this pet does while you stroke it; the controller switches between them.
        PetAction[] Petting { get; }
        double WalkSpeed { get; }        // points per second
        PetVoice Voice { get; }
        /// Side views are drawn facing right; the controller mirrors them.
        PixelGrid Draw(PetAction action, int frame, PetMods mods);
    }

    // Cats

    /// Colours and markings for a cat. Both cats share one drawing.
    internal sealed class CatLook
    {
        public Dictionary<char, uint> Palette;
        public bool Stripes;
        public bool Cream;            // cream chest and muzzle
        public double Chub = 1.0;     // body width (1 = slim)
    }

    internal sealed class Cat : IPetSpecies
    {
        public string Id { get; private set; }
        public string Name { get; private set; }
        public string Pronoun { get; private set; }
        public CatLook Look { get; private set; }
        public PetVoice Voice { get; private set; }
        public double SizeFactor { get; private set; }
        public HashSet<PetAction> Tricks { get; private set; }
        public double WalkSpeed { get; private set; }
        public PetAction[] Petting { get; } = { PetAction.Purr, PetAction.Knead, PetAction.Nuzzle, PetAction.Belly };
        public int CanvasW => 36;
        public int CanvasH => 44;
        public int NoseColumn => 34;
        public int PushColumn => 35;
        public uint[] Palette { get; private set; }

        /// Mochi: a slim black cat with warm brown eyes and a red collar. Stretches, gets the zoomies.
        public static readonly Cat Mochi = new Cat
        {
            Id = "mochi", Name = "Mochi", Pronoun = "she",
            Look = new CatLook
            {
                Palette = new Dictionary<char, uint>
                {
                    ['K'] = 0x15121d,
                    ['B'] = 0x2e2b3b, ['H'] = 0x4b4763, ['D'] = 0x211f2b, ['I'] = 0xf093b0,
                    ['E'] = 0xc98a3e, ['e'] = 0x8a5523, ['P'] = 0x0d0b12, ['W'] = 0xffffff,
                    ['C'] = 0xd8668a, ['N'] = 0xf7a1bc, ['M'] = 0x7a1f33, ['T'] = 0xf28ca8,
                    ['R'] = 0xe0404c, ['G'] = 0xffd35a, ['g'] = 0xc99a2e,
                    ['L'] = 0x4b4763,
                    ['h'] = 0xff6f9f, ['z'] = 0xe8f0ff,
                },
            },
            Voice = new PetVoice { MeowPitch = 720, MeowLength = 0.42, PurrRate = 24 },
            SizeFactor = 1, Tricks = new HashSet<PetAction> { PetAction.Stretch, PetAction.Run, PetAction.Glass }, WalkSpeed = 46,
        }.Init();

        /// Waffles: a bigger, rounder brown tabby with green eyes and a blue collar. Loves his yarn ball.
        public static readonly Cat Waffles = new Cat
        {
            Id = "waffles", Name = "Waffles", Pronoun = "he",
            Look = new CatLook
            {
                Palette = new Dictionary<char, uint>
                {
                    ['K'] = 0x2b170b,
                    ['B'] = 0x9a6438, ['H'] = 0xc08a58, ['D'] = 0x6a3f22, ['I'] = 0xf2a0b4,
                    ['E'] = 0x8fd45a, ['e'] = 0x4f9a35, ['P'] = 0x140a04, ['W'] = 0xffffff,
                    ['C'] = 0xe2788a, ['N'] = 0xf2a0b4, ['M'] = 0x6e2418, ['T'] = 0xf28ca8,
                    ['R'] = 0x3f7fe0, ['G'] = 0xffd35a, ['g'] = 0xc99a2e,
                    ['L'] = 0xf0d8b0,
                    ['h'] = 0xff6f9f, ['z'] = 0xe8f0ff,
                },
                Stripes = true, Cream = true, Chub = 1.16,
            },
            Voice = new PetVoice { MeowPitch = 540, MeowLength = 0.5, PurrRate = 22 },
            SizeFactor = 1.18, Tricks = new HashSet<PetAction> { PetAction.Crouch, PetAction.Glass }, WalkSpeed = 38,
        }.Init();

        private Cat Init()
        {
            Palette = PixelGrid.MakePalette(Look.Palette);
            return this;
        }

        public Dictionary<PetAction, PetAnimation> Animations { get; } = new Dictionary<PetAction, PetAnimation>
        {
            [PetAction.Sit] = new PetAnimation(6, 3.5),
            [PetAction.Purr] = new PetAnimation(4, 2),
            [PetAction.Meow] = new PetAnimation(1, 1),
            [PetAction.Walk] = new PetAnimation(4, 8),
            [PetAction.Run] = new PetAnimation(4, 12),
            [PetAction.Sleep] = new PetAnimation(2, 0.6),
            [PetAction.Held] = new PetAnimation(2, 3),
            [PetAction.Fall] = new PetAnimation(1, 1),
            [PetAction.Stretch] = new PetAnimation(2, 0.8),
            [PetAction.Crouch] = new PetAnimation(2, 5),
            [PetAction.Swat] = new PetAnimation(2, 8),
            [PetAction.Stand] = new PetAnimation(2, 1.2),
            [PetAction.Nibble] = new PetAnimation(2, 5),
            [PetAction.Startle] = new PetAnimation(2, 6),
            [PetAction.Knead] = new PetAnimation(2, 2.4),
            [PetAction.Nuzzle] = new PetAnimation(4, 2.5),
            [PetAction.Belly] = new PetAnimation(2, 2.2),
            [PetAction.Glass] = new PetAnimation(4, 1.8),
            [PetAction.Push] = new PetAnimation(2, 2),
        };

        private const string Fur = "BHDI";
        private const string Coat = "BH";

        public PixelGrid Draw(PetAction action, int f, PetMods mods)
        {
            switch (action)
            {
                case PetAction.Sit:
                    return Sitting(new[] { 0, 1, 2, 3, 2, 1 }[f % 6], mods.Blink ? Eyes.Closed : Eyes.Open, Mouth.Smile, mods.EarTwitch);
                case PetAction.Purr:
                    return Sitting(new[] { 0, 1, 0, 3 }[f % 4], Eyes.Happy, Mouth.Smile, false, blushMore: true);
                case PetAction.Meow: return Sitting(2, Eyes.Happy, Mouth.Open, false);
                case PetAction.Walk: return Walking(f % 4);
                case PetAction.Run: return Running(f % 4);
                case PetAction.Sleep: return Sleeping(f % 2 == 1);
                case PetAction.Held: return Held(f % 2, false);
                case PetAction.Fall: return Held(0, true);
                case PetAction.Stretch: return Stretching(f % 2 == 1);
                case PetAction.Crouch: return Crouching(f % 2 == 1, 0);
                case PetAction.Swat: return Crouching(false, 1 + f % 2);
                case PetAction.Stand: return Standing(f % 2 == 1);
                case PetAction.Bow: return Crouching(f % 2 == 1, 0);
                case PetAction.Sploot: return Sleeping(f % 2 == 1);
                case PetAction.Roll: return Sitting(1, Eyes.Happy, Mouth.Smile, false);
                case PetAction.Nibble: return Nibbling(f % 2 == 1);
                case PetAction.Startle: return Startled(f % 2 == 1);
                case PetAction.Wave:
                case PetAction.Hug: return Standing(f % 2 == 1);
                case PetAction.Honey:
                case PetAction.Offer: return Nibbling(f % 2 == 1);
                case PetAction.LookUp: return Sitting(2, Eyes.Happy, Mouth.Open, false);
                case PetAction.Knead: return Kneading(f % 2 == 1);
                case PetAction.Nuzzle:
                    return Sitting(new[] { 0, 1, 2, 1 }[f % 4], Eyes.Happy, Mouth.Smile, false, blushMore: true)
                        .Leaning(new[] { -1, 0, 1, 0 }[f % 4], 10, 30);
                case PetAction.Belly: return BellyUp(f % 2 == 1);
                case PetAction.Push: return Pushing(f % 2 == 1);
                case PetAction.Glass:      // peeking out at you, patting the screen
                {
                    var g = Held(0, false, happy: f % 4 == 3);
                    double l = f % 4 == 1 ? 2.5 : 0, r = f % 4 == 2 ? 2.5 : 0;
                    g.ScreenPaw((6.5, 30.5 - l), (12, 34.5), 'B', 'B', 'I');
                    g.ScreenPaw((29.5, 30.5 - r), (24, 34.5), 'B', 'B', 'I');
                    return g;
                }
            }
            return Sitting(0, Eyes.Open, Mouth.Smile, false);
        }

        // Faces

        private enum Eyes { Open, Closed, Happy, Wide }
        private enum Mouth { Smile, Open, O }

        private static void Eye(PixelGrid g, int x, int y, Eyes kind)
        {
            switch (kind)
            {
                case Eyes.Open:
                    g.Stamp(new[] { ".KKK.", "KWWEK", "KWPEK", "KePeK", ".KKK." }, x, y); break;
                case Eyes.Wide:
                    g.Stamp(new[] { ".KKK.", "KWEEK", "KEPEK", "KeeeK", ".KKK." }, x, y); break;
                case Eyes.Closed:
                    g.Stamp(new[] { "K...K", ".KKK." }, x, y + 2); break;
                case Eyes.Happy:
                    g.Stamp(new[] { ".KKK.", "K...K" }, x, y + 1); break;
            }
        }

        private static void DrawMouth(PixelGrid g, int cx, int y, Mouth kind)
        {
            switch (kind)
            {
                case Mouth.Smile:
                    g[cx - 1, y] = 'K'; g[cx, y + 1] = 'K'; g[cx + 1, y + 1] = 'K'; g[cx + 2, y] = 'K'; break;
                case Mouth.Open:
                    g.Stamp(new[] { "K..K", "KMMK", ".TT.", ".KK." }, cx - 1, y);
                    g[cx - 1, y + 2] = 'K'; g[cx + 2, y + 2] = 'K'; break;
                case Mouth.O:
                    g.Stamp(new[] { ".KK.", "KMMK", ".KK." }, cx - 1, y); break;
            }
        }

        /// A head with its own outline, so it reads clearly in front of the body.
        private static void Head(PixelGrid g, double cx, double cy, double rx, double ry)
        {
            g.Ellipse(cx, cy, rx + 1, ry + 1, 'K');
            g.Ellipse(cx, cy, rx, ry, 'B');
        }

        // Front views

        private static List<(double, double)> TailPoints(int phase)
        {
            var pts = new List<(double, double)> { (23.5, 41), (27.5, 40.6), (30.2, 38.3), (31.3, 35) };
            var tips = new[]
            {
                new[] { (31.4, 31.5), (30.2, 28.8) },
                new[] { (32.2, 31.5), (32.0, 28.4) },
                new[] { (32.6, 31.8), (33.6, 29.2) },
                new[] { (31.8, 31.4), (30.9, 28.2) },
            };
            pts.AddRange(tips[phase % 4]);
            return pts;
        }

        private PixelGrid Sitting(int tail, Eyes eyes, Mouth m, bool ear, bool blushMore = false)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double ch = Look.Chub;
            g.Ellipse(18, 35.5 - (ch - 1) * 4, 8.2 * ch, 8 + (ch - 1) * 4, 'B', clipBottom: 42);
            g.Stroke(TailPoints(tail), 1.3 * ch, 'B');
            g.Ellipse(14.6 - (ch - 1) * 6, 42.2, 3, 1.6, 'B'); g.Ellipse(21.4 + (ch - 1) * 6, 42.2, 3, 1.6, 'B');
            Head(g, 18, 22.5, 11.5, 9);
            g.Triangle((7.4, 18), (9, ear ? 8.5 : 7.4), (15, 14), 'B');
            g.Triangle((28.6, 18), (27, 7.4), (21, 14), 'B');
            g.Outline(Fur);
            g.Triangle((9.6, 16), (10.2, ear ? 11.4 : 10.4), (13.4, 14), 'I');
            g.Triangle((26.4, 16), (25.8, 10.4), (22.6, 14), 'I');
            foreach (var (x, y) in new[] { (10, 17), (11, 16), (12, 15), (13, 15) }) g.Paint(x, y, 'H', "B");
            int bodyLeft = (int)(18 - 8.2 * ch) + 1;
            for (int y = 33; y <= 36; y++) g.Paint(bodyLeft, y, 'H', "B");
            for (int y = 39; y <= 42; y++) { g.Paint(17, y, 'D', "B"); g.Paint(18, y, 'D', "B"); }
            if (Look.Stripes) StripesFront(g);
            if (Look.Cream)
            {
                g.PaintEllipse(18, 37.5, 4.2 * ch, 4.6, 'L', Coat);
                g.PaintEllipse(18, 27.2, 3.6, 2.1, 'L', Coat + "D");
            }
            Eye(g, 11, 20, eyes);
            Eye(g, 20, 20, eyes);
            foreach (int x in blushMore ? new[] { 9, 10, 11 } : new[] { 10, 11 }) g[x, 26] = 'C';
            foreach (int x in blushMore ? new[] { 24, 25, 26 } : new[] { 24, 25 }) g[x, 26] = 'C';
            g[17, 26] = 'N'; g[18, 26] = 'N';
            DrawMouth(g, 17, 27, m);
            for (int x = 8; x <= 27; x++) g.Paint(x, 32, 'R', "BHDL");
            g.Stamp(new[] { "GG", "gg" }, 17, 33);
            return g;
        }

        /// Making biscuits: the front paws press down one after the other.
        private PixelGrid Kneading(bool alt)
        {
            var g = Sitting(alt ? 1 : 0, Eyes.Happy, Mouth.Smile, false, blushMore: true);
            foreach (var (x, up) in new[] { (13.5, alt), (22.5, !alt) })
            {
                double y = up ? 36 : 40;
                g.Stroke((x, y - 1.5), (x, y), 3.3, 'K');
                g.Stroke((x, y - 1.5), (x, y), 2.3, 'B');
                g[(int)x - 1, (int)y + 1] = 'K'; g[(int)x + 1, (int)y + 1] = 'K';       // toes
                g[(int)x - 1, (int)y - 3] = 'H';
            }
            return g;
        }

        /// Flopped over with the tummy up and the paws in the air (facing right).
        private PixelGrid BellyUp(bool alt)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double w = alt ? 1 : 0, ch = Look.Chub;
            g.Stroke(new[] { (6.0, 41.0), (3.0, 40.0), (1.8, alt ? 35.5 : 36.5) }, 1.2 * ch, 'B');      // tail
            g.Ellipse(14.5, 38.4, 10.5, 4.6 * ch, 'B', clipBottom: 42);
            var paws = new[] { (7.0, 30.0), (11.0, 29.0), (17.0, 28.6), (21.0, 29.6) };
            foreach (var (x, top) in paws)
                g.Stroke((x, 36), (x + (x < 14 ? w : -w), top + (alt ? 0.8 : 0)), 1.3, 'B');
            g.Triangle((28, 31.6), (34.8, 28.6), (32, 36.4), 'B');                              // ears
            g.Triangle((31.6, 36.4), (35, 42.8), (27, 42), 'B');
            Head(g, 26, 36.4, 6.6, 5.6);
            g.Outline(Fur);
            g.Triangle((31.6, 32), (33.8, 30.2), (32.8, 34), 'I');
            g.Triangle((32.6, 38), (33.8, 41.4), (30.6, 41.4), 'I');
            g.PaintEllipse(14.5, 36.6, 7.6, 2.6 * ch, 'L', Coat);                               // tummy
            foreach (var (x, top) in paws)
                g.Paint((int)(x + (x < 14 ? w : -w)), (int)(top + (alt ? 0.8 : 0)), 'I', Coat);  // paw pads
            if (Look.Stripes)
            {
                foreach (int x in new[] { 8, 12, 16, 25, 27 })
                    for (int y = 40; y <= 41; y++) g.Paint(x, y, 'D', "BH");
            }
            if (Look.Cream) g.PaintEllipse(26, 33.4, 2.8, 1.6, 'L', Coat);
            for (int y = 34; y <= 39; y++) g.Paint(19, y, 'R', "BHLD");                         // collar
            g.Stamp(new[] { "K..K", ".KK." }, 21, 36);                                          // happy eyes, upside down
            g.Stamp(new[] { "K..K", ".KK." }, 27, 36);
            g[25, 34] = 'N'; g[26, 34] = 'N';
            g[24, 33] = 'K'; g[25, 32] = 'K'; g[26, 32] = 'K'; g[27, 33] = 'K';
            g[21, 34] = 'C'; g[30, 34] = 'C';
            return g;
        }

        private PixelGrid Held(int swing, bool scared, bool happy = false)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double s = swing * 0.6, ch = Look.Chub;
            g.Stroke((14.5, 37), (14 - s, 42.6), 1.4, 'B');
            g.Stroke((21.5, 37), (22 - s, 42.6), 1.4, 'B');
            g.Stroke(new[] { (23.0, 37.0), (25.5 - s, 40.0), (26.5 - s, 43.0) }, 1.1, 'B');
            g.Ellipse(18, 33, 6.8 * ch, 7, 'B');
            Head(g, 18, 21.5, 11.5, 9);
            g.Triangle((7.4, 17), (8.4, 6.4), (15, 13), 'B');
            g.Triangle((28.6, 17), (27.6, 6.4), (21, 13), 'B');
            g.Outline(Fur);
            g.Triangle((9.6, 15), (9.8, 9.4), (13.4, 13), 'I');
            g.Triangle((26.4, 15), (26.2, 9.4), (22.6, 13), 'I');
            foreach (var (x, y) in new[] { (10, 16), (11, 15), (12, 14), (13, 14) }) g.Paint(x, y, 'H', "B");
            if (Look.Stripes) StripesFront(g, -1);
            if (Look.Cream)
            {
                g.PaintEllipse(18, 35, 3.8 * ch, 4.5, 'L', Coat);
                g.PaintEllipse(18, 26.2, 3.6, 2.1, 'L', Coat + "D");
            }
            Eye(g, 11, 19, scared ? Eyes.Wide : (happy ? Eyes.Happy : Eyes.Open));
            Eye(g, 20, 19, scared ? Eyes.Wide : (happy ? Eyes.Happy : Eyes.Open));
            g[10, 25] = 'C'; g[11, 25] = 'C'; g[24, 25] = 'C'; g[25, 25] = 'C';
            g[17, 25] = 'N'; g[18, 25] = 'N';
            DrawMouth(g, 17, 26, scared ? Mouth.O : Mouth.Smile);
            for (int x = 9; x <= 26; x++) g.Paint(x, 31, 'R', "BHDL");
            g.Stamp(new[] { "GG", "gg" }, 17, 32);
            return g;
        }

        // Side views (facing right)

        private enum SideEyes { Open, Happy, Closed, Wide }

        private struct Leg
        {
            public (double, double) Top, Foot;
            public Leg((double, double) top, (double, double) foot) { Top = top; Foot = foot; }
        }

        private static Leg L((double, double) top, (double, double) foot) => new Leg(top, foot);

        /// One profile drawing used by walking, running, crouching, swatting and standing.
        /// Head features are placed relative to the head centre.
        private PixelGrid Side(Leg[] farLegs, Leg[] nearLegs, (double x, double y, double rx, double ry) body,
                               (double x, double y, double r)? rump, (double, double)[] tail, (double, double) hc,
                               SideEyes eyes, bool mouthOpen = false, bool earsBack = false, bool teeth = false,
                               double tailRadius = 1.25)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double ch = Look.Chub;
            foreach (var l in farLegs) g.Stroke(l.Top, l.Foot, 1.15, 'D');
            g.Stroke(tail, tailRadius * (ch > 1 ? 1.15 : 1), 'B');
            g.Ellipse(body.x, body.y, body.rx * ch, body.ry * (1 + (ch - 1) * 0.8), 'B');
            if (rump.HasValue) { var r = rump.Value; g.Ellipse(r.x, r.y, r.r * ch, r.r, 'B'); }
            foreach (var l in nearLegs) g.Stroke(l.Top, l.Foot, 1.2, 'B');
            var (hx, hy) = hc;
            int ox = (int)U.R(hx - 25.5), oy = (int)U.R(hy - 26);
            for (int y = 30; y <= 34; y++) { g.Paint(19 + ox, y + oy, 'R', "B"); g.Paint(20 + ox, y + oy, 'R', "B"); }
            Head(g, hx, hy, 8.6, 7.4);
            double eb = earsBack ? 2.0 : 0;
            g.Triangle((hx - 6.9, hy - 3), (hx - 5.7 - eb, hy - 11.4 + eb), (hx - 0.7, hy - 6.4), 'B');
            g.Triangle((hx + 0.7, hy - 6.6), (hx + 5.1 - eb, hy - 11.4 + eb), (hx + 7.1, hy - 3), 'B');
            g.Outline(Fur);
            g.Triangle((hx - 5.1, hy - 4.8), (hx - 4.7 - eb, hy - 9 + eb), (hx - 1.9, hy - 6.2), 'I');
            g.Triangle((hx + 2.3, hy - 6.2), (hx + 4.7 - eb, hy - 9 + eb), (hx + 5.7, hy - 4.6), 'I');
            foreach (var (x, y) in new[] { (20, 22), (21, 21), (22, 21) }) g.Paint(x + ox, y + oy, 'H', "B");
            int top = (int)(body.y - body.ry * (1 + (ch - 1) * 0.8)) + 1;
            for (int x = (int)(body.x - 6); x <= (int)(body.x - 3); x++) g.Paint(x, top, 'H', "B");
            if (Look.Stripes)
            {
                foreach (int x in new[] { (int)body.x - 6, (int)body.x - 3, (int)body.x })
                    for (int y = top + 1; y <= top + 3; y++) g.Paint(x, y, 'D', "BH");
                for (int x = 25; x <= 27; x++) g.Paint(x + ox, 21 + oy, 'D', "BH");
            }
            if (Look.Cream)
            {
                g.PaintEllipse(31.5 + ox, 29.4 + oy, 2.6, 1.8, 'L', Coat + "D");
                g.PaintEllipse(body.x + body.rx * ch - 3, body.y + 1.5, 2.6, 2.6, 'L', Coat + "D");
            }
            int ey = 23 + oy;
            foreach (int exBase in new[] { 21, 27 })
            {
                int ex = exBase + ox;
                switch (eyes)
                {
                    case SideEyes.Open: g.Stamp(new[] { ".KKK", "KWWK", "KWPK", "KePK", ".KK." }, ex, ey); break;
                    case SideEyes.Wide: g.Stamp(new[] { ".KKK", "KWEK", "KEPK", "KeeK", ".KK." }, ex, ey); break;
                    case SideEyes.Happy: g.Stamp(new[] { ".KK.", "K..K" }, ex, ey + 1); break;
                    case SideEyes.Closed: g.Stamp(new[] { "K..K", ".KK." }, ex, ey + 2); break;
                }
            }
            g[32 + ox, 28 + oy] = 'N'; g[33 + ox, 28 + oy] = 'N';
            if (mouthOpen)
            {
                g.Stamp(new[] { "KK", "MK", "KK" }, 31 + ox, 29 + oy);
                if (teeth) g[32 + ox, 30 + oy] = 'W';
            }
            else { g[31 + ox, 30 + oy] = 'K'; g[32 + ox, 30 + oy] = 'K'; }
            g[20 + ox, 28 + oy] = 'C'; g[21 + ox, 28 + oy] = 'C'; g[30 + ox, 29 + oy] = 'C';
            g.Stamp(new[] { "GG", "gg" }, 19 + ox, 34 + oy);
            return g;
        }

        private PixelGrid Walking(int f)
        {
            double bob = (f % 2 == 1) ? -1.0 : 0.0;
            double a = new[] { -1.6, 0, 1.6, 0 }[f], b = -a;
            double sway = new[] { 0.0, 0.8, 0, -0.8 }[f];
            return Side(
                new[] { L((10, 36 + bob), (10 + b, 42.4)), L((21, 36 + bob), (21 + a, 42.4)) },
                new[] { L((8, 36 + bob), (8 + a, 42.4)), L((19, 36 + bob), (19 + b, 42.4)) },
                (15, 33.5 + bob, 9.5, 5), null,
                new[] { (6.5, 32 + bob), (3.6, 28 + bob), (3.4, 23.5 + bob), (5 + sway, 20.5 + bob) },
                (25.5, 26 + bob), SideEyes.Open);
        }

        /// A happy gallop: legs stretched out, then gathered under.
        private PixelGrid Running(int f)
        {
            switch (f)
            {
                case 0:
                    return Side(
                        new[] { L((9, 34), (3, 39.5)), L((21, 34), (28, 39)) },
                        new[] { L((7.5, 34.5), (1.5, 40.5)), L((19.5, 35), (27, 41)) },
                        (15, 32, 10.5, 4.4), null,
                        new[] { (6.0, 30.5), (2.5, 29.0), (0.8, 26.5) },
                        (26, 25.5), SideEyes.Happy, earsBack: true);
                case 2:
                    return Side(
                        new[] { L((10, 35.5), (14, 42.4)), L((20, 35.5), (17, 42.4)) },
                        new[] { L((8.5, 36), (12.5, 42.4)), L((18.5, 36), (15.5, 42.4)) },
                        (14.5, 34, 9, 5), (9, 32.5, 4.5),
                        new[] { (5.5, 31.0), (2.5, 28.0), (1.5, 25.0) },
                        (25, 27.5), SideEyes.Happy, earsBack: true);
                default:
                    return Side(
                        new[] { L((10, 35), (8, 42.4)), L((21, 35), (23, 42.2)) },
                        new[] { L((8, 35.5), (6, 42.4)), L((19, 35.5), (21, 42.4)) },
                        (15, 33, 10, 4.7), null,
                        new[] { (6.0, 31.0), (2.5, 29.5), (1.0, 27.0) },
                        (25.8, 26.5), SideEyes.Happy, earsBack: true);
            }
        }

        /// Front down, bottom up, tail high: a big contented stretch (and a yawn).
        private PixelGrid Stretching(bool yawn)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double ch = Look.Chub;
            g.Stroke((10, 33), (8.5, 42.4), 1.15, 'D');
            g.Stroke((23, 40.5), (32, 42.4), 1.1, 'D');
            g.Stroke(new[] { (8.5, 30.0), (5.5, 24.0), (6.5, 18.5), (yawn ? 9.5 : 8.5, 16.0) }, 1.25, 'B');
            g.Stroke(new[] { (11.0, 31.5), (17.0, 35.0), (22.0, 38.6) }, 4.2 * ch, 'B');
            g.Stroke((12, 33), (12.5, 42.4), 1.2, 'B');
            g.Stroke((22, 41), (33.5, 42.6), 1.2, 'B');
            Head(g, 27.5, 35.2, 7.6, 6.4);
            g.Triangle((21.4, 33.6), (21.2, 26.4), (26.4, 29.8), 'B');
            g.Triangle((28.6, 29.4), (32.6, 26.4), (34.2, 33), 'B');
            g.Outline(Fur);
            g.Triangle((22.6, 32), (22.6, 28.6), (25.2, 30.4), 'I');
            g.Triangle((29.8, 30.4), (32.2, 28.4), (33, 31.8), 'I');
            foreach (var (x, y) in new[] { (9, 28), (10, 28), (11, 28), (12, 29) }) g.Paint(x, y, 'H', "B");
            if (Look.Stripes)
                foreach (int x in new[] { 11, 14, 17 })
                    for (int y = 30; y <= 33; y++) g.Paint(x, y + (x - 11) / 3, 'D', "BH");
            if (Look.Cream) g.PaintEllipse(32.5, 37.6, 2.4, 1.7, 'L', Coat + "D");
            g.Stamp(new[] { ".KK.", "K..K" }, 23, 33);
            g.Stamp(new[] { ".KK.", "K..K" }, 28, 33);
            g[33, 36] = 'N'; g[34, 36] = 'N';
            if (yawn) g.Stamp(new[] { "KK", "MK", "TK", "KK" }, 32, 37); else { g[32, 38] = 'K'; g[33, 38] = 'K'; }
            g[22, 36] = 'C'; g[30, 37] = 'C';
            return g;
        }

        /// Low, focused hunting crouch; `swat` 1–2 lifts a front paw at the toy.
        private PixelGrid Crouching(bool wiggle, int swat)
        {
            double w = wiggle ? -1.0 : 0;
            Leg near = swat == 0 ? L((20, 38), (23.5, 42.4))
                : (swat == 1 ? L((20, 37), (27, 35)) : L((20, 37), (31.5, 39.5)));
            return Side(
                new[] { L((10, 38), (7.5, 42.4)), L((21, 38.5), (25, 42.4)) },
                new[] { L((8, 38), (5.5, 42.4)), near },
                (14, 37.2, 9.5, 4.2), (8.5, 35.5 + w, 4.2),
                new[] { (5.0, 36 + w), (1.8, 34.5 + w * 2), (1.2, 31.5 + w * 3) },
                (25.5, 32), SideEyes.Wide);
        }

        /// Leaning in with the head stretched forward: open (tiny tooth showing), then chomp.
        private PixelGrid Nibbling(bool chomp)
        {
            return Side(
                new[] { L((10, 36), (10, 42.4)), L((21, 36), (22.5, 42.4)) },
                new[] { L((8, 36), (8, 42.4)), L((19, 36), (20.5, 42.4)) },
                (15.5, 33.5, 9.5, 5), null,
                new[] { (6.5, 32.0), (3.6, 28.0), (3.6, 23.0), (chomp ? 6.5 : 5.5, 20.0) },
                (27, chomp ? 24.5 : 24), SideEyes.Happy, mouthOpen: !chomp, teeth: true);
        }

        /// Up on the back legs, both front paws on the window: getting ready, then a big push.
        private PixelGrid Pushing(bool effort)
        {
            double d = effort ? 1.5 : 0;
            return Side(
                new[] { L((18 + d, 30), (33.4, 27)), L((11, 38), (effort ? 9 : 13, 42.4)) },
                new[] { L((17 + d, 32), (33.6, 32)), L((9, 38), (effort ? 4.5 : 8, 42.4)) },
                (13.5 + d, 32, 6.2, 7.2), (10 + d * 0.5, 36.6, 4.8),
                effort ? new[] { (6.0, 38.0), (2.5, 35.0), (2.4, 30.0) } : new[] { (6.0, 38.0), (2.6, 37.0), (1.6, 33.5) },
                (20.5 + d, 20 + d * 0.5), effort ? SideEyes.Closed : SideEyes.Happy, earsBack: effort);
        }

        /// Surprised: eyes wide, ears flat, back up, tail puffed like a bottle brush.
        private PixelGrid Startled(bool alt)
        {
            return Side(
                new[] { L((10, 34), (9, 42.4)), L((21, 34), (22, 42.4)) },
                new[] { L((8, 34.5), (7, 42.4)), L((19, 34.5), (20, 42.4)) },
                (15, 31.5, 9.5, 5.2), (10, 30, 4.6),
                new[] { (6.5, 30.0), (4.0, 24.0), (alt ? 5.2 : 4.4, 18.5), (6.0, 15.0) },
                (25.5, 25.5), SideEyes.Wide, mouthOpen: true, earsBack: true, tailRadius: 2.1);
        }

        /// Standing in profile, happy: used for greetings and nose boops.
        private PixelGrid Standing(bool tailUp)
        {
            return Side(
                new[] { L((10, 36), (10, 42.4)), L((21, 36), (21, 42.4)) },
                new[] { L((8, 36), (8, 42.4)), L((19, 36), (19, 42.4)) },
                (15, 33.5, 9.5, 5), null,
                tailUp ? new[] { (6.5, 32.0), (3.8, 27.5), (4.0, 22.5), (6.5, 19.5) }
                       : new[] { (6.5, 32.0), (3.6, 28.0), (3.4, 23.5), (5.0, 20.5) },
                (25.5, 26), SideEyes.Happy);
        }

        private PixelGrid Sleeping(bool breathIn)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double ry = breathIn ? 6.0 : 5.5, ch = Look.Chub;
            g.Ellipse(16, 43.5 - ry * (1 + (ch - 1) * 0.6), 11.5 * ch, ry * (1 + (ch - 1) * 0.6) + 0.5, 'B', clipBottom: 43);
            g.Stroke(new[] { (5.5 - (ch - 1) * 10, 40.0), (8.0, 42.8), (15.0, 43.2), (21.0, 42.6) }, 1.2, 'B');
            Head(g, 26, 37, 7.2, 5.8);
            g.Triangle((19.8, 34.6), (21, 28.4), (25, 32.4), 'B');
            g.Triangle((27, 32.2), (30.8, 28.4), (32.2, 34.6), 'B');
            g.Outline(Fur);
            g.Triangle((21.4, 33.2), (21.8, 30.4), (23.8, 32.2), 'I');
            int top = (int)(43.5 - 2 * ry * (1 + (ch - 1) * 0.6)) + 1;
            for (int x = 9; x <= 13; x++) g.Paint(x, top + 1, 'H', "B");
            if (Look.Stripes)
            {
                foreach (int x in new[] { 8, 12, 16 }) for (int y = top + 2; y <= top + 5; y++) g.Paint(x, y, 'D', "BH");
                for (int x = 25; x <= 27; x++) g.Paint(x, 32, 'D', "BH");
            }
            if (Look.Cream) g.PaintEllipse(27, 40.4, 2.8, 1.6, 'L', Coat + "D");
            g.Stamp(new[] { "K.K", ".K." }, 23, 37);
            g.Stamp(new[] { "K.K", ".K." }, 28, 37);
            g[26, 39] = 'N'; g[27, 39] = 'N';
            g[22, 39] = 'C'; g[31, 39] = 'C';
            return g;
        }

        // Tabby stripes (front)

        private static void StripesFront(PixelGrid g, int dy = 0)
        {
            foreach (var (x, y) in new[] { (16, 14), (16, 15), (18, 13), (18, 14), (18, 15), (20, 14), (20, 15),
                                           (8, 22), (9, 22), (8, 24), (27, 22), (28, 22), (28, 24) })
                g.Paint(x, y + dy, 'D', "BH");
            foreach (var (x, y) in new[] { (9, 36), (10, 36), (26, 36), (27, 36), (9, 39), (10, 39), (26, 39), (27, 39) })
                g.Paint(x, y + dy, 'D', "BH");
        }
    }

    // Toys

    /// A ball of yarn, 9 × 9 pixels, with 4 rolling frames.
    internal static class YarnBall
    {
        public const int Size = 9;
        public static readonly uint[] Palette = PixelGrid.MakePalette(new Dictionary<char, uint>
        {
            ['K'] = 0x3a1020, ['r'] = 0xe0567a, ['q'] = 0xa83258, ['w'] = 0xff9cb5,
        });

        public static readonly PixelGrid[] Frames = Enumerable.Range(0, 4).Select(f =>
        {
            var g = new PixelGrid(Size, Size);
            g.Ellipse(4.5, 4.5, 3.6, 3.6, 'r');
            double a = f * Math.PI / 4;
            for (int y = 0; y < Size; y++)
                for (int x = 0; x < Size; x++)
                {
                    if (g[x, y] != 'r') continue;
                    double u = (x - 4) * Math.Cos(a) + (y - 4) * Math.Sin(a);
                    if (Math.Abs(u % 3) < 0.7) g[x, y] = 'q';
                }
            g.Outline("rq");
            g[3, 2] = 'w'; g[2, 3] = 'w';
            return g;
        }).ToArray();
    }
}
