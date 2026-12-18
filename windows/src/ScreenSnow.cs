using System;
using System.Collections.Generic;
using System.Drawing;

namespace SnowyCat
{
    /// A clump of snow that falls off (shaken window, closed window, "Shake it all off").
    internal struct SnowBurst
    {
        public Rectangle Rect;      // screen pixels, where the snow was
        public double Depth;        // pixels
    }

    /// Everything snowy on one display: falling snow, snow on windows and the drift at the bottom,
    /// all drawn into one click-through transparent window.
    ///
    /// Performance: the snow on windows and the drift change rarely, so they live in a "still"
    /// layer. Each frame only the little squares where flakes were last time are restored from
    /// it, then the flakes are drawn again; the drawing loop stops when there is nothing moving.
    internal sealed unsafe class ScreenSnow : IDisposable
    {
        public readonly Display Screen;
        private readonly LayeredWindow window;
        private readonly int W, H;
        private readonly double s;                  // display scale (1 = 96 dpi)
        private readonly uint[] still;              // snow on windows + drift
        private bool stillDirty = true;
        private readonly List<Rectangle> dirty = new List<Rectangle>();
        private readonly List<Rectangle> drawn = new List<Rectangle>();

        // Falling snow
        private struct Flake
        {
            public double BaseX, BaseY, Speed, Size, Alpha, Depth, SwayAmp, SwayFreq, SwayPhase;
        }
        private readonly Flake[] flakes;
        public double TargetActive;
        public double SizeScale = 1, SpeedScale = 1, WindSpeed;
        private double activeCount, fallTime, windOffset;
        public const double FlakesPer1000 = 3400;
        public const double MaxBoost = 2.5;

        // Falling clumps
        private struct Clump { public double X0, Y0, Vx, Vy, T0, Life, Size; }
        private readonly List<Clump> clumps = new List<Clump>();
        private readonly List<(double at, double x0, double x1, double amount)> landing = new List<(double, double, double, double)>();

        // Ground drift
        private const int GroundColumn = 4;
        private double[] groundFill, groundShape, groundGrowth;
        private double groundSeed;
        private double groundRedrawTimer;
        public bool MeltingGround { get; private set; }

        // Snow on windows
        private List<CapSegment> caps = new List<CapSegment>();
        private string capSignature = "";
        private double capRedrawTimer;

        // Visibility (fades in and out)
        public bool WantVisible = true;
        private double opacity = 1;
        private bool screenshotHidden;
        private bool anythingDrawn;

        private static readonly Dictionary<int, byte[]> dots = new Dictionary<int, byte[]>();

        public ScreenSnow(Display d)
        {
            Screen = d;
            W = d.Bounds.Width; H = d.Bounds.Height;
            s = d.Scale;
            window = new LayeredWindow(clickThrough: true, topmost: true);
            window.Resize(W, H);
            still = new uint[W * H];

            double widthPts = W / s;
            int maxFlakes = (int)(widthPts / 1000 * FlakesPer1000 * MaxBoost);
            flakes = new Flake[Math.Max(500, maxFlakes)];
            var rng = new Random();
            for (int i = 0; i < flakes.Length; i++)
            {
                bool far = rng.NextDouble() < 0.7;
                double R(double a, double b) => a + rng.NextDouble() * (b - a);
                flakes[i] = new Flake
                {
                    BaseX = rng.NextDouble(), BaseY = rng.NextDouble(),
                    Speed = far ? R(32, 55) : R(60, 100),
                    Size = far ? R(3.5, 6) : R(7, 12),
                    Alpha = far ? R(0.4, 0.7) : R(0.75, 1),
                    Depth = far ? R(0.45, 0.6) : R(0.9, 1.1),
                    SwayAmp = far ? R(3, 8) : R(6, 16),
                    SwayFreq = R(0.5, 1.2),
                    SwayPhase = R(0, 2 * Math.PI),
                };
            }
            BuildGround();
            window.Present(d.Bounds.Left, d.Bounds.Top);
            window.Show();
        }

        public LayeredWindow Window => window;

        // Settings

        public void Apply(Config c, double boost)
        {
            double density = c.fallingSnow ? (3 + 42 * c.intensity) / 45 : 0;
            TargetActive = W / s / 1000 * FlakesPer1000 * density * Math.Min(boost, MaxBoost);
            SizeScale = 0.6 + 0.8 * c.flakeSize;
            SpeedScale = 0.85 + 0.4 * c.intensity;
            WindSpeed = c.wind * 60;
            groundRedrawTimer = 0;
            stillDirty = true;
        }

        public void SetScreenshotHidden(bool hidden)
        {
            screenshotHidden = hidden;
            window.SetOpacity(hidden ? (byte)0 : (byte)(opacity * 255));
        }

        // Snow on windows

        /// Redrawn right away when window positions change; slow growth is redrawn every 2 seconds.
        public void SetCaps(List<CapSegment> segments, double dt)
        {
            var sb = new System.Text.StringBuilder();
            foreach (var seg in segments)
            {
                if (seg.Points.Count == 0) continue;
                sb.Append(seg.EdgeY).Append(',').Append((int)seg.Points[0].X).Append(',').Append((int)seg.Points[seg.Points.Count - 1].X).Append(';');
            }
            string sig = sb.ToString();
            capRedrawTimer -= dt;
            if (sig == capSignature && capRedrawTimer > 0) return;
            capSignature = sig;
            capRedrawTimer = 2;
            caps = segments;
            stillDirty = true;
        }

        // Snow on the ground

        private void BuildGround()
        {
            int n = Math.Max(3, W / GroundColumn + 1);
            double seed = U.Rand(0, 100);
            groundSeed = seed;
            groundShape = new double[n];
            groundGrowth = new double[n];
            groundFill = new double[n];
            for (int i = 0; i < n; i++)
            {
                double x = i * GroundColumn / s;
                groundShape[i] = 0.64 + 0.2 * Math.Sin(x / 170 + seed) + 0.12 * Math.Sin(x / 53 + seed * 1.7) + 0.04 * Math.Sin(x / 23 + seed * 2.9);
                groundGrowth[i] = 1 + 0.5 * Math.Sin(x / 97 + seed * 0.7);
                groundFill[i] = 0.42;
            }
        }

        public void UpdateGround(Config c, double dt, double boost)
        {
            if (MeltingGround)
            {
                bool anyLeft = false;
                for (int i = 0; i < groundFill.Length; i++)
                {
                    groundFill[i] = Math.Max(0, groundFill[i] - dt * 0.6);
                    anyLeft |= groundFill[i] > 0;
                }
                MeltingGround = anyLeft;
            }
            else if (c.fallingSnow)
            {
                double rate = dt / (900 - 700 * c.accumulation) * (0.5 + c.intensity) * boost;
                for (int i = 0; i < groundFill.Length; i++)
                    if (groundFill[i] < 1) groundFill[i] = Math.Min(1, groundFill[i] + rate * groundGrowth[i]);
            }

            double now = U.Now;
            for (int i = landing.Count - 1; i >= 0; i--)
            {
                if (now < landing[i].at) continue;
                AddToGround(landing[i].x0, landing[i].x1, landing[i].amount);
                landing.RemoveAt(i);
            }

            groundRedrawTimer -= dt;
            if (groundRedrawTimer > 0 && !MeltingGround) return;
            groundRedrawTimer = 1;
            stillDirty = true;
        }

        private void AddToGround(double x0, double x1, double amount)
        {
            int i0 = Math.Max(0, (int)(x0 / GroundColumn)), i1 = Math.Min(groundFill.Length - 1, (int)(x1 / GroundColumn));
            if (i0 > i1) return;
            double span = Math.Max(1, i1 - i0);
            for (int i = i0; i <= i1; i++)
            {
                double t = (i - i0) / span;
                double hump = 0.35 + 0.65 * Math.Sin(t * Math.PI);
                groundFill[i] = Math.Min(1, groundFill[i] + amount * hump * (1 + 0.25 * Math.Sin(i / 9.0 + groundSeed)));
            }
            groundRedrawTimer = 0;
        }

        public void MeltGround() { MeltingGround = true; }

        /// Local y of the drift's base: the top of the taskbar (or the bottom of the screen).
        private int GroundY => Screen.Work.Bottom - Screen.Bounds.Top;

        // Falling clumps

        public void Burst(SnowBurst b)
        {
            var r = new Rectangle(b.Rect.X - Screen.Bounds.Left, b.Rect.Y - Screen.Bounds.Top, b.Rect.Width, b.Rect.Height);
            if (r.Right <= 0 || r.Left >= W || r.Bottom <= 0 || r.Top >= H) return;
            double depthPts = b.Depth / s;
            int count = (int)Math.Min(600, Math.Max(14, r.Width / s * depthPts / 10));
            double now = U.Now;
            for (int i = 0; i < count; i++)
            {
                double angle = Math.PI / 2 + U.Rand(-0.45 * Math.PI, 0.45 * Math.PI);
                double speed = Math.Max(0, 70 + U.Rand(-55, 110)) * s;
                clumps.Add(new Clump
                {
                    X0 = U.Rand(r.Left, r.Right), Y0 = U.Rand(r.Top, r.Bottom),
                    Vx = Math.Cos(angle) * speed, Vy = -Math.Sin(angle) * speed,
                    T0 = now + U.Rand(0, 0.1), Life = U.Rand(2.5, 3.5), Size = U.Rand(3, 12) * s,
                });
            }
            // Some of it lands on the drift.
            double fallPts = Math.Max(1, (GroundY - r.Bottom) / s);
            double fall = Math.Sqrt(2 * fallPts / 1400);
            landing.Add((now + fall, Math.Max(0, r.Left), Math.Min(W, r.Right), Math.Min(0.35, depthPts / 60)));
        }

        // Frames

        /// True while something moves or fades, so the caller keeps the frame timer fast.
        public bool NeedsFrames =>
            (WantVisible || opacity > 0) &&
            (activeCount >= 0.5 || TargetActive >= 0.5 && WantVisible || clumps.Count > 0 || landing.Count > 0 ||
             stillDirty || anythingDrawn || Math.Abs(opacity - (WantVisible ? 1 : 0)) > 0.001 || MeltingGround);

        public void Frame(double dt)
        {
            // Fade in/out (0.6 s)
            double targetOpacity = WantVisible ? 1 : 0;
            if (opacity != targetOpacity)
            {
                opacity = targetOpacity > opacity ? Math.Min(1, opacity + dt / 0.6) : Math.Max(0, opacity - dt / 0.6);
                if (!screenshotHidden) window.SetOpacity((byte)(opacity * 255));
                if (opacity > 0) window.Show();
            }
            if (opacity <= 0 && !WantVisible)
            {
                window.Hide();
                activeCount = 0;
                clumps.Clear();
                return;
            }

            double target = WantVisible ? Math.Min(TargetActive, flakes.Length) : 0;
            double delta = target - activeCount;
            activeCount += delta * Math.Min(1, dt * 1.5);
            if (Math.Abs(delta) < 1) activeCount = target;
            fallTime += dt * SpeedScale;
            windOffset += dt * WindSpeed;

            bool somethingToDraw = activeCount >= 0.5 || clumps.Count > 0;
            if (!somethingToDraw && !stillDirty && !anythingDrawn) return;

            fixed (uint* st = still)
            {
                uint* bits = window.Bits;
                if (stillDirty)
                {
                    RebuildStill(st);
                    Buffer.MemoryCopy(st, bits, (long)W * H * 4, (long)W * H * 4);
                    stillDirty = false;
                    dirty.Clear();
                }
                else
                {
                    foreach (var r in dirty)
                        for (int y = r.Top; y < r.Bottom; y++)
                        {
                            long o = (long)y * W + r.Left;
                            Buffer.MemoryCopy(st + o, bits + o, (long)r.Width * 4, (long)r.Width * 4);
                        }
                    dirty.Clear();
                }
                DrawFlakes(bits);
                DrawClumps(bits);
            }
            anythingDrawn = dirty.Count > 0;
            window.Present(Screen.Bounds.Left, Screen.Bounds.Top);
        }

        private void DrawFlakes(uint* bits)
        {
            int count = (int)Math.Ceiling(activeCount);
            if (count <= 0) return;
            double m = 30 * s;
            double FH = H + 2 * m, FW = W + 2 * m;
            for (int i = 0; i < count && i < flakes.Length; i++)
            {
                ref Flake f = ref flakes[i];
                double y = U.Mod(f.BaseY * FH + fallTime * f.Speed * s, FH) - m;
                double x = f.BaseX * FW + windOffset * f.Depth * s + f.SwayAmp * s * Math.Sin(fallTime * f.SwayFreq + f.SwayPhase);
                x = U.Mod(x, FW) - m;
                // Flakes beyond the active count fade out smoothly (intensity changes, snow stopping).
                double fade = U.Clamp((activeCount - i) / (0.15 * activeCount + 1), 0, 1);
                double a = f.Alpha * fade;
                if (a <= 0.01) continue;
                DrawDot(bits, x, y, f.Size * SizeScale * s, a);
            }
        }

        private void DrawClumps(uint* bits)
        {
            if (clumps.Count == 0) return;
            double now = U.Now;
            double g = 700 * s;
            for (int i = clumps.Count - 1; i >= 0; i--)
            {
                var c = clumps[i];
                double age = now - c.T0;
                if (age > c.Life) { clumps.RemoveAt(i); continue; }
                if (age < 0) continue;
                double x = c.X0 + c.Vx * age, y = c.Y0 + c.Vy * age + g * age * age;
                if (y - c.Size > H) { clumps.RemoveAt(i); continue; }
                double a = 1 - U.Smoothstep(c.Life * 0.6, c.Life, age);
                DrawDot(bits, x, y, c.Size, a);
            }
        }

        /// A soft round dot of white, premultiplied, blended over what's there.
        private void DrawDot(uint* bits, double cx, double cy, double diameter, double alpha)
        {
            int d = U.Clamp((int)Math.Round(diameter), 2, 64);
            byte[] dot = Dot(d);
            int x0 = (int)(cx - d / 2.0), y0 = (int)(cy - d / 2.0);
            int sx0 = Math.Max(0, -x0), sy0 = Math.Max(0, -y0);
            int sx1 = Math.Min(d, W - x0), sy1 = Math.Min(d, H - y0);
            if (sx0 >= sx1 || sy0 >= sy1) return;
            int mul = (int)(alpha * 256);
            for (int sy = sy0; sy < sy1; sy++)
            {
                uint* row = bits + (long)(y0 + sy) * W + x0;
                int drow = sy * d;
                for (int sx = sx0; sx < sx1; sx++)
                {
                    int a = (dot[drow + sx] * mul) >> 8;
                    if (a <= 0) continue;
                    uint p = row[sx];
                    int inv = 255 - a;
                    uint pa = p >> 24, pr = (p >> 16) & 255, pg = (p >> 8) & 255, pb = p & 255;
                    uint na = (uint)(a + pa * inv / 255);
                    uint nr = (uint)(a + pr * inv / 255);
                    uint ng = (uint)(a + pg * inv / 255);
                    uint nb = (uint)(a + pb * inv / 255);
                    row[sx] = (na << 24) | (nr << 16) | (ng << 8) | nb;
                }
            }
            dirty.Add(new Rectangle(x0 + sx0, y0 + sy0, sx1 - sx0, sy1 - sy0));
        }

        private static byte[] Dot(int d)
        {
            if (dots.TryGetValue(d, out var b)) return b;
            b = new byte[d * d];
            double r = d / 2.0;
            for (int y = 0; y < d; y++)
                for (int x = 0; x < d; x++)
                {
                    double dist = U.Hypot(x + 0.5 - r, y + 0.5 - r) / r;
                    b[y * d + x] = (byte)(255 * (1 - U.Smoothstep(0.35, 1.0, dist)));
                }
            dots[d] = b;
            return b;
        }

        // The still layer: snow on windows + drift

        private static readonly uint Fill = Premul(249, 251, 255, 1);
        private static readonly uint Shadow = Premul(107, 128, 168, 0.5);

        private static uint Premul(int r, int g, int b, double a)
        {
            uint A = (uint)(255 * a);
            return (A << 24) | ((uint)(r * a) << 16) | ((uint)(g * a) << 8) | (uint)(b * a);
        }

        private static uint Scale(uint c, double k)
        {
            if (k >= 1) return c;
            if (k <= 0) return 0;
            uint a = (uint)((c >> 24) * k), r = (uint)(((c >> 16) & 255) * k), g = (uint)(((c >> 8) & 255) * k), b = (uint)((c & 255) * k);
            return (a << 24) | (r << 16) | (g << 8) | b;
        }

        private void RebuildStill(uint* st)
        {
            for (long i = 0, n = (long)W * H; i < n; i++) st[i] = 0;
            foreach (var seg in caps) DrawCap(st, seg);
            if (Settings.C.snowOnGround) DrawGround(st);
        }

        /// Fills a vertical run of one column, with a soft top pixel.
        private void Column(uint* st, int x, double top, int bottom, uint colour)
        {
            if (x < 0 || x >= W) return;
            int y0 = (int)Math.Floor(top);
            double frac = 1 - (top - y0);
            for (int y = Math.Max(0, y0); y < Math.Min(H, bottom); y++)
                st[(long)y * W + x] = y == y0 ? Scale(colour, frac) : colour;
        }

        private void DrawCap(uint* st, CapSegment seg)
        {
            var pts = seg.Points;
            if (pts.Count < 2) return;
            int edge = seg.EdgeY - Screen.Bounds.Top;
            int tuck = (int)Math.Round(2 * s);
            int shadow = Math.Max(1, (int)Math.Round(1.5 * s));
            int x0 = (int)Math.Floor(pts[0].X) - Screen.Bounds.Left;
            int x1 = (int)Math.Ceiling(pts[pts.Count - 1].X) - Screen.Bounds.Left;
            if (x1 < 0 || x0 >= W || edge < -60 || edge > H + 60) return;
            int k = 0;
            for (int x = Math.Max(0, x0); x < Math.Min(W, x1); x++)
            {
                double gx = x + Screen.Bounds.Left + 0.5;
                while (k < pts.Count - 2 && pts[k + 1].X < gx) k++;
                var a = pts[k]; var b = pts[k + 1];
                double t = b.X > a.X ? U.Clamp((gx - a.X) / (b.X - a.X), 0, 1) : 0;
                t = t * t * (3 - 2 * t);
                double h = a.H + (b.H - a.H) * t;
                // white snow from its top down into the window's top edge; a soft shadow under it
                Column(st, x, edge + tuck, edge + tuck + shadow, Shadow);
                Column(st, x, edge - h, edge + tuck, Fill);
            }
        }

        private void DrawGround(uint* st)
        {
            int gy = GroundY;
            double maxH = Settings.C.groundDepth * s;
            int edge = Math.Max(1, (int)Math.Round(1.5 * s));
            int n = groundFill.Length;
            for (int x = 0; x < W; x++)
            {
                double u = (double)x / GroundColumn;
                int i0 = Math.Min(n - 1, (int)u), i1 = Math.Min(n - 1, i0 + 1);
                double t = u - i0;
                t = t * t * (3 - 2 * t);
                double h0 = groundFill[i0] * groundShape[i0], h1 = groundFill[i1] * groundShape[i1];
                double h = (h0 + (h1 - h0) * t) * maxH;
                if (h < 0.2) continue;
                double top = gy - h;
                Column(st, x, top - edge, (int)Math.Ceiling(top), Shadow);
                Column(st, x, top, Math.Min(H, gy + 2), Fill);
            }
        }

        public void Dispose() => window.Dispose();
    }
}
