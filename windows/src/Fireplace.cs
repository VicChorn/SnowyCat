using System;
using System.Drawing;
using System.Windows.Forms;

namespace SnowyCat
{
    /// Shows, animates and positions the fireplace, and plays its crackle.
    /// Drag it anywhere; right-click for options.
    internal sealed unsafe class FireplaceController
    {
        private LayeredWindow window, glowWindow;
        private readonly FireSound sound = new FireSound();
        private readonly Timer animTimer = new Timer { Interval = 111 };   // ≈ 9 fps

        private FireplaceStyle? style;
        private double scale;
        private FireplaceSprite sprite;
        private int frameIndex;
        private bool active = true;
        private bool covered;
        private bool screenshotHidden;

        private (int mx, int my, int wx, int wy)? dragStart;
        private double volumeBeforeMute = 0.35;

        public FireplaceController()
        {
            animTimer.Tick += (s, e) => Step();
            Settings.Changed += () => Apply(Settings.C);
            Apply(Settings.C);
        }

        public void SetActive(bool value)
        {
            if (value == active) return;
            active = value;
            Apply(Settings.C);
        }

        /// Hidden while a full-screen app covers its display.
        public void SetCovered(bool value)
        {
            if (value == covered) return;
            covered = value;
            Apply(Settings.C);
        }

        public Display Screen => window != null ? Displays.At(window.X + window.Width / 2.0, window.Y + window.Height - 2) : null;

        /// The fireplace's frame while it's on screen (pets nap next to it).
        public Rectangle? VisibleFrame =>
            window != null && window.Visible ? new Rectangle(window.X, window.Y, window.Width, window.Height) : (Rectangle?)null;

        public void ScreensChanged()
        {
            if (window == null) return;
            if (!IsOnSomeScreen(new Rectangle(window.X, window.Y, window.Width, window.Height))) MoveToDefaultPosition();
        }

        public void ResetPosition() => MoveToDefaultPosition();

        public void RaiseOrSink()
        {
            if (window == null || !window.Visible) return;
            window.RaiseOrSink();
            glowWindow?.PlaceBelow(window);
        }

        public void SetScreenshotHidden(bool hidden)
        {
            screenshotHidden = hidden;
            if (window == null) return;
            window.SetOpacity(hidden ? (byte)0 : (byte)255);
            glowWindow.SetOpacity(hidden ? (byte)0 : (byte)220);
        }

        public void ApplyCaptureExclusion()
        {
            window?.ApplyCaptureExclusion();
            glowWindow?.ApplyCaptureExclusion();
        }

        // Settings

        private bool applying;

        private void Apply(Config c)
        {
            if (applying) return;     // saving the position below triggers another settings change
            applying = true;
            try { ApplyInner(c); }
            finally { applying = false; }
        }

        private void ApplyInner(Config c)
        {
            bool show = c.fireplace && active && !covered;
            sound.Update(c.fireplace && active, c.fireplaceVolume);
            if (!show)
            {
                window?.Hide();
                glowWindow?.Hide();
                animTimer.Stop();
                return;
            }
            if (window == null) MakeWindows();

            var probe = Displays.At(
                double.IsNaN(c.fireplaceX) ? Displays.Primary.Work.Left + 1 : c.fireplaceX + 1,
                double.IsNaN(c.fireplaceY) ? Displays.Primary.Work.Bottom - 2 : c.fireplaceY + 1);
            double newScale = Math.Max(1, U.R(c.fireplaceSize * (window.Visible ? (Screen?.Scale ?? 1) : probe.Scale)));
            if (style != c.fireplaceStyle || newScale != scale)
            {
                bool first = style == null;
                int oldCx = window.X + window.Width / 2, oldBottom = window.Y + window.Height;
                style = c.fireplaceStyle;
                scale = newScale;
                sprite = FireplaceArt.Sprite(c.fireplaceStyle);
                frameIndex = Math.Min(frameIndex, sprite.Frames.Length - 1);
                int w = (int)Math.Ceiling(sprite.Width * scale), h = (int)Math.Ceiling(sprite.Height * scale);
                window.Resize(w, h);
                Draw();
                if (first)
                {
                    if (!double.IsNaN(c.fireplaceX) && !double.IsNaN(c.fireplaceY) &&
                        IsOnSomeScreen(new Rectangle((int)c.fireplaceX, (int)c.fireplaceY, w, h)))
                        window.Present((int)c.fireplaceX, (int)c.fireplaceY);
                    else
                        MoveToDefaultPosition();
                }
                else
                {
                    // Keep the bottom centre where it was.
                    window.Present(oldCx - w / 2, oldBottom - h);
                }
                LayoutGlow();
            }

            window.SetTopmost(c.fireplaceOnTop);
            glowWindow.SetTopmost(c.fireplaceOnTop);
            if (!window.Visible)
            {
                glowWindow.Show();
                window.Show();
            }
            RaiseOrSink();
            if (!animTimer.Enabled) animTimer.Start();
        }

        private void MakeWindows()
        {
            window = new LayeredWindow(clickThrough: false, topmost: Settings.C.fireplaceOnTop);
            glowWindow = new LayeredWindow(clickThrough: true, topmost: Settings.C.fireplaceOnTop);
            window.LeftDown = (x, y) => dragStart = (x, y, window.X, window.Y);
            window.MouseMoved = (x, y) =>
            {
                if (dragStart is var d && d.HasValue && Native.LeftButtonDown)
                {
                    window.MoveTo(d.Value.wx + x - d.Value.mx, d.Value.wy + y - d.Value.my);
                    LayoutGlow();
                }
            };
            window.LeftUp = (x, y) =>
            {
                if (dragStart != null) SavePosition();
                dragStart = null;
            };
            window.CaptureLost = () => { if (dragStart != null) SavePosition(); dragStart = null; };
            window.RightClick = (x, y) => ShowMenu(x, y);
        }

        private void LayoutGlow()
        {
            if (sprite == null) return;
            int radius = (int)(Math.Max(sprite.Width, sprite.Height) * scale * 1.1);
            int size = radius * 2;
            if (glowWindow.Width != size)
            {
                glowWindow.Resize(size, size);
                DrawGlow(size);
            }
            int fx = (int)(sprite.FireX * scale), fy = (int)(sprite.FireY * scale);
            glowWindow.Present(window.X + fx - radius, window.Y + fy - radius);
        }

        /// A soft orange radial glow (premultiplied).
        private void DrawGlow(int size)
        {
            uint* bits = glowWindow.Bits;
            double r = size / 2.0;
            for (int y = 0; y < size; y++)
                for (int x = 0; x < size; x++)
                {
                    double d = U.Hypot(x + 0.5 - r, y + 0.5 - r) / r;
                    double a, R, G, B;
                    if (d >= 1) { bits[y * size + x] = 0; continue; }
                    if (d < 0.45)
                    {
                        double t = d / 0.45;
                        a = 0.32 + (0.1 - 0.32) * t; R = 1; G = 0.55 + (0.45 - 0.55) * t; B = 0.2 + (0.15 - 0.2) * t;
                    }
                    else
                    {
                        double t = (d - 0.45) / 0.55;
                        a = 0.1 * (1 - t); R = 1; G = 0.45 - 0.05 * t; B = 0.15 - 0.05 * t;
                    }
                    uint A = (uint)(a * 255);
                    bits[y * size + x] = (A << 24) | ((uint)(R * a * 255) << 16) | ((uint)(G * a * 255) << 8) | (uint)(B * a * 255);
                }
        }

        private void Draw()
        {
            window.Clear();
            sprite.Frames[frameIndex].Render(window.Bits, window.Width, window.Height, 0, 0, scale, FireplaceArt.Palette);
        }

        // Animation (≈9 fps, only while shown)

        private void Step()
        {
            if (window == null || !window.Visible || sprite == null) return;
            // Mostly forward, sometimes a skip: avoids a visibly repeating loop.
            frameIndex = (frameIndex + (U.Rng.Next(5) == 0 ? 2 : 1)) % sprite.Frames.Length;
            Draw();
            window.Present();
            if (!screenshotHidden) glowWindow.SetOpacity((byte)(255 * U.Rand(0.82, 1)));
        }

        // Position

        private static bool IsOnSomeScreen(Rectangle r)
        {
            foreach (var d in Displays.All)
            {
                var i = Rectangle.Intersect(d.Bounds, r);
                if (i.Width > r.Width * 0.5 && i.Height > r.Height * 0.5) return true;
            }
            return false;
        }

        private void MoveToDefaultPosition()
        {
            if (window == null) return;
            var work = Displays.Primary.Work;
            double s = Displays.Primary.Scale;
            window.Present(work.Left + (int)(80 * s), work.Bottom - (int)(12 * s) - window.Height);
            LayoutGlow();
            SavePosition();
        }

        private void SavePosition()
        {
            if (window == null) return;
            int x = window.X, y = window.Y;
            Settings.Update(c => { c.fireplaceX = x; c.fireplaceY = y; });
        }

        // Right-click menu

        private ContextMenuStrip menu;

        private void ShowMenu(int x, int y)
        {
            menu?.Dispose();
            menu = new ContextMenuStrip();
            foreach (FireplaceStyle st in Enum.GetValues(typeof(FireplaceStyle)))
            {
                var item = new ToolStripMenuItem(FireplaceArt.Title(st)) { Checked = Settings.C.fireplaceStyle == st };
                var chosen = st;
                item.Click += (s, e) => Settings.Update(c => c.fireplaceStyle = chosen);
                menu.Items.Add(item);
            }
            menu.Items.Add(new ToolStripSeparator());
            var mute = new ToolStripMenuItem(Settings.C.fireplaceVolume > 0 ? "Mute crackle" : "Unmute crackle");
            mute.Click += (s, e) =>
            {
                if (Settings.C.fireplaceVolume > 0)
                {
                    volumeBeforeMute = Settings.C.fireplaceVolume;
                    Settings.Update(c => c.fireplaceVolume = 0);
                }
                else Settings.Update(c => c.fireplaceVolume = volumeBeforeMute);
            };
            menu.Items.Add(mute);
            var front = new ToolStripMenuItem("Keep in front of windows") { Checked = Settings.C.fireplaceOnTop };
            front.Click += (s, e) => Settings.Update(c => c.fireplaceOnTop = !c.fireplaceOnTop);
            menu.Items.Add(front);
            var hide = new ToolStripMenuItem("Hide fireplace");
            hide.Click += (s, e) => Settings.Update(c => c.fireplace = false);
            menu.Items.Add(hide);
            menu.Show(new Point(x, y));
        }
    }
}
