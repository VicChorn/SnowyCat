using System;
using System.Windows.Forms;

namespace SnowyCat
{
    /// A borderless, per-pixel transparent window (a Win32 "layered" window) that never takes focus
    /// and never shows in the taskbar or Alt-Tab. Draw into `Bits` (premultiplied BGRA, top-down),
    /// then call `Present()`.
    ///
    /// Clicks go through fully transparent pixels by themselves; `clickThrough` makes the whole
    /// window ignore the mouse (falling snow).
    internal sealed unsafe class LayeredWindow : NativeWindow, IDisposable
    {
        private IntPtr memDC, bitmap, oldBitmap;
        public uint* Bits { get; private set; }
        public int Width { get; private set; }
        public int Height { get; private set; }
        public int X { get; private set; }
        public int Y { get; private set; }
        public bool Visible { get; private set; }
        public byte Opacity { get; private set; } = 255;

        private bool topmost;
        private bool pinnedLow;      // stays behind other windows (fireplace "on the desktop")
        private bool hasContent;

        /// Screen coordinates.
        public Action<int, int> LeftDown, LeftUp, MouseMoved, RightClick;
        public Action CaptureLost;

        public LayeredWindow(bool clickThrough, bool topmost)
        {
            this.topmost = topmost;
            int ex = Native.WS_EX_LAYERED | Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE;
            if (topmost) ex |= Native.WS_EX_TOPMOST;
            if (clickThrough) ex |= Native.WS_EX_TRANSPARENT;
            var cp = new CreateParams
            {
                Caption = "SnowyCat",
                Style = Native.WS_POPUP,
                ExStyle = ex,
                X = -32000, Y = -32000, Width = 1, Height = 1,
            };
            CreateHandle(cp);
            ApplyCaptureExclusion();
        }

        /// Keeps the window out of screenshots, screen recordings and screen sharing
        /// (Windows 10 version 2004 and later; older versions just show it).
        public static bool HideFromCapture = true;

        public void ApplyCaptureExclusion()
        {
            try { Native.SetWindowDisplayAffinity(Handle, HideFromCapture ? Native.WDA_EXCLUDEFROMCAPTURE : Native.WDA_NONE); }
            catch { }
        }

        /// Makes sure the drawing surface is w × h pixels (contents are cleared when the size changes).
        public void Resize(int w, int h)
        {
            w = Math.Max(1, w); h = Math.Max(1, h);
            if (w == Width && h == Height && bitmap != IntPtr.Zero) return;
            FreeBitmap();
            memDC = Native.CreateCompatibleDC(IntPtr.Zero);
            var bmi = new Native.BITMAPINFOHEADER
            {
                biSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(Native.BITMAPINFOHEADER)),
                biWidth = w,
                biHeight = -h,          // top-down
                biPlanes = 1,
                biBitCount = 32,
                biCompression = 0,
            };
            bitmap = Native.CreateDIBSection(memDC, ref bmi, 0, out IntPtr bits, IntPtr.Zero, 0);
            if (bitmap == IntPtr.Zero) throw new OutOfMemoryException("Could not create a drawing surface.");
            oldBitmap = Native.SelectObject(memDC, bitmap);
            Bits = (uint*)bits;
            Width = w; Height = h;
            hasContent = false;
        }

        public void Clear()
        {
            if (Bits == null) return;
            long n = (long)Width * Height;
            for (long i = 0; i < n; i++) Bits[i] = 0;
        }

        /// Sends the drawing to the screen at (x, y).
        public void Present(int x, int y)
        {
            X = x; Y = y;
            if (bitmap == IntPtr.Zero) return;
            var dst = new Native.POINT(x, y);
            var size = new Native.SIZE(Width, Height);
            var src = new Native.POINT(0, 0);
            var blend = new Native.BLENDFUNCTION
            {
                BlendOp = Native.AC_SRC_OVER, SourceConstantAlpha = Opacity, AlphaFormat = Native.AC_SRC_ALPHA,
            };
            Native.UpdateLayeredWindow(Handle, IntPtr.Zero, ref dst, ref size, memDC, ref src, 0, ref blend, Native.ULW_ALPHA);
            hasContent = true;
        }

        public void Present() => Present(X, Y);

        /// Moves the window without redrawing.
        public void MoveTo(int x, int y)
        {
            if (x == X && y == Y) return;
            X = x; Y = y;
            if (hasContent) Present(x, y);
        }

        /// Whole-window opacity (fades, hiding for a moment).
        public void SetOpacity(byte a)
        {
            if (a == Opacity) return;
            Opacity = a;
            if (hasContent) Present();
        }

        public void Show()
        {
            if (Visible) return;
            if (!hasContent) Present();
            Native.ShowWindow(Handle, Native.SW_SHOWNOACTIVATE);
            Visible = true;
            RaiseOrSink();
        }

        public void Hide()
        {
            if (!Visible) return;
            Native.ShowWindow(Handle, Native.SW_HIDE);
            Visible = false;
        }

        public void SetTopmost(bool value)
        {
            topmost = value;
            pinnedLow = !value;
            RaiseOrSink();
        }

        /// Topmost windows go back to the top of the "always on top" group (other apps' topmost
        /// windows and the taskbar can cover them); desktop-level ones sink just above the desktop.
        public void RaiseOrSink()
        {
            if (!Visible) return;
            const uint flags = Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_NOOWNERZORDER;
            if (topmost)
            {
                Native.SetWindowPos(Handle, Native.HWND_TOPMOST, 0, 0, 0, 0, flags);
            }
            else
            {
                Native.SetWindowPos(Handle, Native.HWND_NOTOPMOST, 0, 0, 0, 0, flags);
                IntPtr above = LowestNormalWindow();
                if (above != IntPtr.Zero && above != Handle)
                    Native.SetWindowPos(Handle, above, 0, 0, 0, 0, flags);
            }
        }

        /// Puts this window directly below another one.
        public void PlaceBelow(LayeredWindow other)
        {
            if (!Visible || other == null || !other.Visible) return;
            const uint flags = Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE | Native.SWP_NOOWNERZORDER;
            Native.SetWindowPos(Handle, other.Handle, 0, 0, 0, 0, flags);
        }

        /// The bottom-most visible app window above the desktop (we go just below it).
        private IntPtr LowestNormalWindow()
        {
            IntPtr lowest = IntPtr.Zero;
            var sb = new System.Text.StringBuilder(64);
            Native.EnumWindowsProc proc = (h, l) =>
            {
                if (h == Handle || !Native.IsWindowVisible(h) || Native.IsIconic(h)) return true;
                int ex = Native.GetWindowLong(h, Native.GWL_EXSTYLE);
                if ((ex & Native.WS_EX_TOPMOST) != 0) return true;
                sb.Clear();
                Native.GetClassName(h, sb, sb.Capacity);
                string cls = sb.ToString();
                if (cls == "Progman" || cls == "WorkerW") return false;   // reached the desktop
                lowest = h;
                return true;
            };
            Native.EnumWindows(proc, IntPtr.Zero);
            GC.KeepAlive(proc);
            return lowest;
        }

        private static readonly IntPtr arrow = Native.LoadCursor(IntPtr.Zero, Native.IDC_ARROW);

        protected override void WndProc(ref Message m)
        {
            switch (m.Msg)
            {
                case Native.WM_MOUSEACTIVATE:
                    m.Result = (IntPtr)Native.MA_NOACTIVATE;
                    return;
                case Native.WM_SETCURSOR:
                    // Our window class has no cursor of its own, so without this Windows keeps whatever
                    // pointer was showing before (often a resize arrow from a nearby window edge).
                    Native.SetCursor(arrow);
                    m.Result = (IntPtr)1;
                    return;
                case Native.WM_LBUTTONDOWN:
                    Native.SetCapture(Handle);
                    { var p = Native.Cursor; LeftDown?.Invoke(p.X, p.Y); }
                    return;
                case Native.WM_LBUTTONUP:
                    { var p = Native.Cursor; LeftUp?.Invoke(p.X, p.Y); }
                    Native.ReleaseCapture();     // after LeftUp: releasing sends WM_CAPTURECHANGED
                    return;
                case Native.WM_MOUSEMOVE:
                    { var p = Native.Cursor; MouseMoved?.Invoke(p.X, p.Y); }
                    return;
                case Native.WM_RBUTTONUP:
                    { var p = Native.Cursor; RightClick?.Invoke(p.X, p.Y); }
                    return;
                case Native.WM_CAPTURECHANGED:
                    CaptureLost?.Invoke();
                    break;
                case Native.WM_WINDOWPOSCHANGING:
                    if (pinnedLow)
                    {
                        // Don't let anything bring the desktop fireplace in front of app windows.
                        var wp = (Native.WINDOWPOS)System.Runtime.InteropServices.Marshal.PtrToStructure(m.LParam, typeof(Native.WINDOWPOS));
                        if ((wp.flags & Native.SWP_NOZORDER) == 0 && (wp.hwndInsertAfter == Native.HWND_TOP || wp.hwndInsertAfter == Native.HWND_TOPMOST))
                        {
                            wp.flags |= Native.SWP_NOZORDER;
                            System.Runtime.InteropServices.Marshal.StructureToPtr(wp, m.LParam, false);
                        }
                    }
                    break;
            }
            base.WndProc(ref m);
        }

        private void FreeBitmap()
        {
            if (memDC != IntPtr.Zero)
            {
                if (oldBitmap != IntPtr.Zero) Native.SelectObject(memDC, oldBitmap);
                Native.DeleteDC(memDC);
            }
            if (bitmap != IntPtr.Zero) Native.DeleteObject(bitmap);
            memDC = bitmap = oldBitmap = IntPtr.Zero;
            Bits = null;
            Width = Height = 0;
        }

        public void Dispose()
        {
            Hide();
            FreeBitmap();
            if (Handle != IntPtr.Zero) DestroyHandle();
        }
    }
}
