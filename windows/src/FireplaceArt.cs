using System;
using System.Collections.Generic;
using System.Linq;

namespace SnowyCat
{
    internal sealed class FireplaceSprite
    {
        public PixelGrid[] Frames;
        public int Width, Height;
        /// Centre of the fire, in art pixels from the top-left (for the glow).
        public double FireX, FireY;
    }

    /// Pixel-art fireplaces, drawn in code. Each style yields a looping set of small frames.
    internal static class FireplaceArt
    {
        public const int FrameCount = 12;

        public static string Title(FireplaceStyle s)
        {
            switch (s)
            {
                case FireplaceStyle.Stone: return "Stone cottage";
                case FireplaceStyle.Stove: return "Iron stove";
                default: return "Red brick";
            }
        }

        private static readonly Dictionary<FireplaceStyle, FireplaceSprite> cache = new Dictionary<FireplaceStyle, FireplaceSprite>();

        public static FireplaceSprite Sprite(FireplaceStyle style)
        {
            if (cache.TryGetValue(style, out var s)) return s;
            switch (style)
            {
                case FireplaceStyle.Stone: s = Make(40, 32, 20, 22, Stone); break;
                case FireplaceStyle.Stove: s = Make(28, 36, 14, 22, Stove); break;
                default: s = Make(36, 30, 18, 20, Brick); break;
            }
            cache[style] = s;
            return s;
        }

        private static FireplaceSprite Make(int w, int h, double fx, double fy, Action<PixelGrid, int> draw)
        {
            var frames = Enumerable.Range(0, FrameCount).Select(f =>
            {
                var g = new PixelGrid(w, h);
                draw(g, f);
                return g;
            }).ToArray();
            return new FireplaceSprite { Frames = frames, Width = w, Height = h, FireX = fx, FireY = fy };
        }

        public static readonly uint[] Palette = PixelGrid.MakePalette(
            new Dictionary<char, uint>
            {
                ['K'] = 0x1a0f0c,
                ['m'] = 0x9a6a40, ['M'] = 0x6b4226, ['n'] = 0x4a2e1c, ['N'] = 0x33200f,
                ['r'] = 0xa24c3a, ['u'] = 0x8e4232, ['q'] = 0x5e2e26,
                ['1'] = 0x8a8494, ['2'] = 0x9c97a6, ['3'] = 0x76707f, ['Q'] = 0x4a4552,
                ['S'] = 0x9a94a2, ['s'] = 0x6e6878,
                ['D'] = 0x1c1012, ['d'] = 0x3e1c14,
                ['F'] = 0xf07a20, ['f'] = 0xd0501a, ['Y'] = 0xffc43a, ['W'] = 0xfff3c0,
                ['L'] = 0x5a3820, ['l'] = 0xc89a64, ['e'] = 0xb8401c,
                ['R'] = 0xc8323a, ['g'] = 0x2f8a4a, ['G'] = 0x1f6a36, ['w'] = 0xf4f4f4,
                ['B'] = 0x4a8cff, ['P'] = 0xff6ab0, ['O'] = 0xffd24a,
                ['i'] = 0x2c2c34, ['h'] = 0x4a4a56, ['j'] = 0x1c1c22, ['o'] = 0xb08a3a, ['x'] = 0xe0b860,
                ['z'] = 0xff9a40,
            },
            new Dictionary<char, double> { ['z'] = 0.55 });

        private static void Fill(PixelGrid g, int x0, int y0, int x1, int y1, char ch) => g.Rect(x0, y0, x1, y1, ch);

        // Fire

        /// Flames between x0…x1 standing on baseY, at most maxH tall. Loops over FrameCount.
        private static void Fire(PixelGrid g, int x0, int x1, int baseY, double maxH, int f, bool sparks = true)
        {
            double t = (double)f / FrameCount * 2 * Math.PI;
            double span = x1 - x0;
            int n = Math.Max(2, (int)(span / 5));
            var tongues = new List<(double c, double h, double w)>();
            for (int i = 0; i < n; i++)
            {
                double u = (i + 0.5) / n;
                double centre = x0 + span * u + 0.6 * Math.Sin(t + i * 1.7);
                double tall = 1 - 0.55 * Math.Pow(Math.Abs(u - 0.5) * 2, 1.5);
                double k = 1 + i % 2;
                double flick = 0.78 + 0.22 * Math.Sin(k * t + i * 2.3);
                tongues.Add((centre, maxH * tall * flick, span / n * 0.9 + 1));
            }
            double Height(double x, double hs, double ws)
            {
                double best = 0;
                foreach (var tg in tongues)
                {
                    double d = Math.Abs(x - tg.c) / (tg.w * ws);
                    double v = d < 1 ? tg.h * hs * (1 - d * d) : 0;
                    if (v > best) best = v;
                }
                return best;
            }
            for (int x = x0; x <= x1; x++)
            {
                double xd = x;
                for (int y = Math.Max(0, baseY - (int)maxH - 1); y <= baseY; y++)
                {
                    double d = baseY - y;
                    double full = Height(xd, 1, 1);
                    if (d < Height(xd, 0.42, 0.38)) g[x, y] = 'W';
                    else if (d < Height(xd, 0.7, 0.66)) g[x, y] = 'Y';
                    else if (d < full) g[x, y] = (d > full - 1.2 && (x + f) % 3 == 0) ? 'f' : 'F';
                }
            }
            if (!sparks) return;
            for (int s = 0; s < 2; s++)
            {
                double phase = ((double)f / FrameCount + s * 0.5) % 1;
                int sx = (int)(x0 + span * (s == 0 ? 0.38 : 0.64) + 1.2 * Math.Sin(phase * 6));
                int sy = baseY - (int)(maxH * 0.75) - (int)(phase * 5);
                if (phase < 0.85) g[sx, sy] = phase < 0.4 ? 'W' : 'Y';
            }
        }

        private static void Logs(PixelGrid g, int x0, int x1, int baseY, int f)
        {
            for (int x = x0 + 1; x <= x1 - 1; x++) { g[x, baseY - 1] = 'L'; g[x, baseY] = 'L'; }
            for (int x = x0 + 3; x <= x1 - 3; x++) g[x, baseY - 2] = 'L';
            g[x0 + 1, baseY - 1] = 'l'; g[x0 + 1, baseY] = 'l'; g[x1 - 1, baseY - 1] = 'l'; g[x1 - 1, baseY] = 'l';
            g[x0 + 3, baseY - 2] = 'l'; g[x1 - 3, baseY - 2] = 'l';
            for (int x = x0; x <= x1; x++) g[x, baseY + 1] = ((x + f / 2) % 3 == 0) ? 'Y' : 'e';
        }

        private static void Stocking(PixelGrid g, int x, int y, char col)
        {
            Fill(g, x, y, x + 2, y + 3, col);
            g[x, y] = 'w'; g[x + 1, y] = 'w'; g[x + 2, y] = 'w';
            for (int i = 0; i <= 4; i++) g[x + i, y + 4] = col;
            for (int i = 1; i <= 4; i++) g[x + i, y + 5] = col;
        }

        // Styles

        private static void Brick(PixelGrid g, int f)
        {
            int w = g.W;
            for (int y = 0; y < g.H; y++)
                for (int x = 0; x < w; x++)
                {
                    if (y <= 2) g[x, y] = y == 0 ? 'm' : 'M';
                    else if (y >= 28) g[x, y] = y == 28 ? 'S' : 's';
                    else if (x >= 2 && x < w - 2)
                    {
                        int row = (y - 3) / 3, inRow = (y - 3) % 3, off = row % 2 == 0 ? 0 : 3;
                        bool mortar = inRow == 2 || (x + off) % 6 == 0;
                        g[x, y] = mortar ? 'q' : (((x + off) / 6 + row) % 4 == 0 ? 'u' : 'r');
                    }
                }
            for (int y = 0; y <= 2; y++) { g[0, y] = 'K'; g[w - 1, y] = 'K'; }
            for (int y = 9; y <= 27; y++)
            {
                var (a, b) = y == 9 ? (12, 23) : (y == 10 ? (10, 25) : (8, 27));
                for (int x = a; x <= b; x++) g[x, y] = y > 22 ? 'd' : 'D';
                if (y >= 11) { g[7, y] = 'K'; g[28, y] = 'K'; }
            }
            Fire(g, 9, 26, 23, 12, f);
            Logs(g, 9, 26, 25, f);
            Stocking(g, 9, 3, 'R');
            Stocking(g, 24, 3, 'g');
        }

        private static void Stone(PixelGrid g, int f)
        {
            int w = g.W, h = g.H;
            ulong seed = 11;
            int Rnd(int n)
            {
                unchecked { seed = seed * 6364136223846793005UL + 1442695040888963407UL; }
                return (int)((seed >> 33) % (ulong)n);
            }
            for (int y = 5; y < h - 3; y++) for (int x = 1; x < w - 1; x++) g[x, y] = 'Q';
            int yy0 = 5;
            while (yy0 < h - 3)
            {
                int bandH = 3 + Rnd(2);
                int x = 1 + Rnd(3);
                while (x < w - 1)
                {
                    int sw = 4 + Rnd(4);
                    char col = "123"[Rnd(3)];
                    for (int yy = yy0; yy < Math.Min(yy0 + bandH - 1, h - 3); yy++)
                        for (int xx = x; xx < Math.Min(x + sw - 1, w - 1); xx++)
                        {
                            bool corner = (yy == yy0 || yy == yy0 + bandH - 2) && (xx == x || xx == x + sw - 2);
                            if (!corner) g[xx, yy] = col;
                        }
                    x += sw;
                }
                yy0 += bandH;
            }
            Fill(g, 0, 0, w - 1, 3, 'n');
            for (int x = 0; x < w; x++) { g[x, 0] = 'm'; g[x, 3] = 'N'; }
            for (int x = 2; x < w - 2; x++)
            {
                double v = ((x - 2) % 12 - 6) / 6.0;
                int sag = (int)((1 - v * v) * 1.5);
                g[x, 4 + sag] = (x % 2 == 0) ? 'g' : 'G';
                if (x % 4 == 2)
                {
                    char[] lights = { 'R', 'O', 'B', 'P' };
                    bool on = (x / 4 + f / 3) % 3 != 0;
                    g[x, 5 + sag] = on ? lights[(x / 4) % 4] : 'G';
                }
            }
            for (int y = 10; y <= h - 4; y++)
            {
                var (a, b) = y == 10 ? (14, 25) : (y == 11 ? (11, 28) : (y == 12 ? (10, 29) : (9, 30)));
                for (int x = a; x <= b; x++) g[x, y] = y > h - 9 ? 'd' : 'D';
            }
            Fire(g, 11, 28, h - 7, 13, f);
            Logs(g, 11, 28, h - 5, f);
            for (int x = 0; x < w; x++) { g[x, h - 3] = 'S'; g[x, h - 2] = (x % 7 == 0) ? 'Q' : 's'; g[x, h - 1] = 's'; }
        }

        private static void Stove(PixelGrid g, int f)
        {
            int w = g.W;
            for (int y = 0; y <= 10; y++) for (int x = 11; x <= 16; x++) g[x, y] = x == 11 || x == 16 ? 'K' : (x == 12 ? 'h' : 'i');
            for (int x = 10; x <= 17; x++) g[x, 4] = 'j';
            Fill(g, 1, 11, w - 2, 12, 'j');
            for (int x = 1; x <= w - 2; x++) g[x, 11] = 'h';
            g[0, 12] = 'K'; g[w - 1, 12] = 'K';
            for (int y = 13; y <= 30; y++)
                for (int x = 3; x <= w - 4; x++)
                    g[x, y] = (x == 3 || x == w - 4) ? 'K' : (x == 4 ? 'h' : 'i');
            for (int x = 3; x <= w - 4; x++) { g[x, 13] = 'j'; g[x, 30] = 'j'; }
            foreach (var (rx, ry) in new[] { (6, 15), (w - 7, 15), (6, 28), (w - 7, 28) }) g[rx, ry] = 'h';
            for (int y = 16; y <= 26; y++)
                for (int x = 7; x <= w - 8; x++)
                    g[x, y] = (y == 16 || y == 26 || x == 7 || x == w - 8) ? 'o' : (y > 23 ? 'd' : 'D');
            for (int x = 8; x <= w - 9; x++) g[x, 16] = 'x';
            Fire(g, 8, w - 9, 23, 6.5, f, sparks: false);
            Logs(g, 8, w - 9, 24, f);
            g[13, 26] = 'o'; g[14, 26] = 'o';
            for (int x = 8; x <= w - 9; x++) g[x, 28] = 'j';
            g[13, 29] = 'x'; g[14, 29] = 'x';
            for (int y = 31; y <= 33; y++) { g[4, y] = 'j'; g[5, y] = 'i'; g[w - 6, y] = 'i'; g[w - 5, y] = 'j'; }
            for (int x = 3; x <= 6; x++) g[x, 34] = 'j';
            for (int x = w - 7; x <= w - 4; x++) g[x, 34] = 'j';
            for (int x = 6; x <= w - 7; x++) if (g[x, 35] == '.') g[x, 35] = 'z';
        }
    }
}
