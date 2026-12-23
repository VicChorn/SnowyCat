using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;

namespace SnowyCat
{
    /// A tiny pixel canvas: characters stand for palette colours, '.' is transparent.
    /// Shapes are rasterised onto whole pixels, then an outline pass gives the classic pixel-art look.
    internal sealed class PixelGrid
    {
        public readonly int W, H;
        public readonly char[] Px;

        public PixelGrid(int w, int h)
        {
            W = w; H = h;
            Px = new char[w * h];
            for (int i = 0; i < Px.Length; i++) Px[i] = '.';
        }

        private PixelGrid(PixelGrid other)
        {
            W = other.W; H = other.H;
            Px = (char[])other.Px.Clone();
        }

        public PixelGrid Copy() => new PixelGrid(this);

        public char this[int x, int y]
        {
            get => (x >= 0 && y >= 0 && x < W && y < H) ? Px[y * W + x] : '.';
            set { if (x >= 0 && y >= 0 && x < W && y < H) Px[y * W + x] = value; }
        }

        // Shapes (coordinates in pixels, y down; a pixel's centre is x + 0.5)

        public void Ellipse(double cx, double cy, double rx, double ry, char ch, int clipBottom = int.MaxValue)
        {
            int y0 = Math.Max(0, (int)(cy - ry - 1)), y1 = Math.Min(Math.Min(H - 1, (int)(cy + ry + 1)), clipBottom);
            int x0 = Math.Max(0, (int)(cx - rx - 1)), x1 = Math.Min(W - 1, (int)(cx + rx + 1));
            for (int y = y0; y <= y1; y++)
                for (int x = x0; x <= x1; x++)
                {
                    double dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
                    if (dx * dx + dy * dy <= 1) this[x, y] = ch;
                }
        }

        private static double Edge((double, double) p, (double, double) q, double x, double y) =>
            (q.Item1 - p.Item1) * (y - p.Item2) - (q.Item2 - p.Item2) * (x - p.Item1);

        public void Triangle((double, double) a, (double, double) b, (double, double) c, char ch)
        {
            int minX = Math.Max(0, (int)Math.Min(a.Item1, Math.Min(b.Item1, c.Item1)));
            int maxX = Math.Min(W - 1, (int)Math.Max(a.Item1, Math.Max(b.Item1, c.Item1)));
            int minY = Math.Max(0, (int)Math.Min(a.Item2, Math.Min(b.Item2, c.Item2)));
            int maxY = Math.Min(H - 1, (int)Math.Max(a.Item2, Math.Max(b.Item2, c.Item2)));
            for (int y = minY; y <= maxY; y++)
                for (int x = minX; x <= maxX; x++)
                {
                    double px = x + 0.5, py = y + 0.5;
                    double e1 = Edge(a, b, px, py), e2 = Edge(b, c, px, py), e3 = Edge(c, a, px, py);
                    if ((e1 >= 0 && e2 >= 0 && e3 >= 0) || (e1 <= 0 && e2 <= 0 && e3 <= 0)) this[x, y] = ch;
                }
        }

        /// A round-ended stroke through the points (e.g. a tail or a leg).
        public void Stroke(IList<(double, double)> pts, double r, char ch)
        {
            if (pts.Count < 2) return;
            for (int i = 0; i < pts.Count - 1; i++)
            {
                var (ax, ay) = pts[i];
                var (bx, by) = pts[i + 1];
                int steps = Math.Max(1, (int)(U.Hypot(bx - ax, by - ay) * 3));
                for (int s = 0; s <= steps; s++)
                {
                    double t = (double)s / steps;
                    Ellipse(ax + (bx - ax) * t, ay + (by - ay) * t, r, r, ch);
                }
            }
        }

        public void Stroke((double, double) a, (double, double) b, double r, char ch) =>
            Stroke(new[] { a, b }, r, ch);

        public void Rect(int x0, int y0, int x1, int y1, char ch)
        {
            for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) this[x, y] = ch;
        }

        /// Draws rows of characters with the top-left at (x, y); '.' and ' ' are skipped.
        public void Stamp(string[] rows, int x, int y)
        {
            for (int r = 0; r < rows.Length; r++)
                for (int c = 0; c < rows[r].Length; c++)
                {
                    char ch = rows[r][c];
                    if (ch != '.' && ch != ' ') this[x + c, y + r] = ch;
                }
        }

        /// Recolours a pixel, but only over the given colours (e.g. collar only where there is fur).
        public void Paint(int x, int y, char ch, string onlyOver)
        {
            if (onlyOver.IndexOf(this[x, y]) >= 0 && this[x, y] != '.') this[x, y] = ch;
        }

        /// Recolours an elliptical area, but only over the given colours (markings, chest patches).
        public void PaintEllipse(double cx, double cy, double rx, double ry, char ch, string onlyOver)
        {
            int y0 = Math.Max(0, (int)(cy - ry - 1)), y1 = Math.Min(H - 1, (int)(cy + ry + 1));
            int x0 = Math.Max(0, (int)(cx - rx - 1)), x1 = Math.Min(W - 1, (int)(cx + rx + 1));
            for (int y = y0; y <= y1; y++)
                for (int x = x0; x <= x1; x++)
                {
                    double dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
                    if (dx * dx + dy * dy <= 1 && onlyOver.IndexOf(this[x, y]) >= 0 && this[x, y] != '.') this[x, y] = ch;
                }
        }

        /// Adds an outline around every pixel whose colour is in `shape`.
        public void Outline(string shape, char ch = 'K')
        {
            var copy = (char[])Px.Clone();
            char At(int x, int y) => (x >= 0 && y >= 0 && x < W && y < H) ? copy[y * W + x] : '.';
            bool In(char c) => c != '.' && shape.IndexOf(c) >= 0;
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++)
                {
                    if (copy[y * W + x] != '.') continue;
                    if (In(At(x - 1, y)) || In(At(x + 1, y)) || In(At(x, y - 1)) || In(At(x, y + 1)))
                        Px[y * W + x] = ch;
                }
        }

        /// Mirror left↔right (side views face right; facing left uses this).
        /// A front paw pressed flat against the inside of the screen: arm, paw, big pad and three toe beans.
        public void ScreenPaw((double, double) p, (double, double) shoulder, char fur, char paw, char pad)
        {
            Stroke(shoulder, p, 2.8, 'K');
            Stroke(shoulder, p, 1.8, fur);
            Ellipse(p.Item1, p.Item2, 4.4, 4.2, 'K');
            Ellipse(p.Item1, p.Item2, 3.4, 3.2, paw);
            int x = (int)p.Item1, y = (int)p.Item2;
            Stamp(new[] { ".b.b.".Replace('b', pad), ".....", ".bbb.".Replace('b', pad), ".bbb.".Replace('b', pad) }, x - 2, y - 2);
            this[x - 3, y] = pad; this[x + 3, y] = pad;
        }

        public PixelGrid Leaning(int dir, int top, int neck)
        {
            // Tilts a front view's head: rows slide sideways, by three pixels at the ears down to one above the neck.
            if (dir == 0) return this;
            var o = Copy();
            for (int y = 0; y < Math.Min(neck, H); y++)
            {
                int d = dir * (y < top ? 3 : (y < (top + neck) / 2 ? 2 : 1));
                for (int x = 0; x < W; x++) o[x, y] = this[x - d, y];
            }
            return o;
        }

        public PixelGrid Flipped()
        {
            var o = new PixelGrid(W, H);
            for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) o.Px[y * W + x] = Px[y * W + (W - 1 - x)];
            return o;
        }

        // Drawing to the screen

        /// Draws the grid scaled up with hard pixel edges into a premultiplied BGRA buffer.
        /// `palette` maps characters (by code) to colours; 0 = transparent.
        public unsafe void Render(uint* dst, int dstW, int dstH, int offX, int offY, double scale, uint[] palette)
        {
            int outW = (int)Math.Ceiling(W * scale), outH = (int)Math.Ceiling(H * scale);
            var colX = new int[outW];
            for (int x = 0; x < outW; x++) colX[x] = Math.Min(W - 1, (int)(x / scale));
            for (int y = 0; y < outH; y++)
            {
                int dy = y + offY;
                if (dy < 0 || dy >= dstH) continue;
                int sy = Math.Min(H - 1, (int)(y / scale));
                uint* row = dst + (long)dy * dstW;
                int srow = sy * W;
                for (int x = 0; x < outW; x++)
                {
                    int dx = x + offX;
                    if (dx < 0 || dx >= dstW) continue;
                    char ch = Px[srow + colX[x]];
                    row[dx] = ch < palette.Length ? palette[ch] : 0;
                }
            }
        }

        /// A regular bitmap for the settings window.
        public Bitmap ToBitmap(uint[] palette, int scale)
        {
            var bmp = new Bitmap(W * scale, H * scale, PixelFormat.Format32bppPArgb);
            var data = bmp.LockBits(new Rectangle(0, 0, bmp.Width, bmp.Height), ImageLockMode.WriteOnly, PixelFormat.Format32bppPArgb);
            unsafe
            {
                // Rows may be padded: render row by row through the stride.
                for (int y = 0; y < bmp.Height; y++)
                {
                    uint* row = (uint*)((byte*)data.Scan0 + (long)y * data.Stride);
                    int sy = y / scale;
                    for (int x = 0; x < bmp.Width; x++)
                    {
                        char ch = Px[sy * W + x / scale];
                        row[x] = ch < palette.Length ? palette[ch] : 0;
                    }
                }
            }
            bmp.UnlockBits(data);
            return bmp;
        }

        /// Turns a character → 0xRRGGBB table into a lookup of premultiplied BGRA pixels.
        public static uint[] MakePalette(IDictionary<char, uint> colours, IDictionary<char, double> alpha = null)
        {
            var p = new uint[128];
            foreach (var kv in colours)
            {
                if (kv.Key >= 128) continue;
                double a = 1;
                if (alpha != null && alpha.TryGetValue(kv.Key, out double av)) a = av;
                uint r = (uint)(((kv.Value >> 16) & 255) * a), g = (uint)(((kv.Value >> 8) & 255) * a), b = (uint)((kv.Value & 255) * a);
                uint al = (uint)(255 * a);
                p[kv.Key] = (al << 24) | (r << 16) | (g << 8) | b;
            }
            return p;
        }
    }
}
