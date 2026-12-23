using System;
using System.Collections.Generic;

namespace SnowyCat
{
    internal enum LightStyle { Globes, Baubles, Bulbs, Slim, Fairy, Stars, Icicles }
    internal enum LightPlace { Tuck, Dots, Corner, Row, Above, Hang, Sides }
    internal enum LightBlink { Twinkle, Chase, Turns, Steady }

    /// Everything that decides how a garland is drawn.
    internal struct LightSpec : IEquatable<LightSpec>
    {
        public LightStyle Style;
        public LightPlace Place;
        public double X;        // width of one swag, pixels
        public double Y;        // how low (or high) it hangs, pixels; in the snow: the most snow there can be
        public int Count;       // lights on each swag
        public double Size;     // pixels per art unit
        public bool Glow, Outline;
        public int Snow;        // colour of the snow in front of the lights
        public bool Equals(LightSpec o) => Style == o.Style && Place == o.Place && X == o.X && Y == o.Y && Count == o.Count && Size == o.Size && Glow == o.Glow && Outline == o.Outline && Snow == o.Snow;
    }

    /// One picture of a garland: the row along the top edge, or the strand down one side.
    /// Coordinates are in pixels from its own top-left corner, y down.
    internal sealed class LightStrip
    {
        public int OX, OY;          // its corner, measured from the window's top-left corner
        public int W, H;
        public double Reach;        // how far it hangs, for the swing
        public List<(int x, int y, double a)> Wire;     // its pixels, with how much of each is covered
        public List<(double x, double y, int i)> Bulbs;
        public bool InSnow;         // the lights rise with the snow
        public double? Together;    // they all stand on the snow at this x (from the window's left edge)
    }

    /// Christmas lights, drawn into plain pixels (0xAARRGGBB, premultiplied). A port of LightsArt.swift.
    internal sealed unsafe class LightsArt
    {
        public static string Title(LightStyle s) =>
            s == LightStyle.Globes ? "Round bulbs" : s == LightStyle.Baubles ? "Baubles" : s == LightStyle.Bulbs ? "Classic bulbs" :
            s == LightStyle.Slim ? "Slim bulbs" : s == LightStyle.Fairy ? "Fairy lights" : s == LightStyle.Stars ? "Little stars" : "Icicles";
        public static string Title(LightPlace p) =>
            p == LightPlace.Tuck ? "Tucked in the snow" : p == LightPlace.Dots ? "Pinpricks" : p == LightPlace.Corner ? "Sprig in the corner" :
            p == LightPlace.Row ? "Tight row" : p == LightPlace.Above ? "Resting on top" : p == LightPlace.Hang ? "Hanging swags" : "Swags and sides";
        /// These sit in the snow on top of the window (or on its bare edge) and cover nothing inside it.
        public static bool InSnow(LightPlace p) => p == LightPlace.Tuck || p == LightPlace.Dots || p == LightPlace.Corner;
        /// What suits each place: swag width, depth, lights on each, light size.
        public static (double x, double y, double count, double size) Suits(LightPlace p) =>
            p == LightPlace.Dots ? (30, 3, 1, 1.1) : InSnow(p) ? (64, 3, 1, 1.1) : p == LightPlace.Row ? (144, 3, 4, 1.25) : p == LightPlace.Above ? (150, 12, 5, 1.75) : (200.0, 36.0, 7.0, 2.0);
        /// How far each slider goes, so that every look stays a garland. The row stays shallow, so it never reaches the tab names.
        public static (double min, double max) LimitX(LightPlace p) => InSnow(p) ? (25, 200) : p == LightPlace.Row ? (96, 240) : (100.0, 420.0);
        public static (double min, double max) LimitY(LightPlace p) => (0, InSnow(p) || p == LightPlace.Row ? 12 : p == LightPlace.Above ? 40 : 60);
        public static (double min, double max) LimitCount(LightPlace p) => (1, p == LightPlace.Row ? 8 : 12);
        public static (double min, double max) LimitSize(LightPlace p) => InSnow(p) ? (0.75, 1.75) : p == LightPlace.Row ? (1, 2) : (1.0, 3.0);
        /// The most lights on a swag `x` wide that still leaves a gap between them, whatever their shape.
        public static double Most(double x, double size) => Math.Max(1, Math.Floor(x / (12 * size)));
        /// The deepest a swag `x` wide can hang and still look like one.
        public static double Deepest(double x) => x * 0.4;
        public static string Title(LightBlink b) =>
            b == LightBlink.Twinkle ? "Gentle twinkle" : b == LightBlink.Chase ? "Running along" : b == LightBlink.Turns ? "Taking turns" : "Always on";
        /// Seconds between looks at the bulbs (0: never).
        public static double Interval(LightBlink b) => b == LightBlink.Twinkle ? 1.0 / 8 : b == LightBlink.Chase ? 1.0 / 6 : b == LightBlink.Turns ? 1.0 / 4 : 0;

        /// Height of each shape in art units (`LightSpec.Size` pixels each).
        private static double[] Heights(LightStyle s) =>
            s == LightStyle.Fairy ? new[] { 4.6 } : s == LightStyle.Icicles ? new[] { 6.2, 8, 4.4 } : new[] { 8.0 };

        /// What is at (x, y) of a light: 0 nothing, 1 the cap, 2 the glass. x from its middle, y from its top.
        private static int Part(LightStyle s, double height, double x, double y)
        {
            double ax = Math.Abs(x), t;
            int Round(double cy, double rr) => x * x + (y - cy) * (y - cy) < rr ? 2 : 0;
            int Cap(double w) => ax < w && y >= 0.1 ? 1 : 0;
            switch (s)
            {
                case LightStyle.Globes: return y < 1.9 ? Cap(1.2) : Round(4.7, 9.4);
                case LightStyle.Baubles: return y < 1.4 ? Cap(0.95) : Round(4.6, 10.8);
                case LightStyle.Fairy: return y < 1.2 ? Cap(0.6) : Round(2.8, 3);
                case LightStyle.Bulbs:
                    if (y < 2) return Cap(1.3);
                    t = (y - 1.7) / 6.1;
                    return t < 1 && ax < 2.65 * Math.Pow(Math.Sin(Math.PI * Math.Pow(t, 0.7)), 0.75) ? 2 : 0;
                case LightStyle.Slim:
                    if (y < 2.2) return Cap(1);
                    t = (y - 2.2) / 5.7;
                    return t < 1 && ax < (t < 0.25 ? 1.15 + t : 1.4 * Math.Sqrt(1 - Math.Pow((t - 0.25) / 0.75, 1.6))) ? 2 : 0;
                case LightStyle.Stars:
                    double dy = y - 4.3, r = Math.Sqrt(x * x + dy * dy);
                    double a = Math.Atan2(x, -dy) / (2 * Math.PI) * 5;
                    a = Math.Abs(a - Math.Round(a, MidpointRounding.AwayFromZero)) * 2;     // 0 at a point, 1 between two
                    return r < 4.1 - 2.15 * Math.Pow(a, 0.8) ? 2 : 0;
                default:
                    return y >= 0.1 && y < height && ax < 1.55 * Math.Pow(1 - y / height, 0.6) ? 2 : 0;
            }
        }

        /// Five shades each: highlight, light, the colour itself, shade, dark.
        private static int[][] Colours(LightStyle s)
        {
            int[] red = { 0xffcdbe, 0xff7a62, 0xf03a30, 0xb21c28, 0x6e1026 }, gold = { 0xfffad0, 0xffde68, 0xfab826, 0xcc7c12, 0x864810 };
            int[] green = { 0xceffd6, 0x68e282, 0x2eb45c, 0x167c4a, 0x0c4e3a }, blue = { 0xd8eeff, 0x7abeff, 0x3a88f6, 0x2054be, 0x18327e };
            int[] pink = { 0xffe4f6, 0xff98d6, 0xf05eb0, 0xb43288, 0x721c60 }, warm = { 0xfffff0, 0xffeeb4, 0xffd06e, 0xd6963a, 0x8c5a24 };
            switch (s)
            {
                case LightStyle.Fairy: return new[] { warm };
                case LightStyle.Stars: return new[] { gold, warm };
                case LightStyle.Icicles: return new[] { new[] { 0xffffff, 0xd6f2ff, 0x96d6fa, 0x5a9ed8, 0x3060a0 } };
                default: return new[] { red, gold, green, blue, pink };
            }
        }

        /// The middle of the glass, and how big it is: for the light falling on it and its glow.
        private static (double y, double r) Glass(LightStyle s) =>
            s == LightStyle.Fairy ? (2.8, 1.7) : s == LightStyle.Stars ? (4.3, 2.9) : s == LightStyle.Slim ? (4.6, 1.7) :
            s == LightStyle.Icicles ? (3.0, 1.7) : (4.6, 2.9);

        public const int Levels = 10;

        /// Brightness of light `i` at time `t`: 0…Levels.
        public static int Level(LightBlink blink, int i, double t)
        {
            double l = 1;
            switch (blink)
            {
                case LightBlink.Chase: l = (i + 4000000 - (int)(t * 3) % 4000000) % 4 == 0 ? 1 : 0.3; break;
                case LightBlink.Turns: l = (i + (int)(t * 1.1)) % 2 == 1 ? 1 : 0.25; break;
                case LightBlink.Twinkle: l = 0.62 + 0.38 * Math.Sin(t * (1.1 + (i * 37 % 10) / 9.0) + i * 2.4); break;
            }
            return (int)Math.Round(l * Levels, MidpointRounding.AwayFromZero);
        }

        public readonly LightSpec Spec;
        public readonly double Unit;            // pixels per point
        private readonly double[] heights;
        private readonly int[][] colours;
        private readonly double tallest;
        private readonly double reach;          // from the middle of a light to the edge of its picture
        private readonly int cell;              // pixels per art pixel: as fine as the screen allows
        private readonly Dictionary<int, (int d, uint[] px)> sprites = new Dictionary<int, (int, uint[])>();

        /// Everything in `spec` is already in pixels.
        public LightsArt(LightSpec spec, double unit)
        {
            Spec = spec;
            Unit = unit;
            heights = Heights(spec.Style);
            colours = Colours(spec.Style);
            double rows = 0;
            foreach (double h in heights) rows = Math.Max(rows, h);
            tallest = rows * spec.Size;
            cell = Math.Max(1, (int)(spec.Size / 2));
            reach = InSnow(spec.Place) ? 16 * spec.Size : (spec.Glow ? (spec.Style == LightStyle.Fairy ? 5 : 7.4) : 4.4) * spec.Size + 2 * cell;
        }

        // Where the lights go

        public List<LightStrip> Strips(double width, double height)
        {
            var s = Spec;
            if (InSnow(s.Place)) return new List<LightStrip> { SnowStrip(width) };
            int side = (int)Math.Ceiling(reach) + 2;
            bool above = s.Place == LightPlace.Above;
            double sag = Math.Min(s.Y, height * 0.5);
            // Strung above: the lowest lights rest on the window's top edge, so nothing inside is covered.
            double bas = above ? -tallest : 0;
            int top = (int)Math.Floor(bas - (above ? sag : 0) + tallest / 2 - reach) - 2;
            int bottom = (int)Math.Ceiling(bas + (above ? 0 : sag) + tallest / 2 + reach) + 2;
            double len = width - 8 * Unit;
            int swags = Math.Max(1, (int)Math.Round(len / s.X, MidpointRounding.AwayFromZero));
            double swag = len / swags;
            int n = Math.Max(1, Math.Min(s.Count, (int)(swag / (9 * s.Size))));     // a small window squeezes its swags: never let the lights touch
            (double, double) At(int k, double u)
            {
                double b = 4 * u * (1 - u);
                return (4 * Unit + (k + u) * swag, bas + (above ? -sag * (1 - b) : sag * b));
            }
            var line = new List<(double, double)>();
            var bulbs = new List<(double, double, int)>();
            for (int k = 0; k < swags; k++)
            {
                for (int q = 0; q <= 24; q++) line.Add(At(k, q / 24.0));
                for (int j = 0; j < n; j++)
                {
                    var p = At(k, (j + 0.5) / n);
                    bulbs.Add((p.Item1 + side, p.Item2 - top, bulbs.Count));
                }
            }
            var res = new List<LightStrip>
            {
                new LightStrip { OX = -side, OY = top, W = (int)width + 2 * side, H = Math.Max(1, bottom - top), Reach = Math.Max(20 * Unit, sag),
                                 Wire = Dots(line, side, -top), Bulbs = bulbs },
            };
            if (s.Place != LightPlace.Sides) return res;
            double drop = height * 0.72, gap = Math.Max(8 * Unit, swag / n);
            (double, double) Hang(double q) => (side + 3 * Unit * Math.Sin(q / 17 / Unit), side + q);
            foreach (bool right in new[] { false, true })
            {
                line = new List<(double, double)>();
                var own = new List<(double, double, int)>();
                for (double q = 0; q <= drop; q += 6 * Unit) line.Add(Hang(q));
                for (double q = gap * 0.8; q < drop; q += gap)
                {
                    var p = Hang(q);
                    own.Add((p.Item1, p.Item2, bulbs.Count + own.Count));
                }
                res.Add(new LightStrip { OX = (int)(right ? width - 4 * Unit : 4 * Unit) - side, OY = -side, W = 2 * side, H = (int)(drop + tallest + reach) + 2 * side,
                                         Reach = drop, Wire = Dots(line, 0, 0), Bulbs = own });
            }
            return res;
        }

        // In the snow

        /// The sprig's place in `Bulbs`: not a light.
        public const int Sprig = -1;
        private double Buried => 2.4 * Spec.Size;       // how much of a bulb is under the snow
        private static int Whole(double v) => (int)Math.Round(v, MidpointRounding.AwayFromZero);

        /// Ends exactly at the window's edge. The lights are given as they stand on the bare edge.
        private LightStrip SnowStrip(double width)
        {
            double z = Spec.Size;
            int side = (int)Math.Ceiling(16 * z), h = (int)Math.Ceiling(Spec.Y + 20 * z);
            var bulbs = new List<(double, double, int)>();
            double? together = null;
            if (Spec.Place == LightPlace.Corner)
            {
                double x = width - 34 * z;
                together = x;
                foreach (var (dx, dy, i) in new[] { (0.0, 0.0, Sprig), (-19, 0, 1), (-9, -5, 0), (2, -1, 3), (12, -5, 4), (21, 0, 2) })
                    bulbs.Add((x + dx * z + side, dy * z + h, i));
            }
            else
            {
                double len = width - 24 * Unit;
                int n = Math.Max(1, Whole(len / Spec.X));
                for (int i = 0; i < n; i++) bulbs.Add((12 * Unit + len * (i + 0.5) / n + side, h, i));
            }
            return new LightStrip { OX = -side, OY = -h, W = (int)width + 2 * side, H = h, Reach = 60 * Unit, Wire = new List<(int, int, double)>(),
                                    Bulbs = bulbs, InSnow = true, Together = together };
        }

        /// How far a light stands above the edge where the snow is `snow` deep (pixels), and whether it's stuck in it.
        public (int up, bool deep) Stand(double snow)
        {
            if (Spec.Place == LightPlace.Dots) return (Whole(snow), false);
            return snow < Buried ? (0, false) : (Whole(snow - Buried), true);
        }

        /// Brightness of a bulb: the sprig doesn't blink.
        public static int LevelOf(LightBlink blink, int i, double t) => i == Sprig ? Levels : Level(blink, i, t);

        /// Branches of the sprig: where from, where to, in art units.
        private static readonly List<(double x0, double y0, double x1, double y1)> branches = Branches();
        private static List<(double, double, double, double)> Branches()
        {
            var res = new List<(double, double, double, double)>();
            foreach (var (a, len) in new[] { (-2.95, 30.0), (-2.6, 24.0), (-0.2, 27.0), (-0.55, 22.0) })
            {
                double dx = Math.Cos(a), dy = Math.Sin(a) * 0.7;
                res.Add((0, 0, dx * len, dy * len));
                for (double q = 6; q < len; q += 4)
                    foreach (double u in new[] { -0.65, 0.65 })
                        res.Add((dx * q, dy * q, dx * q + Math.Cos(a + u) * 7, dy * q + Math.Sin(a + u) * 5));
            }
            return res;
        }

        /// A light that stands in the snow, or the sprig: a square with its foot in the middle.
        /// `deep`: with the snow that lies in front of its foot.
        private (int d, uint[] px) SnowSprite(int i, int l, bool deep)
        {
            int key = 1000000 + ((i == Sprig ? 900 : i % (heights.Length * colours.Length)) * 16 + l) * 2 + (deep ? 1 : 0);
            if (sprites.TryGetValue(key, out var have)) return have;
            double z = Spec.Size, lit = (double)l / Levels;
            int d = SideOf(i), mid = d / 2;
            var px = new uint[d * d];
            void Blend(int x, int y, int c, double a)
            {
                if (a > 0 && x >= 0 && y >= 0 && x < d && y < d) px[y * d + x] = Over(Pack(c, Math.Min(1, a)), px[y * d + x]);
            }
            void Each(Action<int, int, double, double> f)       // x, y from the foot, in pixels
            {
                for (int y = 0; y < d; y++) for (int x = 0; x < d; x++) f(x, y, x + 0.5 - mid, y + 0.5 - mid);
            }
            void Mound(double cx, double cy, double rx, double ry, int? glow) => Each((x, y, X, Y) =>
            {
                double ex = (X - cx * z) / (rx * z), ey = (Y - cy * z) / (ry * z), a = Math.Min(1, (1 - Math.Sqrt(ex * ex + ey * ey)) * ry * z + 0.5);
                if (!(a > 0)) return;
                double far = Math.Sqrt(X * X + (Y + 2 * z) * (Y + 2 * z)) / (9 * z);
                Blend(x, y, glow is int g ? MixInk(Spec.Snow, g, Math.Max(0, 0.5 * (1 - far)) * lit) : Spec.Snow, a);
            });
            void Shine(int colour, double cy, double r, double a)
            {
                if (Spec.Glow) Each((x, y, X, Y) => Blend(x, y, colour, a * lit * (1 - Math.Sqrt(X * X + (Y + cy) * (Y + cy)) / (r * z))));
            }
            if (i == Sprig)
            {
                foreach (var (ink, r) in new[] { (0x174d36, 1.5), (0x2f8a57, 0.7) })
                {
                    var cover = new double[d * d];
                    foreach (var b in branches)
                    {
                        double ax = b.x0 * z, ay = b.y0 * z, vx = (b.x1 - b.x0) * z, vy = (b.y1 - b.y0) * z;
                        Each((x, y, X, Y) =>
                        {
                            double t = Math.Max(0, Math.Min(1, ((X - ax) * vx + (Y - ay) * vy) / (vx * vx + vy * vy)));
                            double ex = X - ax - vx * t, ey = Y - ay - vy * t;
                            cover[y * d + x] = Math.Max(cover[y * d + x], Math.Min(1, r * z + 0.5 - Math.Sqrt(ex * ex + ey * ey)));
                        });
                    }
                    for (int y = 0; y < d; y++) for (int x = 0; x < d; x++) Blend(x, y, ink, cover[y * d + x]);
                }
                if (deep) foreach (var (cx, rx, ry) in new[] { (-24.0, 11.0, 3.0), (-4, 14, 3.6), (18, 12, 3) }) Mound(cx, 1.5, rx, ry, null);
            }
            else if (Spec.Place == LightPlace.Dots)
            {
                int n = Math.Max(2, Whole(2.9 * z)), x0 = mid - n / 2;
                Shine(0xffb63e, n / 2.0, 7.6, 0.75);
                for (int y = mid - n; y < mid; y++) for (int x = x0; x < x0 + n; x++) Blend(x, y, MixInk(0xd99a3c, 0xfff3c4, lit), 1);
            }
            else
            {
                // Upside down, cap in the snow, but still lit from the upper left.
                int shape = i % heights.Length;
                var c = colours[i % colours.Length];
                double rows = heights[shape];
                var (gy, gr) = Glass(Spec.Style);
                Shine(c[2], (rows - gy) * z, 12, 0.42);
                int n = (int)Math.Ceiling(rows * z / cell) + 1, half = (int)Math.Ceiling(5 * z / cell);
                int At(int x, int y) => Part(Spec.Style, rows, (x + 0.5) * cell / z, (y + 0.5) * cell / z);
                bool narrow = Spec.Style == LightStyle.Icicles || Spec.Style == LightStyle.Slim;
                for (int y = -1; y <= n; y++)                   // y: up from the foot
                    for (int x = -half; x < half; x++)
                    {
                        double X = (x + 0.5) * cell / z, up = (y + 0.5) * cell / z;
                        int p = At(x, y), ink;
                        if (p == 1) ink = Spec.Style == LightStyle.Baubles ? (X < 0 ? 0xf8dc82 : 0xbe8c32) : (X < -0.35 ? 0x7aa070 : 0x426448);
                        else if (p == 2)
                        {
                            double Y = gy - up;                 // down from the middle of the glass
                            double hx = X + gr * 0.36, hy = (Y + gr * 0.42) * (narrow ? 0.45 : 1), v = (X * 0.62 + Y * 0.55) / gr;
                            bool bright = Math.Sqrt(hx * hx + hy * hy) < gr * 0.27;
                            ink = Dim(c[bright ? 0 : v < -0.42 ? 1 : v < 0.3 ? 2 : 3], 0.35 + 0.65 * lit);
                        }
                        else if (Spec.Outline && (At(x - 1, y) == 2 || At(x + 1, y) == 2 || At(x, y - 1) == 2 || At(x, y + 1) == 2)) ink = Times(c[4], 0.35 + 0.2 * lit);
                        else continue;
                        for (int py = 1; py <= cell; py++) for (int qx = 0; qx < cell; qx++) Blend(mid + x * cell + qx, mid - y * cell - py, ink, 1);
                    }
                if (deep) Mound(0, 2, 6.4, 4, Spec.Glow ? c[2] : (int?)null);
            }
            sprites[key] = (d, px);
            return (d, px);
        }

        private int SideOf(int i) => 2 * (int)Math.Ceiling(i == Sprig ? 38 * Spec.Size : reach) + 2;

        private static int MixInk(int a, int b, double f)
        {
            int Ch(int s) { double p = (a >> s) & 255, q = (b >> s) & 255; return (int)(p + (q - p) * f) << s; }
            return Ch(16) | Ch(8) | Ch(0);
        }

        /// A smooth thin line, as pixels.
        private List<(int, int, double)> Dots(List<(double, double)> line, int dx, int dy)
        {
            double r = 0.5 * Unit;
            var at = new Dictionary<long, int>();
            var res = new List<(int, int, double)>();
            for (int k = 1; k < line.Count; k++)
            {
                var a = line[k - 1]; var b = line[k];
                int m = Math.Max(1, (int)(Math.Max(Math.Abs(b.Item1 - a.Item1), Math.Abs(b.Item2 - a.Item2)) * 2));
                for (int q = 0; q < m; q++)
                {
                    double f = (double)q / m;
                    double x = a.Item1 + (b.Item1 - a.Item1) * f + dx, y = a.Item2 + (b.Item2 - a.Item2) * f + dy;
                    for (int py = (int)Math.Floor(y - r - 0.5); py <= (int)Math.Floor(y + r + 0.5); py++)
                        for (int px = (int)Math.Floor(x - r - 0.5); px <= (int)Math.Floor(x + r + 0.5); px++)
                        {
                            double ex = px + 0.5 - x, ey = py + 0.5 - y;
                            double c = Math.Min(1, r + 0.5 - Math.Sqrt(ex * ex + ey * ey));
                            if (!(c > 0)) continue;
                            long key = (py + 10000L) * 100000 + px + 10000;
                            if (at.TryGetValue(key, out int i)) res[i] = (px, py, Math.Max(res[i].Item3, c));
                            else { at[key] = res.Count; res.Add((px, py, c)); }
                        }
                }
            }
            return res;
        }

        // Drawing

        /// Draws into a W × H picture. `stands`: where each light in the snow stands.
        public void Draw(LightStrip s, int[] levels, uint[] picture, (int up, bool deep)[] stands = null)
        {
            Array.Clear(picture, 0, s.W * s.H);
            fixed (uint* px = picture)
            {
                foreach (var d in s.Wire)
                    if (d.x >= 0 && d.x < s.W && d.y >= 0 && d.y < s.H) px[d.y * s.W + d.x] = Pack(0x2c4a39, d.a);
                for (int k = 0; k < s.Bulbs.Count; k++)
                {
                    var b = s.Bulbs[k];
                    var stand = stands != null ? stands[k] : (up: 0, deep: false);
                    var sp = s.InSnow ? SnowSprite(b.i, levels[k], stand.deep) : Sprite(b.i, levels[k]);
                    int d = sp.d;
                    int x0 = (int)Math.Floor(b.x) - d / 2, y0 = (int)Math.Floor(b.y + (s.InSnow ? 0 : tallest / 2)) - d / 2 - stand.up;
                    fixed (uint* src = sp.px)
                        for (int y = Math.Max(0, -y0); y < Math.Min(d, s.H - y0); y++)
                            for (int x = Math.Max(0, -x0); x < Math.Min(d, s.W - x0); x++)
                            {
                                uint c = src[y * d + x], a = c >> 24;
                                if (a == 0) continue;
                                int at = (y0 + y) * s.W + x0 + x;
                                px[at] = a == 255 ? c : Over(c, px[at]);
                            }
                }
            }
        }

        private static uint Over(uint c, uint p)
        {
            uint k = 256 - (c >> 24);
            uint rb = (((p & 0xff00ff) * k) >> 8) & 0xff00ff, ag = (((p >> 8) & 0xff00ff) * k) & 0xff00ff00;
            return unchecked(c + (rb | ag));
        }

        /// Light `i` at brightness `l` with its glow: a square, with the light hanging from `tallest / 2` above the middle.
        private (int d, uint[] px) Sprite(int i, int l)
        {
            int shape = i % heights.Length, colour = i % colours.Length;
            int key = (shape * 16 + colour) * 16 + l;
            if (sprites.TryGetValue(key, out var have)) return have;
            double rows = heights[shape], z = Spec.Size, lit = (double)l / Levels;
            var c = colours[colour];
            var (gy, gr) = Glass(Spec.Style);
            int d = 2 * (int)Math.Ceiling(reach) + 2, mid = d / 2;
            var px = new uint[d * d];
            int y0 = mid - (int)Math.Round(tallest / 2, MidpointRounding.AwayFromZero);        // where it hangs from
            void Fill(int x, int y, uint ink)
            {
                for (int py = Math.Max(0, y); py < Math.Min(d, y + cell); py++)
                    for (int qx = Math.Max(0, x); qx < Math.Min(d, x + cell); qx++) px[py * d + qx] = ink;
            }
            if (Spec.Glow && l > 4)
            {
                // Three steps of light around it, in the same pixels as the light.
                double rad = (Spec.Style == LightStyle.Fairy ? 4.5 : 7.1) * z;
                int m = Math.Max(2, (int)Math.Ceiling(rad / cell)), cy = y0 + (int)Math.Round(gy * z, MidpointRounding.AwayFromZero);
                for (int a = -m; a < m; a++)
                    for (int b = -m; b < m; b++)
                    {
                        double r = Math.Sqrt((a + 0.5) * (a + 0.5) + (b + 0.5) * (b + 0.5)) / m;
                        if (r < 0.92) Fill(mid + b * cell, cy + a * cell, Pack(c[2], (r < 0.45 ? 0.34 : r < 0.7 ? 0.2 : 0.09) * lit));
                    }
            }
            // The light itself, shaded in five steps and lit from the upper left.
            int n = (int)Math.Round(8 * z / cell, MidpointRounding.AwayFromZero), w = n + 4;
            double u = 8.0 / n;
            int At(int x, int y) => Part(Spec.Style, rows, (x + 0.5 - w / 2.0) * u, (y - 0.5) * u);
            bool bauble = Spec.Style == LightStyle.Baubles, narrow = Spec.Style == LightStyle.Icicles || Spec.Style == LightStyle.Slim;
            for (int y = 0; y < n + 3; y++)
                for (int x = 0; x < w; x++)
                {
                    double X = (x + 0.5 - w / 2.0) * u, Y = (y - 0.5) * u;
                    int p = At(x, y), ink;
                    if (p == 1) ink = bauble ? (X < 0 ? 0xf8dc82 : 0xbe8c32) : (X < -0.35 ? 0x7aa070 : 0x426448);
                    else if (p == 2)
                    {
                        double hx = X + gr * 0.36, hy = (Y - gy + gr * 0.42) * (narrow ? 0.45 : 1), v = (X * 0.62 + (Y - gy) * 0.55) / gr;
                        bool shine = Math.Sqrt(hx * hx + hy * hy) < gr * 0.27;
                        int s = shine ? 0 : v < -0.42 ? 1 : v < 0.3 ? 2 : v < 0.74 ? 3 : 4;
                        if (bauble && !shine && Math.Abs(Y - gy - 0.2 - 0.07 * X * X) < 0.36) s = Math.Max(0, s - 1);       // a band
                        if (n < 10 && s == 4) s = 3;
                        ink = Dim(c[s], lit);
                    }
                    else if (Spec.Outline && (At(x - 1, y) == 2 || At(x + 1, y) == 2 || At(x, y - 1) == 2 || At(x, y + 1) == 2)) ink = Times(c[4], 0.35 + 0.2 * lit);
                    else continue;
                    Fill(mid - w * cell / 2 + x * cell, y0 + (y - 1) * cell, Pack(ink, 1));
                }
            sprites[key] = (d, px);
            return (d, px);
        }

        private static uint Pack(int c, double a) =>
            (uint)(255 * a) << 24 | (uint)(((c >> 16) & 255) * a) << 16 | (uint)(((c >> 8) & 255) * a) << 8 | (uint)((c & 255) * a);

        /// The glass of a light that isn't fully lit.
        private static int Dim(int c, double l)
        {
            double k = 0.34 + 0.66 * l;
            int Ch(int s, double off) => (int)(off + (((c >> s) & 255) - off) * k) << s;
            return Ch(16, 30) | Ch(8, 34) | Ch(0, 42);
        }

        private static int Times(int c, double k) =>
            (int)(((c >> 16) & 255) * k) << 16 | (int)(((c >> 8) & 255) * k) << 8 | (int)((c & 255) * k);
    }
}
