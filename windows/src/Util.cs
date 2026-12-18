using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;

namespace SnowyCat
{
    internal static class U
    {
        private static readonly Stopwatch clock = Stopwatch.StartNew();
        public static double Now => clock.Elapsed.TotalSeconds;

        public static readonly Random Rng = new Random();
        public static double Rand(double a, double b) => a + Rng.NextDouble() * (b - a);
        public static int RandInt(int a, int bInclusive) => Rng.Next(a, bInclusive + 1);
        public static bool Coin() => Rng.Next(2) == 0;
        public static T Pick<T>(IList<T> list) => list[Rng.Next(list.Count)];

        public static double Clamp(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);
        public static int Clamp(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);
        /// Rounds .5 away from zero (like Swift's `rounded()`).
        public static double R(double v) => Math.Round(v, MidpointRounding.AwayFromZero);
        public static double Smoothstep(double e0, double e1, double x)
        {
            double t = Clamp((x - e0) / (e1 - e0), 0, 1);
            return t * t * (3 - 2 * t);
        }
        public static double Hypot(double x, double y) => Math.Sqrt(x * x + y * y);
        /// Remainder with the sign of the dividend (like Swift's truncatingRemainder).
        public static double Rem(double a, double b) => a % b;
        /// Always-positive modulo.
        public static double Mod(double a, double b) { double r = a % b; return r < 0 ? r + b : r; }
    }

    /// One display: its full area, the area not covered by the taskbar, and its scale (1 = 96 dpi).
    internal sealed class Display
    {
        public IntPtr Handle;
        public Rectangle Bounds;
        public Rectangle Work;
        public double Scale = 1;
        public bool Primary;
    }

    internal static class Displays
    {
        private static List<Display> cached;
        private static double cachedAt = -100;

        public static List<Display> All
        {
            get
            {
                if (cached == null || U.Now - cachedAt > 2) Refresh();
                return cached;
            }
        }

        public static void Refresh()
        {
            var list = new List<Display>();
            Native.MonitorEnumProc proc = (IntPtr h, IntPtr hdc, ref Native.RECT r, IntPtr data) =>
            {
                var mi = new Native.MONITORINFO { cbSize = System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.MONITORINFO)) };
                if (!Native.GetMonitorInfo(h, ref mi)) return true;
                double scale = 1;
                try
                {
                    if (Native.GetDpiForMonitor(h, 0, out uint dx, out uint _) == 0 && dx > 0) scale = dx / 96.0;
                }
                catch { }
                list.Add(new Display
                {
                    Handle = h,
                    Bounds = Rect(mi.rcMonitor),
                    Work = Rect(mi.rcWork),
                    Scale = scale,
                    Primary = (mi.dwFlags & 1) != 0,
                });
                return true;
            };
            Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, proc, IntPtr.Zero);
            GC.KeepAlive(proc);
            if (list.Count == 0)
            {
                var b = System.Windows.Forms.Screen.PrimaryScreen;
                list.Add(new Display { Bounds = b.Bounds, Work = b.WorkingArea, Primary = true });
            }
            list.Sort((a, b) => a.Primary == b.Primary ? 0 : (a.Primary ? -1 : 1));
            cached = list;
            cachedAt = U.Now;
        }

        public static Display Primary => All[0];

        /// The display containing the point, or the nearest one.
        public static Display At(double x, double y)
        {
            Display best = null;
            double bestD = double.MaxValue;
            foreach (var d in All)
            {
                var r = d.Bounds;
                if (x >= r.Left && x < r.Right && y >= r.Top && y < r.Bottom) return d;
                double dx = Math.Max(Math.Max(r.Left - x, 0), x - r.Right);
                double dy = Math.Max(Math.Max(r.Top - y, 0), y - r.Bottom);
                double dist = dx * dx + dy * dy;
                if (dist < bestD) { bestD = dist; best = d; }
            }
            return best ?? All[0];
        }

        public static Rectangle Rect(Native.RECT r) => Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom);
    }
}
