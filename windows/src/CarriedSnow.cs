using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;

namespace SnowyCat
{
    /// Keeps the snow on a moving window glued to it. That snow is drawn once into a small window of
    /// its own, which is then simply moved each time Windows reports a new position, instead of
    /// redrawing the whole screen. It exists only while a window moves.
    internal sealed unsafe class CarriedSnow
    {
        public IntPtr Id { get; private set; }
        public bool Showing => window != null;
        public Action<IntPtr, Point> OnMove;
        private LayeredWindow window;
        private Size size;
        private Point last;
        private double lastMoved;
        private IntPtr hook;
        private Native.WinEventProc hookProc;       // kept so it isn't garbage collected
        private string signature = "";
        private int padX, baseY;

        public void Follow(TrackedWindow w)
        {
            if (w.Hwnd == Id) return;
            Stop();
            Id = w.Hwnd;
            size = w.Frame.Size;
            last = w.Frame.Location;
            lastMoved = U.Now;
            uint thread = Native.GetWindowThreadProcessId(w.Hwnd, out uint pid);
            hookProc = (h, ev, hwnd, idObject, idChild, t, time) => { if (hwnd == Id && idObject == 0) Step(); };
            hook = Native.SetWinEventHook(Native.EVENT_OBJECT_LOCATIONCHANGE, Native.EVENT_OBJECT_LOCATIONCHANGE,
                                          IntPtr.Zero, hookProc, pid, thread, Native.WINEVENT_OUTOFCONTEXT);
        }

        /// Also called from the frame timer, in case a notification was missed.
        /// Ends when the window has come to rest, changed size or gone away.
        public void Step()
        {
            if (Id == IntPtr.Zero) return;
            if (!Native.IsWindow(Id) || !(Bounds(Id) is Rectangle r) || r.Size != size) { Stop(); return; }
            double now = U.Now;
            if (r.Location != last) { last = r.Location; lastMoved = now; window?.MoveTo(last.X - padX, last.Y - baseY); OnMove?.Invoke(Id, last); }
            else if (now - lastMoved > 0.4) Stop();
        }

        private static Rectangle? Bounds(IntPtr h)
        {
            if (Native.DwmGetWindowAttribute(h, Native.DWMWA_EXTENDED_FRAME_BOUNDS, out Native.RECT r, 16) != 0 &&
                !Native.GetWindowRect(h, out r)) return null;
            return Displays.Rect(r);
        }

        /// Draws the snow of the followed window. Redrawn only when it grows or gets covered differently.
        public void Draw(List<CapSegment> all, bool visible)
        {
            if (Id == IntPtr.Zero) return;
            var segs = all.Where(s => s.Id == Id && s.Points.Count > 1).ToList();
            if (segs.Count == 0 || !visible) { window?.Hide(); signature = ""; return; }
            string sig = string.Join(";", segs.Select(s =>
                (int)(s.Points[0].X - s.Origin.X) + "," + (int)(s.Points[s.Points.Count - 1].X - s.Origin.X) + "," + (int)(s.Points.Average(p => p.H) * 5)));
            if (sig == signature) return;
            signature = sig;

            double scale = Displays.At(last.X + size.Width / 2.0, last.Y + 1).Scale;
            padX = 4;
            baseY = (int)Math.Ceiling(segs.Max(s => s.Points.Max(p => p.H))) + (int)Math.Ceiling(6 * scale);
            if (window == null) window = new LayeredWindow(clickThrough: true, topmost: true);
            window.Resize(size.Width + 2 * padX, baseY + (int)Math.Ceiling(8 * scale) + 2);
            window.Clear();
            foreach (var s in segs)
                ScreenSnow.DrawCap(window.Bits, window.Width, window.Height, s.Origin.X - padX, s.Origin.Y - baseY, scale, s);
            window.Present(last.X - padX, last.Y - baseY);
            window.Show();
        }

        public void ApplyCaptureExclusion() => window?.ApplyCaptureExclusion();

        public void Stop()
        {
            if (hook != IntPtr.Zero) Native.UnhookWinEvent(hook);
            hook = IntPtr.Zero;
            hookProc = null;
            Id = IntPtr.Zero;
            signature = "";
        }

        /// Called after the full-screen layer has drawn the snow again, so nothing blinks.
        public void HideIfDone()
        {
            if (Id != IntPtr.Zero || window == null) return;
            window.Dispose();
            window = null;
        }
    }
}
