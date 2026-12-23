using System;
using System.Collections.Generic;

namespace SnowyCat
{
    internal enum TreeStyle { Classic, Frosted }

    /// A pixel-art Christmas tree drawn in code (a line-by-line port of the Mac's TreeArt):
    /// four layers of branches, twinkling lights that chase round the tree, a glowing star, a garland
    /// and baubles. Snow settles on every upward-facing branch edge a few pixels at a time (stage 0 = none, 16 = thick).
    internal static class TreeArt
    {
        public const int Width = 36, Height = 50;
        public const int LightFrames = 8;

        public static string Title(TreeStyle s) => s == TreeStyle.Frosted ? "Frosted fir" : "Classic";

        private static readonly Dictionary<TreeStyle, uint[]> palettes = new Dictionary<TreeStyle, uint[]>();

        public static uint[] Palette(TreeStyle style)
        {
            if (palettes.TryGetValue(style, out var p)) return p;
            var d = new Dictionary<char, uint>
            {
                ['K'] = 0x13261b,
                ['G'] = 0x2f8a4e, ['g'] = 0x1f6b3d, ['H'] = 0x52b06a, ['F'] = 0x7fdc93,
                ['k'] = 0x6b4228, ['j'] = 0x4a2c1a,
                ['T'] = 0xc8323c, ['t'] = 0x92212b, ['U'] = 0xe8c15a,
                ['Y'] = 0xffd84a, ['y'] = 0xffa928, ['W'] = 0xffffff,
                ['O'] = 0xf2c44f, ['o'] = 0xc99a2e,
                ['r'] = 0xe8434f, ['b'] = 0x4a8fe8, ['w'] = 0xffffff,
                ['1'] = 0xff5a5a, ['2'] = 0xffd35a, ['3'] = 0x6ec8ff, ['4'] = 0xff8ad8, ['5'] = 0xfff6d8,
                ['6'] = 0x7a2a2a, ['7'] = 0x7a5e1a, ['8'] = 0x244a70, ['9'] = 0x6a2a5c, ['0'] = 0x7a7464,
                ['S'] = 0xf6f9ff, ['s'] = 0xcdd9ee,
            };
            if (style == TreeStyle.Frosted)
            {
                d['G'] = 0x4f8f86; d['g'] = 0x386c64; d['H'] = 0x8fcabd; d['F'] = 0xb6ecdc;
                d['T'] = 0xb07a4a; d['t'] = 0x7e532d; d['U'] = 0xe2c08a;
                d['O'] = 0xe6ecf5; d['o'] = 0xa9b6cc;
                d['b'] = 0xc0d4f0;
            }
            p = PixelGrid.MakePalette(d);
            palettes[style] = p;
            return p;
        }

        private static readonly (int x, int y)[] lights =
        {
            (16, 9), (20, 11),
            (13, 15), (18, 17), (23, 15), (15, 20),
            (11, 23), (16, 25), (21, 24), (25, 22), (19, 28),
            (9, 31), (14, 33), (20, 34), (25, 32), (29, 35), (12, 38), (23, 38), (17, 37),
        };

        private const string Foliage = "GgHF";
        private static bool IsFoliage(char c) => Foliage.IndexOf(c) >= 0;

        private static readonly Dictionary<string, PixelGrid> cache = new Dictionary<string, PixelGrid>();

        public const int SnowStages = 16;
        private static readonly Dictionary<string, PixelGrid> staged = new Dictionary<string, PixelGrid>();
        private static int cachedStage = -1;

        /// Between two of the five drawn snow levels, a scattered quarter of the new pixels at a time.
        public static PixelGrid Staged(TreeStyle style, int f, int stage)
        {
            int level = stage / 4, part = stage % 4;
            if (part == 0) return Grid(style, f, level);
            if (stage != cachedStage) { staged.Clear(); cachedStage = stage; }     // only this stage's light frames
            string key = style + "-" + f;
            if (staged.TryGetValue(key, out var cached)) return cached;
            var g = Grid(style, f, level).Copy();
            var next = Grid(style, f, level + 1);
            for (int y = 0; y < Height; y++)
                for (int x = 0; x < Width; x++)
                    if ((x * 7 + y * 5 + x * y) % 4 < part) g[x, y] = next[x, y];
            staged[key] = g;
            return g;
        }

        public static PixelGrid Grid(TreeStyle style, int f, int level)
        {
            string key = style + "-" + f + "-" + level;
            if (cache.TryGetValue(key, out var cached)) return cached;
            var g = new PixelGrid(Width, Height);
            double cx = 18;

            // Pot and trunk
            g.Rect(16, 40, 19, 43, 'k');
            g.Rect(19, 40, 19, 43, 'j');
            for (int y = 43; y <= 48; y++)
            {
                double inset = (y - 43) * 0.5;
                int x0 = (int)U.R(cx - 8 + inset), x1 = (int)U.R(cx + 7 - inset);
                for (int x = x0; x <= x1; x++) g[x, y] = x > (int)cx + 3 ? 't' : 'T';
            }
            for (int x = 10; x <= 25; x++) g[x, 43] = 'U';
            for (int x = 11; x <= 24; x++) g[x, 44] = x > 21 ? 'o' : 'U';

            // Branches: four layers, bottom first so each layer's scalloped hem overlaps the one below.
            var tiers = new (double apex, double bottom, double half)[] { (22, 40, 16.5), (15, 31, 13), (9, 23, 10), (4, 15, 7) };
            foreach (var t in tiers)
            {
                for (int y = (int)t.apex; y <= (int)t.bottom; y++)
                {
                    double k = (y - t.apex) / (t.bottom - t.apex);
                    double half = 0.8 + k * t.half;
                    int x0 = (int)U.R(cx - half), x1 = (int)U.R(cx + half) - 1;
                    if (x0 > x1) continue;
                    for (int x = x0; x <= x1; x++)
                    {
                        if (y == (int)t.bottom && (x - x0) % 3 == 2) continue;
                        double rel = x + 0.5 - cx;
                        g[x, y] = rel > half * 0.25 ? 'g' : 'G';
                    }
                    if (x0 + 1 <= x1) g[x0, y] = 'H';
                }
            }

            // Snow on every upward-facing branch edge.
            if (level > 0)
            {
                var tops = new List<(int x, int y)>();
                for (int x = 0; x < Width; x++)
                    for (int y = 1; y < Height; y++)
                        if (IsFoliage(g[x, y]) && !IsFoliage(g[x, y - 1]) && g[x, y - 1] != 'S') tops.Add((x, y));
                int thick = level >= 3 ? 2 : 1;
                foreach (var (x, y) in tops)
                {
                    if (level == 1 && x % 2 == 1) continue;
                    for (int d = 0; d < thick; d++)
                        if (IsFoliage(g[x, y + d])) g[x, y + d] = (d == thick - 1 && thick > 1) ? 's' : 'S';
                }
                if (level >= 4)
                {
                    var set = new HashSet<(int, int)>(tops);
                    foreach (var (x, y) in tops)
                        if (set.Contains((x - 1, y)) && set.Contains((x + 1, y)) && g[x, y - 1] == '.') g[x, y - 1] = 'S';
                }
            }

            // Garland: beads sweeping across the lower three layers.
            foreach (var (y0, y1, x0, x1) in new[] { (13, 17, 13, 24), (20, 25, 10, 27), (28, 34, 7, 30) })
            {
                for (int x = x0; x <= x1; x++)
                {
                    double t = (double)(x - x0) / (x1 - x0);
                    int y = (int)U.R(y0 + (y1 - y0) * t + Math.Sin(t * Math.PI) * 1.5);
                    if (IsFoliage(g[x, y])) g[x, y] = x % 2 == 0 ? 'O' : 'o';
                }
            }

            // Baubles
            foreach (var (x, y, c) in new[] { (12, 27, 'r'), (24, 19, 'b'), (21, 30, 'r'), (10, 36, 'b'), (27, 37, 'r'), (17, 13, 'b') })
            {
                string row = new string(c, 2);
                g.Stamp(new[] { row, row }, x, y);
                g[x, y] = 'w';
            }

            g.Outline(Foliage + "SskjTtUOo");

            // Lights chase round the tree, two of every three on at a time, lighting up the branches.
            char[] on = style == TreeStyle.Frosted ? new[] { '2', '5' } : new[] { '1', '2', '3', '4', '5' };
            var off = new Dictionary<char, char> { ['1'] = '6', ['2'] = '7', ['3'] = '8', ['4'] = '9', ['5'] = '0' };
            for (int i = 0; i < lights.Length; i++)
            {
                var l = lights[i];
                char colour = on[i % on.Length];
                bool lit = (i + f) % 3 != 0;
                if (lit)
                    foreach (var (dx, dy) in new[] { (-1, 0), (1, 0), (0, -1), (0, 1) })
                    {
                        char n = g[l.x + dx, l.y + dy];
                        if (n == 'G' || n == 'g' || n == 'H') g[l.x + dx, l.y + dy] = 'F';
                    }
                g[l.x, l.y] = lit ? colour : off[colour];
            }

            // The star, with a twinkle that comes and goes.
            g.Stamp(new[] { "..Y..", ".YYY.", "YYyYY", ".YyY.", "Y...Y" }, 16, 0);
            g.Outline("Yy");
            if (f % 4 == 0) { g[15, 1] = 'W'; g[21, 1] = 'W'; }
            if (f % 4 == 2) g[18, 0] = 'W';
            cache[key] = g;
            return g;
        }
    }
}
