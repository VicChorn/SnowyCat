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
        public ShakeStyle Style;
        public int Dir;             // which way it's thrown: -1, 0, 1
        public double Delay;        // seconds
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
        private enum Kind { Soft, Chunk, Crumb, Dust }
        private struct Clump { public double X0, Y0, Vx, Vy, T0, Life, Size, G, Height, Spin, Seed; public Kind Kind; }
        private readonly List<Clump> clumps = new List<Clump>();
        private readonly List<(double at, double x0, double x1, double amount)> landing = new List<(double, double, double, double)>();

        // Ground drift
        private const int GroundColumn = 4;
        private double[] groundFill, groundShape, groundGrowth, groundDelay;
        private double groundDrawnFill = -1;        // average fill of the drift on screen
        private double groundSeed;
        private double groundRedrawTimer;
        public bool MeltingGround { get; private set; }

        // Snow on windows
        private List<CapSegment> caps = new List<CapSegment>();
        private string capSignature = "";

        // Visibility (fades in and out)
        public bool WantVisible = true;
        private double opacity = 1;
        private bool screenshotHidden;
        private bool anythingDrawn;

        private static readonly Dictionary<int, uint[]> dots = new Dictionary<int, uint[]>();        // by size; flakes at size + 1000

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
            if (SnowLook.Apply(c)) dots.Clear();
            groundRedrawTimer = 0;
            capSignature = null;
            stillDirty = true;
        }

        public void SetScreenshotHidden(bool hidden)
        {
            screenshotHidden = hidden;
            window.SetOpacity(hidden ? (byte)0 : (byte)(opacity * 255));
        }

        // Snow on windows

        /// Redrawn only when windows move or the snow has grown by a fifth of a point.
        public void SetCaps(List<CapSegment> segments, double dt)
        {
            var sb = new System.Text.StringBuilder();
            foreach (var seg in segments)
            {
                if (seg.Points.Count == 0) continue;
                sb.Append(seg.EdgeY).Append(',').Append((int)seg.Points[0].X).Append(',').Append((int)seg.Points[seg.Points.Count - 1].X).Append(',');
                double sum = 0;
                foreach (var p in seg.Points) sum += p.H;
                sb.Append((int)(sum / seg.Points.Count / s * 5)).Append(';');
            }
            string sig = sb.ToString();
            if (sig == capSignature) return;
            capSignature = sig;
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
            groundDelay = new double[n];
            for (int i = 0; i < n; i++)
            {
                double x = i * GroundColumn / s;
                groundShape[i] = 0.64 + 0.2 * Math.Sin(x / 170 + seed) + 0.12 * Math.Sin(x / 53 + seed * 1.7) + 0.04 * Math.Sin(x / 23 + seed * 2.9);
                groundGrowth[i] = 1 + 0.5 * Math.Sin(x / 97 + seed * 0.7);
                groundDelay[i] = SnowGrowth.Delay(x, seed);
            }
        }

        /// How deep the snow along the bottom is (pixels), `x` pixels from the left.
        public double GroundDepthAt(double x, Config c, double scale)
        {
            if (!c.snowOnGround || groundDrawnFill < 0) return 0;
            int i = U.Clamp((int)Math.Round(x / GroundColumn), 0, groundFill.Length - 1);
            double h = SnowGrowth.Settled(groundFill[i], groundDelay[i]) * groundShape[i] * c.groundDepth * scale;
            return h < SnowGrowth.Visible * scale ? 0 : h;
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
            // Skip the redraw until the drift has changed by a visible amount.
            double total = 0;
            foreach (double f in groundFill) total += f;
            total /= groundFill.Length;
            if (Math.Abs(total - groundDrawnFill) * c.groundDepth < 0.2 && !MeltingGround) return;
            groundDrawnFill = total;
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
            groundDrawnFill = -1;      // local change: always redraw
        }

        public void MeltGround() { MeltingGround = true; }

        /// Local y of the drift's base: the top of the taskbar (or the bottom of the screen).
        private int GroundY => Screen.Work.Bottom - Screen.Bounds.Top;

        // Falling clumps

        public void Burst(SnowBurst b)
        {
            var r = new Rectangle(b.Rect.X - Screen.Bounds.Left, b.Rect.Y - Screen.Bounds.Top, b.Rect.Width, b.Rect.Height);
            if (r.Right <= 0 || r.Left >= W || r.Bottom <= 0 || r.Top >= H) return;
            if (b.Style != ShakeStyle.Clumps) { BreakOff(b, r); return; }
            double depthPts = b.Depth / s;
            int count = About(Math.Min(600, r.Width / s * depthPts / 10));
            double biggest = 4 + 8 * Math.Min(1, depthPts / 10);
            double now = U.Now;
            for (int i = 0; i < count; i++)
            {
                double angle = Math.PI / 2 + U.Rand(-0.45 * Math.PI, 0.45 * Math.PI);
                double speed = Math.Max(0, 70 + U.Rand(-55, 110)) * s;
                clumps.Add(new Clump
                {
                    X0 = U.Rand(r.Left, r.Right), Y0 = U.Rand(r.Top, r.Bottom),
                    Vx = Math.Cos(angle) * speed, Vy = -Math.Sin(angle) * speed,
                    T0 = now + U.Rand(0, 0.1), Life = U.Rand(2.5, 3.5), Size = U.Rand(3, biggest) * s, G = 1400 * s,
                });
            }
            // Some of it lands on the drift.
            double fallPts = Math.Max(1, (GroundY - r.Bottom) / s);
            double fall = Math.Sqrt(2 * fallPts / 1400);
            landing.Add((now + fall, Math.Max(0, r.Left), Math.Min(W, r.Right), Math.Min(0.35, depthPts / 60)));
        }

        /// A whole number that is `x` on average, so a little snow gives a few pieces and next to none gives none.
        private static int About(double x) => (int)(x + U.Rand(0, 1));

        /// One slab (chunks) or a pinch of crumbs (curtain): falls, then bursts into powder where it lands.
        /// As much falls as was lying there: thin snow only makes crumbs.
        private void BreakOff(SnowBurst b, Rectangle r)
        {
            double g = 800 * s, start = U.Now + b.Delay, midX = r.Left + r.Width / 2.0;
            int column = (int)(midX / GroundColumn);
            double floor = GroundY - (column >= 0 && column < groundFill.Length && Settings.C.snowOnGround ? groundFill[column] * 10 + 2 : 2) * s;
            double Landing(double y, double vy) => (-vy + Math.Sqrt(Math.Max(0, vy * vy + 2 * g * Math.Max(1, floor - y)))) / g;
            (double x, double t) Crumb(double x, double y, double vx, double vy, double size)
            {
                double t = Landing(y, vy);
                clumps.Add(new Clump { X0 = x, Y0 = y, Vx = vx, Vy = vy, T0 = start, Life = t, Size = size, G = g, Kind = Kind.Crumb });
                return (x + vx * t, t);
            }
            void Puff(double x, double spread, double t, int n, double min, double max)
            {
                for (int i = 0; i < n; i++)
                    clumps.Add(new Clump
                    {
                        X0 = x + U.Rand(-spread, spread), Y0 = floor - 2 * s, Vx = U.Rand(-85, 85) * s, Vy = -U.Rand(20, 160) * s,
                        T0 = start + t, Life = U.Rand(0.3, 0.8), Size = U.Rand(min, max) * s, G = g, Kind = Kind.Dust,
                    });
            }

            double landed = midX, time = 0, depth = b.Depth / s, plenty = Math.Min(1, depth / 11);     // 1: a good layer of snow
            if (b.Style == ShakeStyle.Chunks && depth > 3.5)
            {
                // A slab is never thinner than a third of its width: from thin snow it's a smaller one, not a thicker one.
                double width = Math.Min(r.Width, Math.Sqrt(r.Width * b.Depth / 0.3)), height = r.Width * b.Depth / width;
                double vx = (b.Dir * U.Rand(5, 50) + U.Rand(-30, 30)) * s, vy = -U.Rand(0, 30) * s, y = r.Top + r.Height / 2.0;
                time = Landing(y, vy);
                landed = midX + vx * time;
                clumps.Add(new Clump { X0 = midX, Y0 = y, Vx = vx, Vy = vy, T0 = start, Life = time, Size = width, G = g, Kind = Kind.Chunk,
                                       Height = height, Spin = U.Rand(-2.4, 2.4), Seed = U.Rand(0, 6) });
                for (int i = About(3 * plenty); i > 0; i--) Crumb(U.Rand(r.Left, r.Right), r.Bottom - 2 * s, U.Rand(-30, 30) * s, U.Rand(0, 30) * s, U.Rand(2, 5) * s);
                Puff(landed, width / 2, time, About(14 * plenty), 3, 3 + 5 * plenty);
            }
            else
            {
                int count = About(r.Width * b.Depth / 18 / s / s);
                for (int i = 0; i < count; i++)
                {
                    var c = Crumb(U.Rand(r.Left, r.Right), U.Rand(r.Top, r.Bottom), (b.Dir * 10 + U.Rand(-45, 45)) * s, U.Rand(-20, 40) * s, U.Rand(2, 3 + 5 * plenty) * s);
                    if (U.Rand(0, 1) < 0.25) Puff(c.x, 2 * s, c.t, 2, 2, 4);
                    landed = c.x; time = c.t;
                }
            }
            landing.Add((start + time, Math.Max(0, landed - r.Width / 2.0), Math.Min(W, landed + r.Width / 2.0), Math.Min(0.35, b.Depth / s / 60)));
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
                if (SnowLook.Pixels)
                {
                    bool near = f.Depth > 0.8;
                    DrawPixels(bits, x, y, SnowLook.Shape(near, f.SwayPhase / (2 * Math.PI), SizeScale, s), (near ? 0.95 : 0.75) * fade);
                    continue;
                }
                double a = f.Alpha * fade;
                if (a <= 0.01) continue;
                DrawDot(bits, x, y, f.Size * SizeScale * s, a, true);
            }
        }

        private void DrawClumps(uint* bits)
        {
            if (clumps.Count == 0) return;
            double now = U.Now;
            for (int i = clumps.Count - 1; i >= 0; i--)
            {
                var c = clumps[i];
                double age = now - c.T0;
                if (age > c.Life) { clumps.RemoveAt(i); continue; }
                if (age < 0) continue;
                double x = c.X0 + c.Vx * age, y = c.Y0 + c.Vy * age + 0.5 * c.G * age * age;
                if (c.Kind == Kind.Chunk) { DrawChunk(bits, x, y, c, age); continue; }
                if (y - c.Size > H) { clumps.RemoveAt(i); continue; }
                double a = c.Kind == Kind.Crumb ? 1 : 1 - U.Smoothstep(c.Life * 0.6, c.Life, age);
                DrawDot(bits, x, y, c.Size, a, false);
            }
        }

        /// A slab of snow, turning as it falls, shaded underneath.
        private void DrawChunk(uint* bits, double cx, double cy, Clump c, double age)
        {
            double hw = c.Size / 2, hh = c.Height / 2, r = U.Hypot(hw, hh) + 5 * s;
            double cos = Math.Cos(c.Spin * age), sin = Math.Sin(c.Spin * age);
            int x0 = Math.Max(0, (int)(cx - r)), x1 = Math.Min(W, (int)(cx + r) + 1), y0 = Math.Max(0, (int)(cy - r)), y1 = Math.Min(H, (int)(cy + r) + 1);
            if (x0 >= x1 || y0 >= y1) return;
            double fr = SnowLook.Fill[0], fg = SnowLook.Fill[1], fb = SnowLook.Fill[2];
            for (int y = y0; y < y1; y++)
            {
                uint* row = bits + (long)y * W;
                for (int x = x0; x < x1; x++)
                {
                    double dx = x + 0.5 - cx, dy = cy - y - 0.5;
                    double px = dx * cos + dy * sin, py = dy * cos - dx * sin;
                    if (Math.Abs(px) >= hw + 4.5 * s || Math.Abs(py) >= hh + 4.5 * s) continue;
                    double q = U.Clamp(px / hw, -1, 1);
                    double h = hh * Math.Sqrt(Math.Sqrt(1 - q * q)) * (0.85 + 0.15 * Math.Sin(px / s / 5 + c.Seed));
                    double d = Math.Min(h - Math.Abs(py), hw - Math.Abs(px)), a = U.Smoothstep(-0.5, 0.5, d);
                    double halo = 0.26 * U.Smoothstep(-4.5, 0.5, d / s) * (1 - a);      // to show on white
                    if (a + halo <= 0) continue;
                    double lit = U.Smoothstep(0.5, 4, (py + h) / s);
                    uint p = row[x];
                    double inv = 1 - a - halo;
                    uint na = (uint)(255 * (a + halo) + (p >> 24) * inv), nr = (uint)(fr * (0.84 + 0.16 * lit) * a + SnowLook.Deep[0] * 0.6 * halo + ((p >> 16) & 255) * inv);
                    uint ng = (uint)(fg * (0.88 + 0.12 * lit) * a + SnowLook.Deep[1] * 0.6 * halo + ((p >> 8) & 255) * inv), nb = (uint)(fb * (0.94 + 0.06 * lit) * a + SnowLook.Deep[2] * 0.6 * halo + (p & 255) * inv);
                    row[x] = (na << 24) | (nr << 16) | (ng << 8) | nb;
                }
            }
            dirty.Add(new Rectangle(x0, y0, x1 - x0, y1 - y0));
        }

        /// A flat speck or crystal with its corner at (x, y). It glides between pixels: snapped to whole ones it would visibly jump.
        private void DrawPixels(uint* bits, double x, double y, (int[] rows, int cell) shape, double alpha)
        {
            int n = shape.rows.Length, cell = shape.cell, d = n * cell;
            int x0 = Math.Max(0, (int)Math.Floor(x)), y0 = Math.Max(0, (int)Math.Floor(y));
            int x1 = Math.Min(W, (int)Math.Ceiling(x + d)), y1 = Math.Min(H, (int)Math.Ceiling(y + d));
            if (x0 >= x1 || y0 >= y1 || alpha <= 0.01) return;
            uint c = SnowLook.SpeckInk;
            double Filled(int cx, int cy) => cx >= 0 && cy >= 0 && cx < n && cy < n && (shape.rows[cy] >> cx & 1) != 0 ? 1 : 0;
            // How much of a pixel lies in the second of the two cells it can touch.
            (int a, int b, double wb) Split(double lo)
            {
                int a = (int)Math.Floor(lo / cell), b = (int)Math.Floor((lo + 1) / cell);
                return (a, b, a == b ? 0 : lo + 1 - b * cell);
            }
            for (int py = y0; py < y1; py++)
            {
                uint* row = bits + (long)py * W;
                var v = Split(py - y);
                for (int px = x0; px < x1; px++)
                {
                    var h = Split(px - x);
                    double cover = (Filled(h.a, v.a) * (1 - h.wb) + Filled(h.b, v.a) * h.wb) * (1 - v.wb) + (Filled(h.a, v.b) * (1 - h.wb) + Filled(h.b, v.b) * h.wb) * v.wb;
                    if (cover > 0) row[px] = Over(Scale(c, alpha * cover), row[px]);
                }
            }
            dirty.Add(new Rectangle(x0, y0, x1 - x0, y1 - y0));
        }

        /// `c` over `p`, two channels at a time.
        private static uint Over(uint c, uint p)
        {
            uint inv = 256 - (c >> 24);
            return c + (((p & 0xff00ff) * inv >> 8 & 0xff00ff) | ((p >> 8 & 0xff00ff) * inv & 0xff00ff00));
        }

        /// A soft flake or dot, premultiplied, blended over what's there.
        private void DrawDot(uint* bits, double cx, double cy, double diameter, double alpha, bool flake)
        {
            int d = U.Clamp((int)Math.Round(diameter * (flake ? SnowLook.Room : 1)), 2, 96), key = flake ? d + 1000 : d;
            if (!dots.TryGetValue(key, out var dot)) dots[key] = dot = flake ? SnowLook.Flake(d) : SnowLook.Dot(d);
            int x0 = (int)(cx - d / 2.0), y0 = (int)(cy - d / 2.0);
            int sx0 = Math.Max(0, -x0), sy0 = Math.Max(0, -y0);
            int sx1 = Math.Min(d, W - x0), sy1 = Math.Min(d, H - y0);
            if (sx0 >= sx1 || sy0 >= sy1) return;
            uint mul = (uint)(alpha * 256);
            for (int sy = sy0; sy < sy1; sy++)
            {
                uint* row = bits + (long)(y0 + sy) * W + x0;
                int drow = sy * d;
                for (int sx = sx0; sx < sx1; sx++)
                {
                    uint c = dot[drow + sx];
                    if (c == 0) continue;
                    // two channels at a time
                    c = ((c & 0xff00ff) * mul >> 8 & 0xff00ff) | ((c >> 8 & 0xff00ff) * mul & 0xff00ff00);
                    row[sx] = Over(c, row[sx]);
                }
            }
            dirty.Add(new Rectangle(x0 + sx0, y0 + sy0, sx1 - sx0, sy1 - sy0));
        }

        // The still layer: snow on windows + drift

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
            foreach (var seg in caps) DrawCap(st, W, H, Screen.Bounds.Left, Screen.Bounds.Top, s, seg);
            if (Settings.C.snowOnGround) DrawGround(st);
        }

        /// Fills a vertical run of one column, with a soft top pixel.
        private static void Column(uint* st, int W, int H, int x, double top, int bottom, uint colour)
        {
            if (x < 0 || x >= W || colour == 0) return;
            int y0 = (int)Math.Floor(top);
            double frac = 1 - (top - y0);
            for (int y = Math.Max(0, y0); y < Math.Min(H, bottom); y++)
                st[(long)y * W + x] = y == y0 ? Scale(colour, frac) : colour;
        }

        /// The thin outline: as thick on slopes as on the flat, with soft ends.
        private static void Line(uint* st, int W, int H, int x, double top, int bottom, double s, double slope)
        {
            uint ink = SnowLook.LineInk;
            if (ink == 0 || x < 0 || x >= W) return;
            double end = Math.Min(bottom, top + Math.Max(1, s * Math.Sqrt(1 + slope * slope)));
            for (int y = Math.Max(0, (int)Math.Floor(top)); y < Math.Min(H, end); y++)
            {
                double part = Math.Min(end, y + 1) - Math.Max(top, y);      // how much of this pixel the line covers
                uint* p = st + (long)y * W + x;
                *p = y < top ? Scale(ink, part) : Over(Scale(ink, part), *p);
            }
        }

        /// The soft halo above and (for windows) below one column of snow. Drawn last, only where it shows.
        private static void Halo(uint* st, int W, int H, int x, double top, int bottom, double s, double slope, bool below)
        {
            var halo = SnowLook.Halo;
            if (halo.Length == 0 || x < 0 || x >= W) return;
            double lean = s * Math.Sqrt(1 + slope * slope);         // on a slope the edge is nearer than straight down
            int y0 = (int)Math.Floor(top), reach = (int)Math.Ceiling(6 * lean);
            for (int y = Math.Min(H - 1, y0); y >= Math.Max(0, y0 - reach); y--)
            {
                int q = (int)((Math.Max(0, top - y - 0.5) / lean + 1) * 4);
                if (q >= halo.Length) break;
                uint* p = st + (long)y * W + x;
                *p = Over(*p, halo[q]);                             // under the soft top pixel
            }
            if (!below) return;
            for (int y = Math.Max(0, bottom); y < Math.Min(H, bottom + 7 * s); y++)
            {
                int q = (int)(Math.Max(0, (y - bottom + 0.5) / s - 1) * 4);
                if (q >= halo.Length) break;
                uint* p = st + (long)y * W + x;
                *p = Over(*p, halo[q]);
            }
        }

        /// Draws one window's snow into a w × h surface whose top-left corner is at (ox, oy) on the screen.
        public static void DrawCap(uint* st, int W, int H, int ox, int oy, double s, CapSegment seg)
        {
            var pts = seg.Points;
            if (pts.Count < 2) return;
            int edge = seg.EdgeY - oy;
            int maxTuck = (int)Math.Round(2 * s);
            int shadow = Math.Max(1, (int)Math.Round(1.5 * s));
            int x0 = (int)Math.Floor(pts[0].X) - ox;
            int x1 = (int)Math.Ceiling(pts[pts.Count - 1].X) - ox;
            if (x1 < 0 || x0 >= W || edge < -60 || edge > H + 60) return;
            int k = 0;
            for (int x = Math.Max(0, x0); x < Math.Min(W, x1); x++)
            {
                double gx = x + ox + 0.5;
                while (k < pts.Count - 2 && pts[k + 1].X < gx) k++;
                var a = pts[k]; var b = pts[k + 1];
                double t = b.X > a.X ? U.Clamp((gx - a.X) / (b.X - a.X), 0, 1) : 0;
                t = t * t * (3 - 2 * t);
                double h = a.H + (b.H - a.H) * t;
                if (h < SnowGrowth.Visible * s) continue;           // bare spots between the patches
                int tuck = Math.Min(maxTuck, (int)Math.Round(h * 0.5));
                // white snow from its top down into the window's top edge; a soft shadow under it
                Column(st, W, H, x, edge + tuck, edge + tuck + shadow, SnowLook.ShadowInk);
                Column(st, W, H, x, edge - h, edge + tuck, SnowLook.FillInk);
                double slope = b.X > a.X ? (b.H - a.H) / (b.X - a.X) : 0;
                Line(st, W, H, x, edge - h, edge + tuck, s, slope);
                Halo(st, W, H, x, edge - h, edge + tuck, s, slope, true);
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
                double h0 = SnowGrowth.Settled(groundFill[i0], groundDelay[i0]) * groundShape[i0];
                double h1 = SnowGrowth.Settled(groundFill[i1], groundDelay[i1]) * groundShape[i1];
                double h = (h0 + (h1 - h0) * t) * maxH;
                if (h < SnowGrowth.Visible * s) continue;
                double top = gy - h;
                Column(st, W, H, x, top - edge, (int)Math.Ceiling(top), SnowLook.ShadowInk);
                Column(st, W, H, x, top, Math.Min(H, gy + 2), SnowLook.FillInk);
                Line(st, W, H, x, top, Math.Min(H, gy + 2), s, (h1 - h0) * maxH / GroundColumn);
                Halo(st, W, H, x, top, gy, s, (h1 - h0) * maxH / GroundColumn, false);
            }
        }

        public void Dispose() => window.Dispose();
    }
}
