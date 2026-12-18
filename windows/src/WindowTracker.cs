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
        public int EdgeY;                       // the window's top edge
        public List<CapPoint> Points;           // left → right, H = snow height in pixels
    }

    /// Snow accumulated on one window.
    internal sealed class WindowCap
    {
        public const int ColumnWidth = 4;
        public readonly IntPtr Id;
        public Rectangle Frame { get; private set; }
        public double[] Fill = new double[0];
        private double[] shape = new double[0];
        public double[] Growth { get; private set; } = new double[0];
        public readonly List<(double t, Point p)> History = new List<(double, Point)>();
        public double ShakeCooldownUntil;
        public bool KnockOffRequested;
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
            for (int i = 0; i < n; i++)
            {
                double x = (i + 0.5) * cw;
                double noise = 0.76 + 0.15 * Math.Sin(x / 41 + seed) + 0.06 * Math.Sin(x / 17 + seed * 2.1);
                // Taper towards the window corners.
                double d = Math.Min(x, w - x);
                double t = U.Clamp((d - 3) / 20, 0, 1);
                shape[i] = noise * Math.Pow(Math.Sin(t * Math.PI / 2), 0.8);
                Growth[i] = 1 + 0.4 * Math.Sin(x / 67 + seed * 0.6);
            }
        }

        public double Height(int i, double maxDepth) => Fill[i] * shape[i] * maxDepth;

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
        public List<CapSegment> Segments { get; private set; } = new List<CapSegment>();
        /// Front-to-back frames of app windows (for full-screen detection), with "is maximized".
        public List<(Rectangle rect, bool maximized)> AppWindows { get; private set; } = new List<(Rectangle, bool)>();

        public Action<SnowBurst> OnBurst;

        private readonly Dictionary<IntPtr, WindowCap> caps = new Dictionary<IntPtr, WindowCap>();
        private readonly Dictionary<IntPtr, (WindowCap cap, double since)> stash = new Dictionary<IntPtr, (WindowCap, double)>();
        private readonly List<(WindowCap cap, double since)> pendingGone = new List<(WindowCap, double)>();
        private bool isFirstUpdate = true;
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
            public bool Tracked, Maximized;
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
                list.Add(new Win { Hwnd = h, Rect = rect, Tracked = tracked, Maximized = (style & Native.WS_MAXIMIZE) != 0 });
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
            AppWindows = tracked.Select(t => (t.w.Rect, t.w.Maximized)).ToList();

            // Update / create caps.
            var seen = new HashSet<IntPtr>();
            foreach (var (w, _) in tracked)
            {
                seen.Add(w.Hwnd);
                if (caps.TryGetValue(w.Hwnd, out var cap))
                {
                    if (cap.Frame != w.Rect) changed = true;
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
                    caps[w.Hwnd] = new WindowCap(w.Hwnd, w.Rect, isFirstUpdate ? U.Rand(0.5, 0.8) : 0);
                }
            }
            isFirstUpdate = false;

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
                    double depth = config.windowSnowDepth * ScaleAt(e.cap.Frame) * e.cap.AverageFill;
                    var f = e.cap.Frame;
                    OnBurst?.Invoke(new SnowBurst { Rect = new Rectangle(f.Left, (int)(f.Top - depth), f.Width, (int)Math.Max(1, depth)), Depth = depth });
                }
            }
            foreach (var k in stash.Where(kv => now - kv.Value.since > 1800 || !Native.IsWindow(kv.Key)).Select(kv => kv.Key).ToList())
                stash.Remove(k);

            // Grow snow (only while it is snowing).
            if (config.fallingSnow)
            {
                double secondsToFull = 600 - 560 * config.accumulation;
                double rate = dt / secondsToFull * (0.5 + config.intensity) * boost;
                foreach (var cap in caps.Values)
                    for (int i = 0; i < cap.Fill.Length; i++)
                        if (cap.Fill[i] < 1) cap.Fill[i] = Math.Min(1, cap.Fill[i] + rate * cap.Growth[i]);
            }

            // Visible segments (snow hidden behind windows in front).
            var result = new List<CapSegment>();
            foreach (var (w, occluderIndex) in tracked)
            {
                if (!caps.TryGetValue(w.Hwnd, out var cap)) continue;
                double scale = ScaleAt(w.Rect);
                double maxDepth = config.windowSnowDepth * scale;
                var intervals = VisibleIntervals(w.Rect.Left, w.Rect.Right, w.Rect.Top, occluders, occluderIndex);

                if (cap.KnockOffRequested)
                {
                    cap.KnockOffRequested = false;
                    if (config.snowOnWindows)
                    {
                        double avg = cap.AverageFill * maxDepth;
                        if (avg > 0.5)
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
                    result.Add(new CapSegment { EdgeY = w.Rect.Top, Points = pts });
                }
            }
            Segments = result;
            return changed;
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
