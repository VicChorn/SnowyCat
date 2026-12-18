using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;

namespace SnowyCat
{
    /// The pixel snowflake used for the tray icon (the .exe icon is made from the same drawing,
    /// see tools/make_icon.py).
    internal static class Icons
    {
        private static readonly string[] Flake =
        {
            "......X......",
            ".....XXX.....",
            "..X...X...X..",
            "...X..X..X...",
            "....X.X.X....",
            ".X...XXX...X.",
            "XXXXXXXXXXXXX",
            ".X...XXX...X.",
            "....X.X.X....",
            "...X..X..X...",
            "..X...X...X..",
            ".....XXX.....",
            "......X......",
        };

        private static PixelGrid grid;

        private static PixelGrid Grid
        {
            get
            {
                if (grid != null) return grid;
                var g = new PixelGrid(15, 15);
                g.Stamp(Flake, 1, 1);
                g.Outline("X", 'O');
                grid = g;
                return grid;
            }
        }

        private static readonly uint[] palette = PixelGrid.MakePalette(new Dictionary<char, uint>
        {
            ['X'] = 0xffffff, ['O'] = 0x2b4a7a,
        });

        public static unsafe Bitmap MakeBitmap(int size)
        {
            var bmp = new Bitmap(size, size, PixelFormat.Format32bppPArgb);
            var data = bmp.LockBits(new Rectangle(0, 0, size, size), ImageLockMode.WriteOnly, PixelFormat.Format32bppPArgb);
            // Render into a tight buffer, then copy row by row (the bitmap may pad its rows).
            var buf = new uint[size * size];
            fixed (uint* p = buf)
            {
                double scale = size / 15.0;
                int drawn = (int)Math.Ceiling(15 * scale);
                int off = (size - drawn) / 2;
                Grid.Render(p, size, size, off, off, scale, palette);
                for (int y = 0; y < size; y++)
                {
                    uint* row = (uint*)((byte*)data.Scan0 + (long)y * data.Stride);
                    for (int x = 0; x < size; x++) row[x] = p[y * size + x];
                }
            }
            bmp.UnlockBits(data);
            return bmp;
        }

        public static Icon Tray()
        {
            int size = System.Windows.Forms.SystemInformation.SmallIconSize.Width;
            if (size < 16) size = 16;
            using (var bmp = MakeBitmap(size))
            {
                // Convert to a normal ARGB bitmap: GetHicon keeps the transparency.
                using (var argb = new Bitmap(size, size, PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(argb)) g.DrawImageUnscaled(bmp, 0, 0);
                    return Icon.FromHandle(argb.GetHicon());
                }
            }
        }
    }
}
