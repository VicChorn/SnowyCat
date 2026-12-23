using System.Collections.Generic;

namespace SnowyCat
{
    /// Noodle: a cheerful Pembroke corgi. Big ears, white socks and chest, fluffy bottom, no tail.
    /// His own moves: the sploot, rolling over, play bows, barking and zoomies.
    internal sealed class Corgi : IPetSpecies
    {
        public string Id => "noodle";
        public string Name => "Noodle";
        public string Pronoun => "he";
        public int CanvasW => 44;
        public int CanvasH => 40;
        public double SizeFactor => 1.0;
        public int NoseColumn => 42;
        public int PushColumn => 43;
        public double WalkSpeed => 52;
        public HashSet<PetAction> Tricks { get; } = new HashSet<PetAction> { PetAction.Sploot, PetAction.Roll, PetAction.Bow, PetAction.Run, PetAction.Glass };
        public PetAction[] Petting { get; } = { PetAction.Purr, PetAction.Nuzzle, PetAction.Roll, PetAction.Stand };
        public PetVoice Voice { get; } = new PetVoice { MeowPitch = 520, MeowLength = 0.5, PurrRate = 3, Kind = VoiceKind.Dog };

        public uint[] Palette { get; } = PixelGrid.MakePalette(new Dictionary<char, uint>
        {
            ['K'] = 0x2a1508,
            ['B'] = 0xe08a3c, ['H'] = 0xf4aa62, ['D'] = 0xb0652a,
            ['L'] = 0xfbf4e8, ['l'] = 0xdcd0c0,
            ['I'] = 0xf2a8a8,
            ['P'] = 0x1b100c, ['W'] = 0xffffff,
            ['T'] = 0xf27a8a, ['M'] = 0x6e1f1f, ['C'] = 0xf3909a,
            ['R'] = 0x2fb67a, ['G'] = 0xffd35a,
            ['h'] = 0xff6f9f, ['z'] = 0xe8f0ff,
        });

        public Dictionary<PetAction, PetAnimation> Animations { get; } = new Dictionary<PetAction, PetAnimation>
        {
            [PetAction.Sit] = new PetAnimation(4, 3),
            [PetAction.Purr] = new PetAnimation(2, 4),
            [PetAction.Meow] = new PetAnimation(2, 5),
            [PetAction.Walk] = new PetAnimation(4, 8),
            [PetAction.Run] = new PetAnimation(4, 12),
            [PetAction.Sleep] = new PetAnimation(2, 0.6),
            [PetAction.Held] = new PetAnimation(2, 3),
            [PetAction.Fall] = new PetAnimation(1, 1),
            [PetAction.Stand] = new PetAnimation(2, 3),
            [PetAction.Bow] = new PetAnimation(2, 4),
            [PetAction.Sploot] = new PetAnimation(2, 1),
            [PetAction.Roll] = new PetAnimation(2, 4),
            [PetAction.Stretch] = new PetAnimation(2, 4),
            [PetAction.Crouch] = new PetAnimation(2, 4),
            [PetAction.Swat] = new PetAnimation(2, 4),
            [PetAction.Nibble] = new PetAnimation(2, 4),
            [PetAction.Startle] = new PetAnimation(1, 1),
            [PetAction.Nuzzle] = new PetAnimation(4, 2.5),
            [PetAction.Glass] = new PetAnimation(4, 2.2),
            [PetAction.Push] = new PetAnimation(2, 2),
        };

        private const string Fur = "BHDLlI";
        private const string Ginger = "BHD";

        public PixelGrid Draw(PetAction action, int f, PetMods mods)
        {
            switch (action)
            {
                case PetAction.Sit: return Sitting(mods.Blink ? Eyes.Closed : Eyes.Open, f % 4 < 2, 0, mods.EarTwitch);
                case PetAction.Purr: return Sitting(Eyes.Happy, true, f % 2 == 0 ? -1 : 1, false, blush: true);
                case PetAction.Meow: return Sitting(Eyes.Happy, false, 0, false, bark: true);
                case PetAction.Walk: return Walking(f % 4, false);
                case PetAction.Stand: return Walking(0, true, happy: true, wiggle: f % 2 == 1);
                case PetAction.Run: return Running(f % 4);
                case PetAction.Sleep: return Sploot(true, f % 2 == 1);
                case PetAction.Sploot: return Sploot(false, f % 2 == 1);
                case PetAction.Bow:
                case PetAction.Crouch:
                case PetAction.Stretch:
                case PetAction.Swat: return Bowing(f % 2 == 1);
                case PetAction.Roll:
                case PetAction.Belly: return Rolling(f % 2 == 1);
                case PetAction.Knead: return Sitting(Eyes.Happy, true, f % 2 == 0 ? -1 : 1, false, blush: true);
                case PetAction.Nuzzle:      // tilting his head into your hand
                    return Sitting(Eyes.Happy, f % 4 != 1, 0, false, blush: true)
                        .Leaning(new[] { -1, 0, 1, 0 }[f % 4], 6, 26);
                case PetAction.Nibble: return Walking(0, f % 2 == 0, happy: true);
                case PetAction.Startle: return Walking(0, false);
                case PetAction.Wave:
                case PetAction.Hug: return Walking(0, true, happy: true, wiggle: f % 2 == 1);
                case PetAction.Honey:
                case PetAction.Offer: return Walking(0, f % 2 == 0, happy: true);
                case PetAction.LookUp: return Sitting(Eyes.Happy, true, 0, false);
                case PetAction.Push:        // up on the back legs, both front paws on the window
                {
                    double d = f % 2 == 1 ? 1.5 : 0;
                    return Profile(new[] { L((10, 32), (9 - d, 38.6)), L((26 + d, 24), (40.5, 25)) },
                                   new[] { L((12.5, 32), (12 - d, 38.6)), L((26 + d, 27), (41, 30)) },
                                   27.5, (28 + d, 17 + d * 0.5), d > 0 ? Eyes.Closed : Eyes.Happy,
                                   d == 0, earsBack: d > 0, bodyTilt: -4);
                }
                case PetAction.Glass:
                {
                    var g = Held(false, 0, open: f % 4 != 3);
                    double l = f % 4 == 1 ? 2.5 : 0, r = f % 4 == 2 ? 2.5 : 0;
                    g.ScreenPaw((8.5, 26.5 - l), (15, 31), 'B', 'L', 'I');
                    g.ScreenPaw((35.5, 26.5 - r), (29, 31), 'B', 'L', 'I');
                    return g;
                }
                case PetAction.Held: return Held(false, f % 2);
                case PetAction.Fall: return Held(true, 0);
            }
            return Sitting(Eyes.Open, false, 0, false);
        }

        private enum Eyes { Open, Closed, Happy, Wide }

        private static void FrontEye(PixelGrid g, int x, int y, Eyes e)
        {
            switch (e)
            {
                case Eyes.Open: g.Stamp(new[] { ".KK.", "KWPK", "KPPK", ".KK." }, x, y); break;
                case Eyes.Wide: g.Stamp(new[] { ".KK.", "KWWK", "KWPK", ".KK." }, x, y); break;
                case Eyes.Closed: g.Stamp(new[] { "K..K", ".KK." }, x, y + 1); break;
                case Eyes.Happy: g.Stamp(new[] { ".KK.", "K..K" }, x, y + 1); break;
            }
        }

        // Front views

        private PixelGrid Sitting(Eyes eyes, bool tongue, int shift, bool ear, bool blush = false, bool bark = false)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double s = shift;
            g.Ellipse(22 + s, 30.5, 10, 8, 'B', clipBottom: 38);
            g.Ellipse(16.5 + s, 37.6, 3.6, 1.8, 'B'); g.Ellipse(27.5 + s, 37.6, 3.6, 1.8, 'B');
            g.Stroke((18.5, 33), (18.5, 38.4), 1.7, 'L');
            g.Stroke((25.5, 33), (25.5, 38.4), 1.7, 'L');
            g.Ellipse(22, 18.5, 10.5, 8, 'B');
            g.Triangle((12, 15), (ear ? 10.5 : 11.4, ear ? 3 : 1.6), (19, 11), 'B');
            g.Triangle((32, 15), (32.6, 1.6), (25, 11), 'B');
            g.Outline(Fur);
            g.PaintEllipse(22, 29.5, 5.6, 6.4, 'L', Ginger);
            g.PaintEllipse(16.5 + s, 37.8, 2.6, 1.2, 'L', Ginger);
            g.PaintEllipse(27.5 + s, 37.8, 2.6, 1.2, 'L', Ginger);
            g.Triangle((13.6, 13), (ear ? 12 : 12.8, ear ? 5.6 : 4.4), (17.6, 11), 'I');
            g.Triangle((30.4, 13), (31.2, 4.4), (26.4, 11), 'I');
            g.PaintEllipse(22, 17, 1.6, 6, 'L', Ginger);
            g.PaintEllipse(22, 22.8, 5.6, 3.4, 'L', Ginger);
            foreach (var (x, y) in new[] { (14, 13), (15, 12), (16, 12) }) g.Paint(x, y, 'H', "B");
            for (int y = 28; y <= 33; y++) g.Paint(13 + shift, y, 'H', "B");
            for (int x = 19; x <= 24; x++) g.Paint(x, 37, 'l', "L");
            FrontEye(g, 15, 16, eyes);
            FrontEye(g, 25, 16, eyes);
            g.Stamp(new[] { "PP", "PP" }, 21, 20);
            if (bark)
            {
                g.Stamp(new[] { "K..K", "KMMK", "KTTK", ".KK." }, 20, 22);
            }
            else
            {
                g[19, 22] = 'K'; g[20, 23] = 'K'; g[23, 23] = 'K'; g[24, 22] = 'K';
                if (tongue) g.Stamp(new[] { "TT", "TT", "KK" }, 21, 23); else { g[21, 23] = 'K'; g[22, 23] = 'K'; }
            }
            foreach (int x in blush ? new[] { 12, 13, 14 } : new[] { 13, 14 }) { g[x, 21] = 'C'; g[43 - x, 21] = 'C'; }
            for (int x = 13; x <= 31; x++) g.Paint(x, 26, 'R', "BHDLl");
            g.Stamp(new[] { "GG", "GG" }, 21, 27);
            return g;
        }

        private PixelGrid Held(bool scared, int swing, bool open = false)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double sw = swing * 0.6;
            g.Stroke((17, 32), (16.4 - sw, 38.6), 1.6, 'L');
            g.Stroke((27, 32), (27.6 - sw, 38.6), 1.6, 'L');
            g.Ellipse(22, 29, 8.5, 8, 'B');
            g.Ellipse(22, 17.5, 10.5, 8, 'B');
            g.Triangle((12, 14), (11.4, 0.8), (19, 10), 'B');
            g.Triangle((32, 14), (32.6, 0.8), (25, 10), 'B');
            g.Outline(Fur);
            g.PaintEllipse(22, 29, 5, 6, 'L', Ginger);
            g.Triangle((13.6, 12), (12.8, 3.6), (17.6, 10), 'I');
            g.Triangle((30.4, 12), (31.2, 3.6), (26.4, 10), 'I');
            g.PaintEllipse(22, 16, 1.6, 6, 'L', Ginger);
            g.PaintEllipse(22, 21.8, 5.6, 3.4, 'L', Ginger);
            FrontEye(g, 15, 15, scared ? Eyes.Wide : (open ? Eyes.Open : Eyes.Happy));
            FrontEye(g, 25, 15, scared ? Eyes.Wide : (open ? Eyes.Open : Eyes.Happy));
            g.Stamp(new[] { "PP", "PP" }, 21, 19);
            if (scared) g.Stamp(new[] { ".KK.", "KMMK", ".KK." }, 20, 21);
            else
            {
                g[19, 21] = 'K'; g[20, 22] = 'K'; g[23, 22] = 'K'; g[24, 21] = 'K';
                g.Stamp(new[] { "TT", "TT", "KK" }, 21, 22);
            }
            foreach (int x in new[] { 13, 14, 29, 30 }) g[x, 20] = 'C';
            for (int x = 13; x <= 31; x++) g.Paint(x, 25, 'R', "BHDLl");
            g.Stamp(new[] { "GG", "GG" }, 21, 26);
            return g;
        }

        // Side views (facing right)

        private struct Leg
        {
            public (double, double) A, B;
            public Leg((double, double) a, (double, double) b) { A = a; B = b; }
        }

        private static Leg L((double, double) a, (double, double) b) => new Leg(a, b);

        /// The long low body with the fluffy bottom, short legs and big head.
        private PixelGrid Profile(Leg[] far, Leg[] near, double bodyY, (double, double) hc, Eyes eyes, bool tongue,
                                  bool earsBack = false, bool mouthOpen = false, double bodyTilt = 0, double butt = 0)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            foreach (var l in far) g.Stroke(l.A, l.B, 1.5, 'D');
            g.Stroke(new[] { (9.0, bodyY - bodyTilt + butt), (20.0, bodyY), (28.0, bodyY + bodyTilt) }, 6, 'B');
            g.Ellipse(7.5, bodyY - 1 - bodyTilt + butt, 4.6, 5, 'B');
            foreach (var l in near) g.Stroke(l.A, l.B, 1.6, 'B');
            var (hx, hy) = hc;
            g.Ellipse(hx, hy, 8.4, 7.2, 'B');
            g.Ellipse(hx + 7, hy + 3.2, 3.8, 2.8, 'B');
            double back = earsBack ? 3.0 : 0;
            g.Triangle((hx - 5.6, hy - 3.6), (hx - 5 - back, hy - 16 + back * 1.6), (hx + 0.4, hy - 7), 'B');
            g.Triangle((hx - 0.6, hy - 7), (hx + 3 - back, hy - 16 + back * 1.6), (hx + 5.4, hy - 3.8), 'B');
            g.Outline(Fur);
            g.Triangle((hx - 4.2, hy - 4.8), (hx - 4 - back, hy - 12.6 + back * 1.6), (hx - 0.8, hy - 6.6), 'I');
            g.Triangle((hx + 0.8, hy - 6.4), (hx + 2.8 - back, hy - 12.6 + back * 1.6), (hx + 4, hy - 4.6), 'I');
            g.PaintEllipse(hx - 3.5, hy + 7.5, 4, 4.5, 'L', Ginger);
            g.PaintEllipse(19, bodyY + 4.6, 9, 2.2, 'L', Ginger);
            g.PaintEllipse(hx + 6.2, hy + 4.2, 4.2, 2.2, 'L', Ginger);
            g.PaintEllipse(hx + 1, hy + 2, 2, 2.2, 'L', Ginger);
            g.PaintEllipse(5, bodyY + 1.4 - bodyTilt + butt, 2, 2.6, 'L', Ginger);
            foreach (var l in far) g.PaintEllipse(l.B.Item1, l.B.Item2 - 0.6, 1.8, 1.8, 'L', "BD");
            foreach (var l in near) g.PaintEllipse(l.B.Item1, l.B.Item2 - 0.6, 1.8, 1.8, 'L', "BD");
            for (int x = 10; x <= 20; x++) g.Paint(x, (int)(bodyY - 5.2), 'H', "B");
            for (int x = (int)(hx - 4); x <= (int)(hx - 1); x++) g.Paint(x, (int)(hy - 5.6), 'H', "B");
            for (int y = (int)(hy + 3); y <= (int)(hy + 9); y++)
            {
                g.Paint((int)(hx - 6), y, 'R', "BHLD"); g.Paint((int)(hx - 5), y, 'R', "BHLD");
            }
            g.Stamp(new[] { "G" }, (int)(hx - 5), (int)(hy + 10));
            int ex = (int)(hx + 0.5), ey = (int)(hy - 2);
            switch (eyes)
            {
                case Eyes.Open: g.Stamp(new[] { ".KK", "KWP", "KPP", ".KK" }, ex, ey); break;
                case Eyes.Wide: g.Stamp(new[] { ".KK", "KWW", "KWP", ".KK" }, ex, ey); break;
                case Eyes.Happy: g.Stamp(new[] { ".KK", "K.." }, ex, ey + 1); break;
                case Eyes.Closed: g.Stamp(new[] { "K..", ".KK" }, ex, ey + 1); break;
            }
            g.Stamp(new[] { "PP", "PP" }, (int)(hx + 9.4), (int)(hy + 1.4));
            int mx = (int)(hx + 5.6), my = (int)(hy + 5.4);
            if (mouthOpen) g.Stamp(new[] { "KKKK", "KMMK", ".KK." }, mx, my);
            else { g[mx, my] = 'K'; g[mx + 1, my] = 'K'; g[mx + 2, my] = 'K'; }
            if (tongue) g.Stamp(new[] { "TT", "TT" }, mx + 1, my + 1);
            g[(int)(hx - 1), (int)(hy + 3)] = 'C';
            return g;
        }

        private PixelGrid Walking(int f, bool tongue, bool happy = false, bool wiggle = false)
        {
            double bob = (f % 2 == 1) ? -1.0 : 0;
            double a = new[] { -1.4, 0, 1.4, 0 }[f], b = -a;
            return Profile(
                new[] { L((10, 32 + bob), (10 + b, 38.6)), L((26, 32 + bob), (26 + a, 38.6)) },
                new[] { L((12.5, 32 + bob), (12.5 + a, 38.6)), L((28.5, 32 + bob), (28.5 + b, 38.6)) },
                29 + bob, (32, 21 + bob), happy ? Eyes.Happy : Eyes.Open, tongue,
                butt: wiggle ? -1 : 0);
        }

        private PixelGrid Running(int f)
        {
            switch (f)
            {
                case 0:
                    return Profile(new[] { L((10, 31), (4, 36)), L((26, 31), (33, 35.5)) },
                                   new[] { L((12, 31.5), (6, 37)), L((28, 31.5), (35, 36.5)) },
                                   28, (32.5, 20.5), Eyes.Happy, true, earsBack: true);
                case 2:
                    return Profile(new[] { L((11, 32), (15, 38.6)), L((25, 32), (21, 38.6)) },
                                   new[] { L((13, 32.5), (17, 38.6)), L((27, 32.5), (23, 38.6)) },
                                   29.5, (31.5, 22), Eyes.Happy, true, earsBack: true, butt: -1.5);
                default:
                    return Profile(new[] { L((10, 32), (9, 38.6)), L((26, 32), (27, 38.6)) },
                                   new[] { L((12, 32), (11, 38.6)), L((28, 32), (29, 38.6)) },
                                   29, (32, 21), Eyes.Happy, true, earsBack: true);
            }
        }

        /// Play bow: chest down, bottom up and wiggling, mouth open.
        private PixelGrid Bowing(bool alt)
        {
            return Profile(new[] { L((10, 28), (10, 38.6)), L((27, 34), (35, 38.6)) },
                           new[] { L((12.5, 28), (12.5, 38.6)), L((29, 35), (37, 38.8)) },
                           30, (33, 27.5), Eyes.Happy, !alt, mouthOpen: alt,
                           bodyTilt: 4, butt: alt ? -1 : 0);
        }

        /// The sploot: belly down, back legs stretched flat behind. Also his sleeping pose.
        private PixelGrid Sploot(bool sleeping, bool breathe)
        {
            return Profile(new[] { L((10, 35), (1.8, 37.4)), L((28, 35), (36, 38.2)) },
                           new[] { L((12, 35.5), (3, 38.4)), L((29, 36), (37.5, 38.8)) },
                           breathe ? 32.6 : 33, (33, sleeping ? 30.5 : 28.5),
                           sleeping ? Eyes.Closed : Eyes.Open, !sleeping && breathe);
        }

        /// Belly up, paws in the air, wriggling.
        private PixelGrid Rolling(bool alt)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double w = alt ? 1.0 : 0;
            g.Ellipse(21, 33, 12.5, 6, 'B', clipBottom: 38);
            var paws = new[] { (12.0, 21.0), (16.0, 20.0), (25.0, 20.0), (29.0, 21.0) };
            foreach (var (x, top) in paws)
                g.Stroke((x, 29), (x - 1 + w * (x < 20 ? 1 : -1), top), 1.5, 'B');
            g.Ellipse(33.5, 32.5, 7, 6, 'B');
            g.Triangle((37, 33), (43.4, 35 + w), (39, 38.5), 'B');
            g.Triangle((36, 29), (42.6, 27 - w), (40.6, 31.6), 'B');
            g.Outline(Fur);
            g.PaintEllipse(21, 30, 9.6, 3.4, 'L', Ginger);
            foreach (var (x, top) in paws)
                g.PaintEllipse(x - 1 + w * (x < 20 ? 1 : -1), top + 0.4, 1.8, 1.8, 'L', Ginger);
            g.PaintEllipse(30, 34, 3.6, 2.2, 'L', Ginger);
            g.Stamp(new[] { ".KK.", "K..K" }, 31, 32);
            g.Stamp(new[] { "PP" }, 28, 30);
            g.Stamp(new[] { "TT", "TT" }, 26, 27);
            g[34, 35] = 'C';
            return g;
        }
    }
}
