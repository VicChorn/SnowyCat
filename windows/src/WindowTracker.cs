using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Text;

namespace SnowyCat
{
    // All geometry here is in screen pixels: origin top-left of the primary display, y down.

    internal struct CapPoint
    {
        public double X, H;
        public CapPoint(double x, double h) { X = x; H = h; }
    }

    /// A visible stretch of snow on top of one window.
    internal sealed class CapSegment
    {
        public IntPtr Id;
        public Point Origin;                    // the window's top-left corner
        public int EdgeY;                       // the window's top edge
        public List<CapPoint> Points;           // left → right, H = snow height in pixels
    }

    /// Snow accumulated on one window.
    /// A visible stretch of a window's top edge that a pet could stand on (screen pixels).
    internal struct Ledge
    {
        public IntPtr Id;
        public Rectangle Frame;       // the whole window
        public double X0, X1;
        public double Snow;           // average snow depth on it, pixels
    }

    /// A normal app window, front to back.
    internal struct TrackedWindow
    {
        public IntPtr Hwnd;
        public Rectangle Frame;
        public bool Maximized, Topmost;
        public int OccluderIndex;       // how many entries of `Occluders` are in front of it
    }

    /// How snow comes off a window.
    internal enum ShakeStyle { Chunks, Curtain, Clumps }

    internal static class Shake
    {
        public static string Title(ShakeStyle s) =>
            s == ShakeStyle.Chunks ? "Breaking chunks" : s == ShakeStyle.Curtain ? "Crumbling curtain" : "Soft clumps";

        /// Which columns come loose together, and after how many seconds. `dir`: which way the window was going.
        public static List<(double delay, int from, int to)> Pieces(ShakeStyle style, int n, double scale, int dir)
        {
            var res = new List<(double, int, int)>();
            double whole = Math.Min(1.1, 0.3 + n * 4 / scale / 1200);
            for (int i = 0; i < n;)
            {
                int w = Math.Max(1, (int)((style == ShakeStyle.Chunks ? U.Rand(5, 14) : style == ShakeStyle.Curtain ? 3 : n) * scale));
                int j = Math.Min(n, i + w);
                double q = (double)i / n;
                double delay = style == ShakeStyle.Chunks ? U.Rand(0, 0.4) : style == ShakeStyle.Curtain ? (dir >= 0 ? q : 1 - q) * whole + U.Rand(0, 0.06) : 0;
                res.Add((delay, i, j));
                i = j;
            }
            return res;
        }
    }

    /// How snow gathers. Each spot starts catching snow at its own moment, so it begins as scattered
    /// specks, grows into patches, joins into a thin layer and then into mounds. Full height is unchanged.
    internal static class SnowGrowth
    {
        /// 0..0.45: how much snow must have fallen before this spot (x in points) shows any.
        public static double Delay(double x, double seed) =>
            0.225 * (1 + 0.45 * Math.Sin(x / 7.3 + seed * 3.1) + 0.33 * Math.Sin(x / 19 + seed * 1.3) + 0.22 * Math.Sin(x / 47 + seed * 0.7));
        public static double Settled(double fill, double delay) => Math.Max(0, (fill - delay) / (1 - delay));
        /// Thinner than this (in points) isn't drawn.
        public const double Visible = 0.3;
    }

    internal sealed class WindowCap
    {
        public const int ColumnWidth = 4;
        public readonly IntPtr Id;
        public Rectangle Frame { get; private set; }
        public double[] Fill = new double[0];
        private double[] shape = new double[0];
        private double[] delay = new double[0];      // when each column starts to show snow
        public double[] Growth { get; private set; } = new double[0];
        public readonly List<(double t, Point p)> History = new List<(double, Point)>();
        public double ShakeCooldownUntil;
        public bool KnockOffRequested;
        public readonly List<(double at, int from, int to)> Loose = new List<(double, int, int)>();   // snow about to come off
        public int Dir = 1;                         // last sideways movement
        private readonly double seed = U.Rand(0, 100);

        public WindowCap(IntPtr id, Rectangle frame, double initialFill)
        {
            Id = id;
            Resize(frame);
            for (int i = 0; i < Fill.Length; i++) Fill[i] = initialFill;
        }

        public double AverageFill => Fill.Length == 0 ? 0 : Fill.Average();

        public void Resize(Rectangle f)
        {
            int n = Math.Max(3, f.Width / ColumnWidth);
            if (n != Fill.Length)
            {
                var old = Fill;
                Fill = new double[n];
                for (int i = 0; i < n; i++) Fill[i] = old.Length == 0 ? 0 : old[Math.Min(old.Length - 1, i * old.Length / n)];
            }
            bool widthChanged = f.Width != Frame.Width || shape.Length != n;
            Frame = f;
            if (widthChanged) RebuildShape();
        }

        private void RebuildShape()
        {
            int n = Fill.Length;
            double w = Frame.Width, cw = w / n;
            shape = new double[n];
            Growth = new double[n];
            delay = new double[n];
            for (int i = 0; i < n; i++)
            {
                double x = (i + 0.5) * cw;
                delay[i] = SnowGrowth.Delay(x, seed);
                double noise = 0.76 + 0.15 * Math.Sin(x / 41 + seed) + 0.06 * Math.Sin(x / 17 + seed * 2.1);
                // Taper towards the window corners.
                double d = Math.Min(x, w - x);
                double t = U.Clamp((d - 3) / 20, 0, 1);
                shape[i] = noise * Math.Pow(Math.Sin(t * Math.PI / 2), 0.8);
                Growth[i] = 1 + 0.4 * Math.Sin(x / 67 + seed * 0.6);
            }
        }

        /// The snow you can see on these columns, on average.
        public double MeanHeight(int from, int to, double maxDepth, double visible)
        {
            double sum = 0;
            for (int i = from; i < to; i++) { double h = Height(i, maxDepth); if (h >= visible) sum += h; }
            return sum / Math.Max(1, to - from);
        }

        public double Height(int i, double maxDepth) => SnowGrowth.Settled(Fill[i], delay[i]) * shape[i] * maxDepth;

        /// Interpolated snow height at screen x.
        public double HeightAt(double x, double maxDepth)
        {
            double cw = (double)Frame.Width / Fill.Length;
            double u = (x - Frame.Left) / cw - 0.5;
            int i0 = U.Clamp((int)Math.Floor(u), 0, Fill.Length - 1);
            int i1 = Math.Min(Fill.Length - 1, i0 + 1);
            double f = U.Clamp(u - i0, 0, 1);
            return Height(i0, maxDepth) * (1 - f) + Height(i1, maxDepth) * f;
        }

        public double ColumnX(int i) => Frame.Left + (i + 0.5) * Frame.Width / Fill.Length;
    }

    /// Looks at the windows on screen, keeps snow on each one, works out which parts can be seen,
    /// and notices when a window is shaken or closed.
    internal sealed class WindowTracker
    {
        /// The front-most window that moved (without changing size) in the last update.
        public TrackedWindow? Moved { get; private set; }
        public List<CapSegment> Segments { get; private set; } = new List<CapSegment>();
        /// Front-to-back frames of app windows (for full-screen detection), with "is maximized" (in the ordinary
        /// way: a window without any frame that fills the display is full screen, whatever it calls itself).
        public List<(Rectangle rect, bool maximized)> AppWindows { get; private set; } = new List<(Rectangle, bool)>();

        /// Visible window tops, for pets that climb (demo).
        public List<Ledge> Ledges { get; private set; } = new List<Ledge>();
        /// Normal app windows, front to back, for pets that nudge windows.
        public List<TrackedWindow> Windows { get; private set; } = new List<TrackedWindow>();

        /// Everything that can cover a window, front to back.
        public List<Rectangle> Occluders { get; private set; } = new List<Rectangle>();

        public Action<SnowBurst> OnBurst;

        private readonly Dictionary<IntPtr, WindowCap> caps = new Dictionary<IntPtr, WindowCap>();
        private readonly Dictionary<IntPtr, (WindowCap cap, double since)> stash = new Dictionary<IntPtr, (WindowCap, double)>();
        private readonly List<(WindowCap cap, double since)> pendingGone = new List<(WindowCap, double)>();
        private List<Rectangle> lastLayout = new List<Rectangle>();   // what the segments were worked out for
        private double lastBuild = -100, pendingGrowth;                // snow that fell since the last build
        private (bool, double) lastLook;
        private readonly uint ownPid = (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
        private readonly StringBuilder sb = new StringBuilder(256);

        public void KnockOffAll()
        {
            foreach (var c in caps.Values) c.KnockOffRequested = true;
        }

        private struct Win
        {
            public IntPtr Hwnd;
            public Rectangle Rect;
            public bool Tracked, Maximized, Frameless, Topmost;
        }

        private static readonly HashSet<string> shellClasses = new HashSet<string>
        {
            "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd",
        };

        private List<Win> ListWindows()
        {
            var list = new List<Win>();
            Native.EnumWindowsProc proc = (h, l) =>
            {
                if (!Native.IsWindowVisible(h) || Native.IsIconic(h)) return true;
                Native.GetWindowThreadProcessId(h, out uint pid);
                if (pid == ownPid) return true;   // our snow, pets and fireplace don't count
                if (Native.DwmGetWindowAttribute(h, Native.DWMWA_CLOAKED, out int cloaked, 4) == 0 && cloaked != 0) return true;
                int ex = Native.GetWindowLong(h, Native.GWL_EXSTYLE);
                if ((ex & Native.WS_EX_TRANSPARENT) != 0) return true;   // click-through overlays
                sb.Clear();
                Native.GetClassName(h, sb, sb.Capacity);
                string cls = sb.ToString();
                if (shellClasses.Contains(cls)) return true;
                Native.RECT r;
                if (Native.DwmGetWindowAttribute(h, Native.DWMWA_EXTENDED_FRAME_BOUNDS, out r, 16) != 0)
                    Native.GetWindowRect(h, out r);
                var rect = Displays.Rect(r);
                if (rect.Width <= 0 || rect.Height <= 0) return true;
                int style = Native.GetWindowLong(h, Native.GWL_STYLE);
                bool tool = (ex & Native.WS_EX_TOOLWINDOW) != 0 && (ex & Native.WS_EX_APPWINDOW) == 0;
                bool tracked = !tool && rect.Width >= 120 && rect.Height >= 60 &&
                               Native.GetWindowTextLength(h) > 0 && cls != "Windows.UI.Core.CoreWindow" && cls != "#32768";
                list.Add(new Win { Hwnd = h, Rect = rect, Tracked = tracked, Maximized = (style & Native.WS_MAXIMIZE) != 0, Frameless = (style & (Native.WS_CAPTION | Native.WS_THICKFRAME)) == 0,
                                   Topmost = (ex & Native.WS_EX_TOPMOST) != 0 });
                return true;
            };
            Native.EnumWindows(proc, IntPtr.Zero);
            GC.KeepAlive(proc);
            return list;
        }

        /// Returns true when any window moved, resized, appeared or disappeared.
        public bool Update(double now, double dt, Config config, double boost)
        {
            bool changed = false;
            var wins = ListWindows();
            var occluders = wins.Select(w => w.Rect).ToList();
            var tracked = new List<(Win w, int occluderIndex)>();
            for (int i = 0; i < wins.Count; i++) if (wins[i].Tracked) tracked.Add((wins[i], i));
            AppWindows = tracked.Select(t => (t.w.Rect, t.w.Maximized && !t.w.Frameless)).ToList();
            Windows = tracked.Select(t => new TrackedWindow { Hwnd = t.w.Hwnd, Frame = t.w.Rect, Maximized = t.w.Maximized, Topmost = t.w.Topmost, OccluderIndex = t.occluderIndex }).ToList();
            Occluders = occluders;

            // Update / create caps.
            Moved = null;
            var seen = new HashSet<IntPtr>();
            foreach (var (w, _) in tracked)
            {
                seen.Add(w.Hwnd);
                if (caps.TryGetValue(w.Hwnd, out var cap))
                {
                    if (cap.Frame != w.Rect)
                    {
                        changed = true;
                        if (Moved == null && cap.Frame.Size == w.Rect.Size)
                            Moved = new TrackedWindow { Hwnd = w.Hwnd, Frame = w.Rect, Maximized = w.Maximized, Topmost = w.Topmost };
                    }
                    cap.Resize(w.Rect);
                    DetectShake(cap, now, config);
                }
                else if (stash.TryGetValue(w.Hwnd, out var st))
                {
                    stash.Remove(w.Hwnd);
                    st.cap.Resize(w.Rect);
                    st.cap.History.Clear();
                    caps[w.Hwnd] = st.cap;
                    changed = true;
                }
                else if (TakePending(w.Hwnd) is WindowCap pending)
                {
                    pending.Resize(w.Rect);
                    pending.History.Clear();
                    caps[w.Hwnd] = pending;
                }
                else if (TakePendingReplacement(w.Rect) is WindowCap replaced)
                {
                    // The app swapped this window for a new one in the same place: keep the snow.
                    changed = true;
                    var c = new WindowCap(w.Hwnd, w.Rect, 0);
                    if (replaced.Fill.Length == c.Fill.Length) c.Fill = (double[])replaced.Fill.Clone();
                    else for (int i = 0; i < c.Fill.Length; i++) c.Fill[i] = replaced.AverageFill;
                    caps[w.Hwnd] = c;
                }
                else
                {
                    changed = true;
                    caps[w.Hwnd] = new WindowCap(w.Hwnd, w.Rect, 0);
                }
            }

            // Windows that went away: closed → the snow falls; minimised, hidden or on another
            // virtual desktop → it's kept for when the window comes back.
            var gone = caps.Keys.Where(k => !seen.Contains(k)).ToList();
            if (gone.Count > 0) changed = true;
            foreach (var id in gone)
            {
                pendingGone.Add((caps[id], now));
                caps.Remove(id);
            }
            bool mass = gone.Count >= 3;
            for (int i = pendingGone.Count - 1; i >= 0; i--)
            {
                var e = pendingGone[i];
                if (!mass && now - e.since <= 0.35) continue;
                pendingGone.RemoveAt(i);
                bool closed = !mass && !Native.IsWindow(e.cap.Id);
                if (!closed)
                {
                    stash[e.cap.Id] = (e.cap, now);
                }
                else if (config.snowOnWindows && e.cap.AverageFill > 0.05)
                {
                    var f = e.cap.Frame;
                    double column = (double)f.Width / e.cap.Fill.Length;
                    foreach (var p in Shake.Pieces(config.shakeStyle, e.cap.Fill.Length, ScaleAt(f), 1))
                    {
                        double depth = e.cap.MeanHeight(p.from, p.to, config.windowSnowDepth * ScaleAt(f), SnowGrowth.Visible * ScaleAt(f));
                        if (depth <= 0) continue;
                        OnBurst?.Invoke(new SnowBurst
                        {
                            Rect = new Rectangle((int)(f.Left + p.from * column), (int)(f.Top - depth), (int)((p.to - p.from) * column), (int)Math.Max(1, depth)),
                            Depth = depth, Style = config.shakeStyle, Delay = p.delay,
                        });
                    }
                }
            }
            foreach (var k in stash.Where(kv => now - kv.Value.since > 1800 || !Native.IsWindow(kv.Key)).Select(kv => kv.Key).ToList())
                stash.Remove(k);

            // Grow snow (only while it is snowing).
            if (config.fallingSnow)
            {
                double secondsToFull = 600 - 560 * config.accumulation;
                pendingGrowth += dt / secondsToFull * (0.5 + config.intensity) * boost;
            }

            // Nothing moved: snow grows so slowly that working it out once a second is plenty.
            bool shaken = caps.Values.Any(k => k.KnockOffRequested || k.Loose.Count > 0);
            var look = (config.snowOnWindows, config.windowSnowDepth);
            if (!changed && look == lastLook && now - lastBuild < (boost > 1 ? 0.1 : 1) &&
                !shaken && occluders.SequenceEqual(lastLayout)) return false;
            lastLayout = occluders;
            lastLook = look;
            lastBuild = now;
            if (pendingGrowth > 0)
            {
                foreach (var cap in caps.Values)
                    for (int i = 0; i < cap.Fill.Length; i++)
                        if (cap.Fill[i] < 1) cap.Fill[i] = Math.Min(1, cap.Fill[i] + pendingGrowth * cap.Growth[i]);
                pendingGrowth = 0;
            }

            // Visible segments (snow hidden behind windows in front).
            var result = new List<CapSegment>();
            var tops = new List<Ledge>();
            foreach (var (w, occluderIndex) in tracked)
            {
                if (!caps.TryGetValue(w.Hwnd, out var cap)) continue;
                double scale = ScaleAt(w.Rect);
                double maxDepth = config.windowSnowDepth * scale;
                var intervals = VisibleIntervals(w.Rect.Left, w.Rect.Right, w.Rect.Top, occluders, occluderIndex);
                // Pets only climb onto ordinary windows, never "always on top" ones or maximized ones.
                if (!w.Topmost && !w.Maximized)
                {
                    double snowDepth = config.snowOnWindows ? cap.AverageFill * maxDepth : 0;
                    foreach (var iv in intervals)
                        if (iv.Item2 - iv.Item1 > 40 * scale)
                            tops.Add(new Ledge { Id = w.Hwnd, Frame = w.Rect, X0 = iv.Item1, X1 = iv.Item2, Snow = snowDepth });
                }

                if (cap.KnockOffRequested && config.shakeStyle != ShakeStyle.Clumps)
                {
                    cap.KnockOffRequested = false;
                    if (cap.Loose.Count == 0)
                        foreach (var p in Shake.Pieces(config.shakeStyle, cap.Fill.Length, scale, cap.Dir)) cap.Loose.Add((now + p.delay, p.from, p.to));
                }
                if (cap.Loose.Count > 0) DropLoose(cap, now, config, maxDepth, intervals);

                if (cap.KnockOffRequested)
                {
                    cap.KnockOffRequested = false;
                    if (config.snowOnWindows)
                    {
                        double avg = cap.MeanHeight(0, cap.Fill.Length, maxDepth, SnowGrowth.Visible * scale);
                        if (avg > 0)
                            foreach (var iv in intervals)
                                OnBurst?.Invoke(new SnowBurst
                                {
                                    Rect = new Rectangle((int)iv.Item1, (int)(w.Rect.Top - avg), (int)(iv.Item2 - iv.Item1), (int)Math.Max(1, avg)),
                                    Depth = avg,
                                });
                    }
                    for (int i = 0; i < cap.Fill.Length; i++) cap.Fill[i] = 0;
                    continue;
                }

                if (!config.snowOnWindows || cap.AverageFill <= 0.01) continue;
                foreach (var iv in intervals)
                {
                    if (iv.Item2 - iv.Item1 <= 2) continue;
                    var pts = new List<CapPoint> { new CapPoint(iv.Item1, cap.HeightAt(iv.Item1, maxDepth)) };
                    for (int i = 0; i < cap.Fill.Length; i++)
                    {
                        double x = cap.ColumnX(i);
                        if (x > iv.Item1 && x < iv.Item2) pts.Add(new CapPoint(x, cap.Height(i, maxDepth)));
                    }
                    pts.Add(new CapPoint(iv.Item2, cap.HeightAt(iv.Item2, maxDepth)));

                    // Where a window in front cuts the snow, round it off instead of a vertical wall.
                    bool cutLeft = iv.Item1 > w.Rect.Left + 0.5, cutRight = iv.Item2 < w.Rect.Right - 0.5;
                    if (cutLeft || cutRight)
                    {
                        double soft = 14 * scale;
                        for (int k = 0; k < pts.Count; k++)
                        {
                            double f = 1;
                            if (cutLeft) f = Math.Min(f, SoftEnd((pts[k].X - iv.Item1) / soft));
                            if (cutRight) f = Math.Min(f, SoftEnd((iv.Item2 - pts[k].X) / soft));
                            pts[k] = new CapPoint(pts[k].X, pts[k].H * f);
                        }
                    }
                    result.Add(new CapSegment { Id = w.Hwnd, Origin = w.Rect.Location, EdgeY = w.Rect.Top, Points = pts });
                }
            }
            Segments = result;
            Ledges = tops;
            return changed || shaken;
        }

        /// How deep the snow is on a window (pixels), `x` pixels from its left edge.
        public double SnowDepth(IntPtr id, double x, Config c, double scale)
        {
            if (!c.snowOnWindows || !caps.TryGetValue(id, out var cap)) return 0;
            double h = cap.HeightAt(cap.Frame.Left + x, c.windowSnowDepth * scale);
            return h < SnowGrowth.Visible * scale ? 0 : h;
        }

        /// Lets go of the pieces whose moment has come.
        private void DropLoose(WindowCap cap, double now, Config config, double maxDepth, List<(double, double)> intervals)
        {
            double column = (double)cap.Frame.Width / cap.Fill.Length;
            cap.Loose.RemoveAll(p =>
            {
                if (now < p.at) return false;
                int to = Math.Min(p.to, cap.Fill.Length);
                if (p.from >= to) return true;
                // Only the columns that have snow, and how much there really is on them.
                double h = 0, visible = SnowGrowth.Visible * ScaleAt(cap.Frame);
                int first = p.from, last = to - 1;
                while (first < to && cap.Height(first, maxDepth) < visible) first++;
                while (last >= first && cap.Height(last, maxDepth) < visible) last--;
                for (int i = first; i <= last; i++) h += cap.Height(i, maxDepth) / (last - first + 1);
                double x0 = cap.Frame.Left + first * column, x1 = cap.Frame.Left + (last + 1) * column, mid = (x0 + x1) / 2;
                if (config.snowOnWindows && h > 0 && intervals.Any(iv => iv.Item1 <= mid && iv.Item2 >= mid))
                    OnBurst?.Invoke(new SnowBurst
                    {
                        Rect = new Rectangle((int)x0, (int)(cap.Frame.Top - h), (int)(x1 - x0), (int)Math.Max(1, h)),
                        Depth = h, Style = config.shakeStyle, Dir = cap.Dir,
                    });
                for (int i = p.from; i < to; i++) cap.Fill[i] = 0;
                return true;
            });
        }

        private static double ScaleAt(Rectangle r) => Displays.At(r.Left + r.Width / 2.0, r.Top + 1).Scale;

        private static double SoftEnd(double t)
        {
            double c = U.Clamp(t, 0, 1);
            return 0.06 + 0.94 * Math.Sin(c * Math.PI / 2);
        }

        private WindowCap TakePendingReplacement(Rectangle r)
        {
            int idx = pendingGone.FindIndex(e =>
                Math.Abs(e.cap.Frame.Left - r.Left) < 2 && Math.Abs(e.cap.Frame.Top - r.Top) < 2 && Math.Abs(e.cap.Frame.Width - r.Width) < 2);
            if (idx < 0) return null;
            var c = pendingGone[idx].cap;
            pendingGone.RemoveAt(idx);
            return c;
        }

        private WindowCap TakePending(IntPtr id)
        {
            int idx = pendingGone.FindIndex(e => e.cap.Id == id);
            if (idx < 0) return null;
            var c = pendingGone[idx].cap;
            pendingGone.RemoveAt(idx);
            return c;
        }

        /// Parts of [x0, x1] at height y not covered by any window in front.
        private static List<(double, double)> VisibleIntervals(double x0, double x1, int y, List<Rectangle> occluders, int count)
        {
            var ivs = new List<(double, double)> { (x0, x1) };
            for (int i = 0; i < count && ivs.Count > 0; i++)
            {
                var r = occluders[i];
                if (!(r.Top <= y + 1 && r.Bottom >= y - 3)) continue;
                var next = new List<(double, double)>();
                foreach (var iv in ivs)
                {
                    if (r.Right <= iv.Item1 || r.Left >= iv.Item2) { next.Add(iv); continue; }
                    if (r.Left > iv.Item1) next.Add((iv.Item1, r.Left));
                    if (r.Right < iv.Item2) next.Add((r.Right, iv.Item2));
                }
                ivs = next;
            }
            return ivs;
        }

        /// A shake = at least 3 direction reversals of 30+ points within ~0.9 s, with the mouse held.
        private void DetectShake(WindowCap cap, double now, Config config)
        {
            if (cap.History.Count > 0 && cap.History[cap.History.Count - 1].p.X != cap.Frame.Left)
                cap.Dir = cap.Frame.Left > cap.History[cap.History.Count - 1].p.X ? 1 : -1;
            cap.History.Add((now, cap.Frame.Location));
            cap.History.RemoveAll(h => now - h.t > 0.9);
            if (!config.shakeToKnockOff || !Native.LeftButtonDown || now <= cap.ShakeCooldownUntil || cap.History.Count <= 4) return;
            double amp = 30 * ScaleAt(cap.Frame);
            int rx = Reversals(cap.History.Select(h => (double)h.p.X).ToList(), amp);
            int ry = Reversals(cap.History.Select(h => (double)h.p.Y).ToList(), amp);
            if (Math.Max(rx, ry) >= 3)
            {
                cap.KnockOffRequested = true;
                cap.ShakeCooldownUntil = now + 1.0;
                cap.History.Clear();
            }
        }

        private static int Reversals(List<double> values, double amplitude)
        {
            if (values.Count == 0) return 0;
            double anchor = values[0];
            int dir = 0, count = 0;
            foreach (double v in values)
            {
                switch (dir)
                {
                    case 0:
                        if (Math.Abs(v - anchor) > amplitude) { dir = v > anchor ? 1 : -1; anchor = v; }
                        break;
                    case 1:
                        if (v > anchor) anchor = v;
                        else if (anchor - v > amplitude) { count++; dir = -1; anchor = v; }
                        break;
                    default:
                        if (v < anchor) anchor = v;
                        else if (v - anchor > amplitude) { count++; dir = 1; anchor = v; }
                        break;
                }
            }
            return count;
        }
    }
}
