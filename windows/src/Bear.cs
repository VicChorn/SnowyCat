using System.Collections.Generic;

namespace SnowyCat
{
    /// Mishytka: a round little teddy-brown bear in a striped winter scarf.
    /// His own moves: honey from his pot, waving, catching snowflakes on his tongue, rolling on his
    /// back, bear hugs and sharing his honey with friends.
    internal sealed class Bear : IPetSpecies
    {
        public string Id => "mishytka";
        public string Name => "Mishytka";
        public string Pronoun => "he";
        public int CanvasW => 46;
        public int CanvasH => 44;
        public double SizeFactor => 1.12;
        public int NoseColumn => 44;
        public int PushColumn => 39;
        public double WalkSpeed => 34;
        public HashSet<PetAction> Tricks { get; } = new HashSet<PetAction> { PetAction.Honey, PetAction.Wave, PetAction.LookUp, PetAction.Roll, PetAction.Glass };
        public PetAction[] Petting { get; } = { PetAction.Purr, PetAction.Nuzzle, PetAction.Roll, PetAction.Wave };
        public PetVoice Voice { get; } = new PetVoice { MeowPitch = 190, MeowLength = 0.55, PurrRate = 2.2, Kind = VoiceKind.Bear };

        public uint[] Palette { get; } = PixelGrid.MakePalette(new Dictionary<char, uint>
        {
            ['K'] = 0x2a1a10,
            ['B'] = 0x9c6b44, ['H'] = 0xbb875a, ['D'] = 0x74492b,
            ['L'] = 0xf3dcb6, ['l'] = 0xd9bd92,
            ['I'] = 0xe6a08a, ['p'] = 0xc58467,
            ['P'] = 0x24140c, ['W'] = 0xffffff,
            ['C'] = 0xf08c96, ['T'] = 0xf27a8a, ['M'] = 0x6e1f1f,
            ['R'] = 0xd94452, ['r'] = 0xf6efe2, ['Q'] = 0xa8303d,
            ['U'] = 0x5b8be0, ['u'] = 0x3b63b0,
            ['Y'] = 0xffc23a, ['y'] = 0xe0961c,
            ['h'] = 0xff6f9f, ['z'] = 0xe8f0ff,
        });

        public Dictionary<PetAction, PetAnimation> Animations { get; } = new Dictionary<PetAction, PetAnimation>
        {
            [PetAction.Sit] = new PetAnimation(4, 2),
            [PetAction.Purr] = new PetAnimation(2, 2.5),
            [PetAction.Meow] = new PetAnimation(2, 5),
            [PetAction.Walk] = new PetAnimation(4, 6),
            [PetAction.Run] = new PetAnimation(4, 9),
            [PetAction.Sleep] = new PetAnimation(2, 0.5),
            [PetAction.Held] = new PetAnimation(2, 3),
            [PetAction.Fall] = new PetAnimation(1, 1),
            [PetAction.Stand] = new PetAnimation(2, 1.5),
            [PetAction.Stretch] = new PetAnimation(2, 1.5),
            [PetAction.Crouch] = new PetAnimation(2, 4),
            [PetAction.Swat] = new PetAnimation(2, 4),
            [PetAction.Bow] = new PetAnimation(2, 3),
            [PetAction.Sploot] = new PetAnimation(2, 0.5),
            [PetAction.Roll] = new PetAnimation(2, 3),
            [PetAction.Nibble] = new PetAnimation(2, 4),
            [PetAction.Startle] = new PetAnimation(2, 6),
            [PetAction.Honey] = new PetAnimation(4, 2.2),
            [PetAction.Wave] = new PetAnimation(2, 4),
            [PetAction.LookUp] = new PetAnimation(2, 2.5),
            [PetAction.Hug] = new PetAnimation(2, 1.6),
            [PetAction.Offer] = new PetAnimation(2, 1.5),
            [PetAction.Nuzzle] = new PetAnimation(2, 2),
            [PetAction.Glass] = new PetAnimation(4, 1.5),
            [PetAction.Push] = new PetAnimation(2, 2),
        };

        private const string Fur = "BHDLlIRrQp";

        public PixelGrid Draw(PetAction action, int f, PetMods mods)
        {
            switch (action)
            {
                case PetAction.Sit: return Sitting(mods.Blink ? Eyes.Closed : Eyes.Open, Mouth.Smile, mods.EarTwitch, 0, scarfFlip: f % 4 == 3);
                case PetAction.Purr: return Sitting(Eyes.Happy, Mouth.Smile, false, f % 2 == 0 ? -1 : 1, blush: true);
                case PetAction.Meow: return Sitting(Eyes.Happy, Mouth.Open, false, 0, arms: f % 2 == 0 ? Arms.Rawr : Arms.RawrHigh);
                case PetAction.Honey:
                    return Sitting(f == 2 ? Eyes.Happy : Eyes.Open, f == 2 ? Mouth.Lick : (f == 1 ? Mouth.Open : Mouth.Smile),
                                   false, 0, blush: f == 2, arms: new[] { Arms.Pot, Arms.PotDip, Arms.PotLick, Arms.Pot }[f % 4]);
                case PetAction.Wave: return Sitting(Eyes.Happy, Mouth.Open, false, 0, arms: f % 2 == 0 ? Arms.Wave : Arms.WaveHigh, standing: true);
                case PetAction.LookUp: return Sitting(Eyes.Up, f % 2 == 0 ? Mouth.Tongue : Mouth.Open, false, 0, lookUp: true);
                case PetAction.Walk: return Walking(f % 4, false);
                case PetAction.Stand: return Walking(0, true, f % 2 == 1);
                case PetAction.Run: return Running(f % 4);
                case PetAction.Sleep:
                case PetAction.Sploot: return Sleeping(f % 2 == 1);
                case PetAction.Roll:
                case PetAction.Belly: return Rolling(f % 2 == 1);
                case PetAction.Knead: return Sitting(Eyes.Happy, Mouth.Smile, false, f % 2 == 0 ? -1 : 1, blush: true);
                case PetAction.Nuzzle:      // paws on his cheeks, a little bashful
                    return Sitting(Eyes.Happy, Mouth.Smile, f % 2 == 1, f % 2 == 0 ? 0 : 1, blush: true, arms: Arms.Cheeks);
                case PetAction.Nibble: return Licking(f % 2 == 1);
                case PetAction.Startle: return Startled(f % 2 == 1);
                case PetAction.Hug:
                case PetAction.Push: return Upright(true, f % 2 == 1);
                case PetAction.Offer: return Upright(false, f % 2 == 1);
                case PetAction.Bow:
                case PetAction.Crouch:
                case PetAction.Swat:
                case PetAction.Stretch: return Stretching(f % 2 == 1);
                case PetAction.Glass:
                {
                    var g = Sitting(f % 4 == 3 ? Eyes.Happy : Eyes.Open, f % 4 == 3 ? Mouth.Open : Mouth.Smile, false, 0,
                                    blush: true, arms: Arms.None, standing: true);
                    double l = f % 4 == 1 ? 2.5 : 0, r = f % 4 == 2 ? 2.5 : 0;
                    g.ScreenPaw((6.5, 28.5 - l), (13.5, 32.5), 'B', 'B', 'L');
                    g.ScreenPaw((39.5, 28.5 - r), (32.5, 32.5), 'B', 'B', 'L');
                    return g;
                }
                case PetAction.Held: return Held(false, f % 2);
                case PetAction.Fall: return Held(true, 0);
            }
            return Sitting(Eyes.Open, Mouth.Smile, false, 0);
        }

        // Pieces

        private enum Eyes { Open, Closed, Happy, Wide, Up }
        private enum Mouth { Smile, Open, Tongue, Lick, O }
        private enum Arms { Rest, Rawr, RawrHigh, Pot, PotDip, PotLick, Wave, WaveHigh, Cheeks, None }

        /// A filled blob with its own dark ring, so overlapping parts stay readable.
        private static void Blob(PixelGrid g, double cx, double cy, double rx, double ry, char ch = 'B', int clipBottom = int.MaxValue)
        {
            g.Ellipse(cx, cy, rx + 1, ry + 1, 'K', clipBottom: clipBottom);
            g.Ellipse(cx, cy, rx, ry, ch, clipBottom: clipBottom);
        }

        private static void Limb(PixelGrid g, (double, double)[] pts, double r, char ch = 'B')
        {
            g.Stroke(pts, r + 1, 'K');
            g.Stroke(pts, r, ch);
        }

        private static void FrontEye(PixelGrid g, int x, int y, Eyes e)
        {
            switch (e)
            {
                case Eyes.Open: g.Stamp(new[] { ".KK.", "KWPK", "KPPK", ".KK." }, x, y); break;
                case Eyes.Wide: g.Stamp(new[] { ".KK.", "KWWK", "KWPK", ".KK." }, x, y); break;
                case Eyes.Up: g.Stamp(new[] { ".KK.", "KPWK", "KPPK", ".KK." }, x, y - 1); break;
                case Eyes.Closed: g.Stamp(new[] { "K..K", ".KK." }, x, y + 1); break;
                case Eyes.Happy: g.Stamp(new[] { ".KK.", "K..K" }, x, y + 1); break;
            }
        }

        /// Round ears, big head, cream muzzle, button nose.
        private static void FrontHead(PixelGrid g, double cx, double cy, Eyes eyes, Mouth mouth, bool ear, bool blush)
        {
            Blob(g, cx - 10.5, cy - 9.5 + (ear ? -1 : 0), 4.2, 4.2);
            Blob(g, cx + 10.5, cy - 9.5, 4.2, 4.2);
            g.Ellipse(cx - 10.5, cy - 9.5 + (ear ? -1 : 0), 2.2, 2.2, 'I');
            g.Ellipse(cx + 10.5, cy - 9.5, 2.2, 2.2, 'I');
            Blob(g, cx, cy, 12.5, 10);
            foreach (var (dx, dy) in new[] { (-8, -7), (-7, -8), (-6, -8), (-5, -9), (-4, -9) })
                g.Paint((int)cx + dx, (int)cy + dy, 'H', "B");
            g.PaintEllipse(cx, cy + 4.6, 5.6, 4, 'L', "BH");
            int x = (int)cx, y = (int)cy;
            FrontEye(g, x - 8, y - 3, eyes);
            FrontEye(g, x + 4, y - 3, eyes);
            g.Stamp(new[] { "PPPP", ".PP." }, x - 2, y + 2);
            g[x - 2, y + 2] = 'P'; g[x - 1, y + 2] = 'W';
            switch (mouth)
            {
                case Mouth.Smile:
                    g[x - 4, y + 4] = 'P'; g[x - 3, y + 5] = 'P'; g[x - 2, y + 5] = 'P'; g[x - 1, y + 4] = 'P';
                    g[x, y + 4] = 'P'; g[x + 1, y + 5] = 'P'; g[x + 2, y + 5] = 'P'; g[x + 3, y + 4] = 'P';
                    break;
                case Mouth.Open: g.Stamp(new[] { "P..P", "PMMP", "PTTP", ".PP." }, x - 2, y + 4); break;
                case Mouth.Tongue: g.Stamp(new[] { "P..P", "PMMP", "PTTP", "PTTP", ".TT." }, x - 2, y + 4); break;
                case Mouth.Lick: g.Stamp(new[] { "PPPP", ".TTP", ".TT." }, x - 2, y + 4); break;
                case Mouth.O: g.Stamp(new[] { ".PP.", "PMMP", ".PP." }, x - 2, y + 4); break;
            }
            foreach (int d in blush ? new[] { -11, -10, -9 } : new[] { -10, -9 }) { g[x + d, y + 3] = 'C'; g[x - 1 - d, y + 3] = 'C'; }
        }

        /// The striped scarf around the neck, with one end hanging down.
        private static void Scarf(PixelGrid g, double cx, double y, bool flip = false, bool hangs = true)
        {
            if (hangs)
            {
                double side = flip ? -1 : 1;
                Limb(g, new[] { (cx + 6 * side, y + 1), (cx + 7.5 * side, y + 6.5) }, 1.7, 'R');
                g.Stamp(new[] { "rQr" }, (int)(cx + 7.5 * side) - 1, (int)(y + 8));
            }
            g.Stroke((cx - 10, y), (cx + 10, y), 2.6, 'K');
            g.Stroke((cx - 10, y), (cx + 10, y), 1.7, 'R');
            for (int x = (int)cx - 10; x <= (int)cx + 10; x += 4)
                for (int yy = (int)y - 1; yy <= (int)y + 1; yy++) g.Paint(x, yy, 'r', "R");
            for (int x = (int)cx - 10; x <= (int)cx + 10; x++) g.Paint(x, (int)y + 1, 'Q', "R");
        }

        private static void HoneyPot(PixelGrid g, double cx, double cy, bool dip)
        {
            g.Ellipse(cx, cy, 5.6, 4.6, 'K');
            g.Ellipse(cx, cy, 4.6, 3.6, 'U');
            int x = (int)cx, y = (int)cy;
            g.Rect(x - 4, y - 5, x + 3, y - 4, 'K');
            g.Rect(x - 3, y - 5, x + 2, y - 5, 'Y');
            g.Rect(x - 4, y - 3, x + 3, y - 3, 'u');
            g[x - 2, y - 2] = 'Y'; g[x - 2, y - 1] = 'y';
            if (!dip) g[x + 1, y - 2] = 'Y';
            g.Stamp(new[] { "YY", "Yy" }, x - 1, y);
            g[x - 3, y] = 'W';
        }

        // Front views

        private PixelGrid Sitting(Eyes eyes, Mouth mouth, bool ear, int sway, bool blush = false,
                                  Arms arms = Arms.Rest, bool standing = false, bool lookUp = false, bool scarfFlip = false)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double s = sway, cx = 23;
            if (standing)
            {
                Blob(g, cx, 32, 10.5, 9);
                Limb(g, new[] { (cx - 5, 38.0), (cx - 5.5, 41.5) }, 2.6);
                Limb(g, new[] { (cx + 5, 38.0), (cx + 5.5, 41.5) }, 2.6);
            }
            else
            {
                Blob(g, cx + s * 0.5, 33.5, 12.5, 9.5, clipBottom: 43);
                foreach (double fx in new[] { cx - 8.5, cx + 8.5 })
                {
                    Blob(g, fx, 39.6, 4.6, 3.4, clipBottom: 43);
                    g.Ellipse(fx, 39.8, 2.8, 2.1, 'L');
                    g.Stamp(new[] { "p.p.p", "..p.." }, (int)fx - 2, 38);
                    g[(int)fx, 40] = 'p';
                }
            }
            g.PaintEllipse(cx + s * 0.5, 34, 6.5, 6, 'L', "B");
            for (int y = 30; y <= 34; y++) g.Paint((int)(cx - 11 + s * 0.5), y, 'H', "B");
            (double, double) waveTip = arms == Arms.WaveHigh ? (cx + 17.5, 15.0) : (cx + 14.5, 14.0);
            double up = arms == Arms.RawrHigh ? 1.5 : 0;
            switch (arms)
            {
                case Arms.Rest:
                    Limb(g, new[] { (cx - 10, 28.0), (cx - 11, 33.0), (cx - 8.5, 36.0) }, 2.6);
                    Limb(g, new[] { (cx + 10, 28.0), (cx + 11, 33.0), (cx + 8.5, 36.0) }, 2.6);
                    break;
                case Arms.Rawr:
                case Arms.RawrHigh:
                    Limb(g, new[] { (cx - 10, 29.0), (cx - 14, 25 - up), (cx - 13, 21 - up) }, 2.6);
                    Limb(g, new[] { (cx + 10, 29.0), (cx + 14, 25 - up), (cx + 13, 21 - up) }, 2.6);
                    break;
                case Arms.Cheeks:
                    Limb(g, new[] { (cx - 10, 30.0), (cx - 14.5, 28.0), (cx - 11 + s, 24.0) }, 2.5);
                    Limb(g, new[] { (cx + 10, 30.0), (cx + 14.5, 28.0), (cx + 11 + s, 24.0) }, 2.5);
                    break;
                case Arms.Pot:
                case Arms.PotDip:
                case Arms.PotLick:
                    HoneyPot(g, cx, 35.5, arms == Arms.PotDip);
                    Limb(g, new[] { (cx - 10, 28.0), (cx - 10, 33.0), (cx - 5.5, 35.0) }, 2.4);
                    if (arms == Arms.Pot) Limb(g, new[] { (cx + 10, 28.0), (cx + 10, 33.0), (cx + 5.5, 35.0) }, 2.4);
                    else if (arms == Arms.PotDip) Limb(g, new[] { (cx + 10, 28.0), (cx + 6, 30.0), (cx + 1.5, 31.0) }, 2.4);
                    else Limb(g, new[] { (cx + 10, 29.0), (cx + 7, 27.0), (cx + 2.5, 26.5) }, 2.4);
                    break;
                case Arms.Wave:
                case Arms.WaveHigh:
                    Limb(g, new[] { (cx - 9.5, 28.0), (cx - 10.5, 33.0), (cx - 8.5, 35.5) }, 2.5);
                    Limb(g, new[] { (cx + 9.5, 28.0), (cx + 14, 22.0), waveTip }, 2.5);
                    break;
            }
            FrontHead(g, cx + s, lookUp ? 16.5 : 18.0, eyes, mouth, ear, blush);
            Scarf(g, cx + s * 0.5, 28.6, scarfFlip);
            switch (arms)
            {
                case Arms.Cheeks:
                    foreach (double px in new[] { cx - 10 + s, cx + 10 + s })
                    {
                        Blob(g, px, 23, 2.6, 2.4);
                        g[(int)px - 1, 22] = 'H';
                    }
                    break;
                case Arms.PotDip: g.Ellipse(cx + 1.5, 31, 2, 1.6, 'Y'); break;
                case Arms.PotLick: g.Ellipse(cx + 2.5, 26.5, 1.6, 1.2, 'Y'); break;
                case Arms.Wave:
                case Arms.WaveHigh:
                    g.Ellipse(waveTip.Item1, waveTip.Item2, 1.6, 1.6, 'L');
                    g[(int)waveTip.Item1, (int)waveTip.Item2] = 'p';
                    break;
                case Arms.Rawr:
                case Arms.RawrHigh:
                    foreach (var (tx, ty) in new[] { (cx - 13, 21 - up), (cx + 13, 21 - up) })
                    {
                        g.Ellipse(tx, ty, 1.6, 1.6, 'L'); g[(int)tx, (int)ty] = 'p';
                    }
                    break;
            }
            return g;
        }

        private PixelGrid Held(bool scared, int swing)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double sw = swing * 0.7, cx = 23;
            Limb(g, new[] { (cx - 5, 36.0), (cx - 5.5 - sw, 41.5) }, 2.6);
            Limb(g, new[] { (cx + 5, 36.0), (cx + 5.5 - sw, 41.5) }, 2.6);
            Blob(g, cx, 31.5, 9.5, 8.5);
            g.PaintEllipse(cx, 32.5, 5.5, 5.5, 'L', "B");
            Limb(g, new[] { (cx - 9, 27.0), (cx - 13, 22.0), (cx - 13.5, 18.5) }, 2.4);
            Limb(g, new[] { (cx + 9, 27.0), (cx + 13, 22.0), (cx + 13.5, 18.5) }, 2.4);
            FrontHead(g, cx, 17, scared ? Eyes.Wide : Eyes.Happy, scared ? Mouth.O : Mouth.Smile, false, !scared);
            Scarf(g, cx, 27.4, hangs: false);
            g.Ellipse(cx - 13.5, 18.5, 1.6, 1.6, 'L');
            g.Ellipse(cx + 13.5, 18.5, 1.6, 1.6, 'L');
            return g;
        }

        // Side views (facing right)

        private struct Leg
        {
            public (double, double) Top, Foot;
            public Leg(double tx, double ty, double fx, double fy) { Top = (tx, ty); Foot = (fx, fy); }
        }

        /// On all fours: round body, chunky legs, big head, little tail, scarf end.
        private PixelGrid Profile(Leg[] far, Leg[] near, double bodyX, double bodyY, double hcx, double hcy,
                                  Eyes eyes, Mouth mouth = Mouth.Smile, bool earsBack = false, double scarfFly = 0, double headDown = 0)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            foreach (var l in far) Limb(g, new[] { l.Top, l.Foot }, 2.3, 'D');
            g.Ellipse(bodyX - 12.5, bodyY - 4, 2.4, 2.2, 'B');
            Blob(g, bodyX, bodyY, 13, 8);
            foreach (var l in near) Limb(g, new[] { l.Top, l.Foot }, 2.5, 'B');
            for (int x = (int)(bodyX - 9); x <= (int)(bodyX + 2); x++) g.Paint(x, (int)(bodyY - 7), 'H', "B");
            double hx = hcx, hy = hcy + headDown;
            double eb = earsBack ? 2 : 0;
            Blob(g, hx - 3 - eb, hy - 7.6 + eb * 0.5, 3.2, 3.2);
            g.Ellipse(hx - 3 - eb, hy - 7.6 + eb * 0.5, 1.6, 1.6, 'I');
            var end = scarfFly > 1.5 ? (hx - 13, hy + 4) : (hx - 8 - scarfFly, hy + 11 - scarfFly);
            Limb(g, new[] { (hx - 6, hy + 7), end }, 1.5, 'R');
            g.Paint((int)end.Item1, (int)end.Item2, 'r', "R");
            g.Stroke((hx - 6.5, hy + 1.5), (hx - 3.5, hy + 8.5), 2.8, 'K');
            g.Stroke((hx - 6.5, hy + 1.5), (hx - 3.5, hy + 8.5), 1.9, 'R');
            g.Paint((int)(hx - 6), (int)(hy + 3), 'r', "R");
            g.Paint((int)(hx - 5), (int)(hy + 6), 'r', "R");
            Blob(g, hx, hy, 8, 7.2);
            Blob(g, hx + 7.6, hy + 2.6, 4, 3.2, 'L');
            g.Ellipse(hx + 6.4, hy + 1.6, 4, 3, 'L');
            for (int x = (int)(hx - 4); x <= (int)hx; x++) g.Paint(x, (int)(hy - 6), 'H', "B");
            int ex = (int)(hx + 1.5), ey = (int)(hy - 2.5);
            switch (eyes)
            {
                case Eyes.Open:
                case Eyes.Up: g.Stamp(new[] { ".KK", "KWP", "KPP", ".KK" }, ex, ey); break;
                case Eyes.Wide: g.Stamp(new[] { ".KK", "KWW", "KWP", ".KK" }, ex, ey); break;
                case Eyes.Happy: g.Stamp(new[] { ".KK", "K.." }, ex, ey + 1); break;
                case Eyes.Closed: g.Stamp(new[] { "K..", ".KK" }, ex, ey + 1); break;
            }
            g.Stamp(new[] { "PP", "PP" }, (int)(hx + 10.5), (int)(hy + 0.6));
            int mx = (int)(hx + 7), my = (int)(hy + 4.4);
            switch (mouth)
            {
                case Mouth.Smile: g[mx, my] = 'P'; g[mx + 1, my + 1] = 'P'; g[mx + 2, my + 1] = 'P'; g[mx + 3, my] = 'P'; break;
                case Mouth.Open:
                case Mouth.O: g.Stamp(new[] { "PPP", "PMP", ".P." }, mx, my); break;
                case Mouth.Tongue:
                case Mouth.Lick: g.Stamp(new[] { "PPPP", ".TTP", ".TT." }, mx, my); break;
            }
            g[(int)(hx - 1), (int)(hy + 2.5)] = 'C'; g[(int)hx, (int)(hy + 2.5)] = 'C';
            return g;
        }

        private PixelGrid Walking(int f, bool happy, bool scarfFlip = false)
        {
            double bob = (f % 2 == 1) ? -1 : 0;
            double a = new[] { -1.6, 0, 1.6, 0 }[f], b = -a;
            return Profile(
                new[] { new Leg(10, 34 + bob, 10 + b, 41.4), new Leg(25, 34 + bob, 25 + a, 41.4) },
                new[] { new Leg(13, 35 + bob, 13 + a, 41.4), new Leg(28, 35 + bob, 28 + b, 41.4) },
                19, 30 + bob, 33.5, 23 + bob, happy ? Eyes.Happy : Eyes.Open,
                scarfFly: scarfFlip ? 1 : (f % 2 == 1 ? 0.6 : 0));
        }

        /// A happy bouncy lollop.
        private PixelGrid Running(int f)
        {
            switch (f)
            {
                case 0:
                    return Profile(new[] { new Leg(10, 33, 4.5, 38.5), new Leg(25, 33, 31, 38) },
                                   new[] { new Leg(13, 34, 7, 39.5), new Leg(28, 34, 34, 39) },
                                   19, 28.5, 33.5, 21.5, Eyes.Happy, Mouth.Open, true, 3);
                case 2:
                    return Profile(new[] { new Leg(11, 35, 15.5, 41.4), new Leg(24, 35, 20, 41.4) },
                                   new[] { new Leg(14, 35.5, 18, 41.4), new Leg(27, 35.5, 23, 41.4) },
                                   19, 31, 33, 24, Eyes.Happy, Mouth.Open, true, 1);
                default:
                    return Profile(new[] { new Leg(10, 34, 9, 41.4), new Leg(25, 34, 26, 41.4) },
                                   new[] { new Leg(13, 35, 12, 41.4), new Leg(28, 35, 29, 41.4) },
                                   19, 30, 33.5, 23, Eyes.Happy, Mouth.Open, true, 2);
            }
        }

        /// Head down and forward, licking (honey, or a friend's ear).
        private PixelGrid Licking(bool alt) =>
            Profile(new[] { new Leg(10, 34, 10, 41.4), new Leg(25, 34, 26, 41.4) },
                    new[] { new Leg(13, 35, 13, 41.4), new Leg(28, 35, 29.5, 41.4) },
                    19, 30, 34, 24, Eyes.Happy, alt ? Mouth.Smile : Mouth.Tongue, headDown: alt ? 1.5 : 2.5);

        private PixelGrid Startled(bool alt) =>
            Profile(new[] { new Leg(10, 32, 9, 41.4), new Leg(25, 32, 26, 41.4) },
                    new[] { new Leg(13, 33, 12, 41.4), new Leg(28, 33, 29, 41.4) },
                    19, 28, 33.5, 20.5, Eyes.Wide, Mouth.O, true, alt ? 2 : 1);

        /// A big front stretch, bottom in the air (also his play bow).
        private PixelGrid Stretching(bool alt) =>
            Profile(new[] { new Leg(10, 28, 10, 41.4), new Leg(26, 36, 33, 41.4) },
                    new[] { new Leg(13, 29, 13, 41.4), new Leg(28, 37, 36, 41.6) },
                    19, 30, 34, 30, alt ? Eyes.Closed : Eyes.Happy, alt ? Mouth.Open : Mouth.Smile);

        /// Curled up on his tummy, chin on his paws.
        private PixelGrid Sleeping(bool breathe)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double ry = breathe ? 7.0 : 6.5;
            g.Ellipse(4.5, 43 - ry * 1.6, 2.2, 2, 'B');
            Blob(g, 19, 43 - ry, 14, ry, clipBottom: 43);
            for (int x = 10; x <= 24; x++) g.Paint(x, (int)(43 - ry * 2 + 1), 'H', "B");
            Limb(g, new[] { (30.0, 41.0), (38.0, 41.4) }, 2, 'B');
            Blob(g, 33, 33.5, 3, 3);
            g.Ellipse(33, 33.5, 1.5, 1.5, 'I');
            Blob(g, 35, 37.5, 7, 5.6);
            Blob(g, 41, 39.4, 3.4, 2.6, 'L');
            g.Ellipse(40, 38.6, 3, 2.2, 'L');
            g.Stamp(new[] { "PP" }, 43, 38);
            g.Stamp(new[] { "K.K", ".K." }, 35, 37);
            g[36, 40] = 'C'; g[37, 40] = 'C';
            g.Stroke((28, 42.2), (33, 42.6), 1.3, 'R');
            g[30, 42] = 'r';
            g.Ellipse(37.5, 42, 2, 1.2, 'L');
            g.Outline(Fur);
            return g;
        }

        /// On his back, paws in the air, soles showing, wriggling.
        private PixelGrid Rolling(bool alt)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            double w = alt ? 1 : 0;
            var paws = new[] { (12.0, 24.0), (18.0, 23.0), (26.0, 23.0), (31.0, 24.0) };
            foreach (var (x, top) in paws)
                Limb(g, new[] { (x, 33.0), (x - 1 + w * (x < 22 ? 1 : -1), top) }, 2.4);
            Blob(g, 21, 36, 14, 6.8, clipBottom: 43);
            g.PaintEllipse(21, 33.5, 10, 3.6, 'L', "B");
            foreach (var (x, top) in paws)
            {
                double fx = x - 1 + w * (x < 22 ? 1 : -1);
                g.Ellipse(fx, top - 0.4, 1.8, 1.4, 'L');
                g[(int)fx, (int)(top - 0.4)] = 'p';
            }
            Blob(g, 38, 36.5, 6.6, 6);
            Blob(g, 38, 30.5 + w, 2.6, 2.6);
            Blob(g, 43, 38.5, 2.4, 2.4);
            g.Ellipse(36, 39.5, 3.6, 2.4, 'L');
            g.Stamp(new[] { "PP" }, 35, 41);
            g.Stamp(new[] { ".KK.", "K..K" }, 37, 35);
            g.Stamp(new[] { "TT" }, 35, 38);
            g[41, 38] = 'C';
            g.Stroke((31, 36), (33, 40), 1.4, 'R');
            g[32, 38] = 'r';
            return g;
        }

        /// Sitting up in profile, front paws reaching forward: a hug, or holding out the honey pot.
        private PixelGrid Upright(bool hug, bool alt)
        {
            var g = new PixelGrid(CanvasW, CanvasH);
            g.Ellipse(8.5, 39, 2.2, 2, 'B');
            Blob(g, 18, 33, 9.5, 9.5, clipBottom: 43);
            Limb(g, new[] { (20.0, 39.0), (27.0, 41.4) }, 2.4, 'D');
            Limb(g, new[] { (16.0, 40.0), (24.0, 41.6) }, 2.5);
            g.PaintEllipse(21, 34, 5.5, 6, 'L', "B");
            double hx = 24, hy = 17 + (alt && hug ? 1 : 0);
            Blob(g, hx - 3, hy - 7.6, 3.2, 3.2);
            g.Ellipse(hx - 3, hy - 7.6, 1.6, 1.6, 'I');
            Blob(g, hx, hy, 8, 7.2);
            Blob(g, hx + 7.6, hy + 2.6, 4, 3.2, 'L');
            g.Ellipse(hx + 6.4, hy + 1.6, 4, 3, 'L');
            g.Stroke((hx - 6, hy + 6.5), (hx + 2, hy + 8.5), 2.6, 'K');
            g.Stroke((hx - 6, hy + 6.5), (hx + 2, hy + 8.5), 1.7, 'R');
            g.Paint((int)(hx - 3), (int)(hy + 7), 'r', "R"); g.Paint((int)(hx + 1), (int)(hy + 8), 'r', "R");
            if (hug)
            {
                double reach = alt ? 1 : 0;
                Limb(g, new[] { (21.0, 27.0), (29 + reach, 25.0), (35 + reach, 28.0) }, 2.3, 'D');
                Limb(g, new[] { (20.0, 29.0), (29 + reach, 29.0), (36 + reach, 32.0) }, 2.4);
                g.Stamp(new[] { ".KK", "K.." }, (int)(hx + 1.5), (int)(hy - 1.5));
                g.Stamp(new[] { "PPP", ".TT", ".TT" }, (int)(hx + 7), (int)(hy + 4.4));
            }
            else
            {
                HoneyPot(g, 36, 31, alt);
                Limb(g, new[] { (20.0, 28.0), (27.0, 30.0), (31.5, 30.0) }, 2.3);
                g.Stamp(new[] { ".KK", alt ? "K.." : "KWP", alt ? "" : "KPP", alt ? "" : ".KK" }, (int)(hx + 1.5), (int)(hy - 2.5));
                g[(int)(hx + 7), (int)(hy + 4.4)] = 'P'; g[(int)(hx + 8), (int)(hy + 5.4)] = 'P';
                g[(int)(hx + 9), (int)(hy + 5.4)] = 'P'; g[(int)(hx + 10), (int)(hy + 4.4)] = 'P';
            }
            g.Stamp(new[] { "PP", "PP" }, (int)(hx + 10.5), (int)(hy + 0.6));
            g[(int)(hx - 1), (int)(hy + 2.5)] = 'C'; g[(int)hx, (int)(hy + 2.5)] = 'C';
            return g;
        }
    }
}
