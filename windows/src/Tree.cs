using System;
using System.Collections.Generic;
using System.Drawing;
using System.Windows.Forms;

namespace SnowyCat
{
    /// The Christmas tree: a draggable pixel-art tree with twinkling lights and a soft glow.
    /// Snow builds up on its branches while it snows; shake it (drag it quickly left and right),
    /// use "Shake it all off", or pick "Shake off the snow" from its menu, and the snow tumbles down.
    internal sealed unsafe class TreeController
    {
        private LayeredWindow window, glowWindow;
        private readonly Timer animTimer = new Timer { Interval = 280 };

        private TreeStyle? style;
        private double scale;
        private int frame;
        private double snow;                   // 0…4 (drawn level is the whole part)
        private string drawnKey = "";
        private bool active = true, covered;
        private (int mx, int my, int wx, int wy)? dragStart;
        private readonly List<(double t, int x)> dragHistory = new List<(double, int)>();
        private double shakeCooldown, wobbleStart = -10;

        /// Snow that falls off (screen pixels), dropped onto the drift by the overlay.
        public Action<SnowBurst> OnBurst;

        public TreeController()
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

        /// The tree's frame while it's on screen (pets nap under it).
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

        public void ApplyCaptureExclusion()
        {
            window?.ApplyCaptureExclusion();
            glowWindow?.ApplyCaptureExclusion();
        }

        /// Called from the overlay's update loop: snow builds up while it's snowing.
        public void Update(double dt, Config c, double boost)
        {
            if (window == null || !window.Visible || !c.fallingSnow || snow >= 4) return;
            double secondsToFull = 600 - 560 * c.accumulation;
            snow = Math.Min(4, snow + 4 * dt / secondsToFull * (0.5 + c.intensity) * boost);
            Draw(false);
        }

        /// Knocks all the snow off, with a little wobble.
        public void KnockOff()
        {
            if (window == null || !window.Visible || snow < 1) { snow = 0; Draw(false); return; }
            int level = (int)snow;
            snow = 0;
            wobbleStart = U.Now;
            Draw(false);
            double depth = level * 3 * scale / 4;
            OnBurst?.Invoke(new SnowBurst
            {
                Rect = new Rectangle(window.X + (int)(4 * scale), window.Y + (int)(6 * scale),
                                     window.Width - (int)(8 * scale), (int)(window.Height * 0.62)),
                Style = ShakeStyle.Clumps,
                Depth = depth,
            });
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
            bool show = c.christmasTree && active && !covered;
            if (!show)
            {
                window?.Hide();
                glowWindow?.Hide();
                animTimer.Stop();
                return;
            }
            if (window == null) MakeWindows();

            var probe = Displays.At(
                double.IsNaN(c.treeX) ? Displays.Primary.Work.Right - 2 : c.treeX + 1,
                double.IsNaN(c.treeY) ? Displays.Primary.Work.Bottom - 2 : c.treeY + 1);
            double newScale = Math.Max(1, U.R(c.treeSize * (window.Visible ? (Screen?.Scale ?? 1) : probe.Scale)));
            if (style != c.treeStyle || newScale != scale)
            {
                bool first = style == null;
                int oldCx = window.X + window.Width / 2, oldBottom = window.Y + window.Height;
                style = c.treeStyle;
                scale = newScale;
                int w = (int)Math.Ceiling(TreeArt.Width * scale), h = (int)Math.Ceiling(TreeArt.Height * scale);
                window.Resize(w, h);
                drawnKey = "";
                Draw(true);
                if (first)
                {
                    if (!double.IsNaN(c.treeX) && !double.IsNaN(c.treeY) && IsOnSomeScreen(new Rectangle((int)c.treeX, (int)c.treeY, w, h)))
                        window.Present((int)c.treeX, (int)c.treeY);
                    else
                        MoveToDefaultPosition();
                }
                else window.Present(oldCx - w / 2, oldBottom - h);
                LayoutGlow();
            }

            window.SetTopmost(c.treeOnTop);
            glowWindow.SetTopmost(c.treeOnTop);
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
            window = new LayeredWindow(clickThrough: false, topmost: Settings.C.treeOnTop);
            glowWindow = new LayeredWindow(clickThrough: true, topmost: Settings.C.treeOnTop);
            window.LeftDown = (x, y) => { dragStart = (x, y, window.X, window.Y); dragHistory.Clear(); };
            window.MouseMoved = (x, y) =>
            {
                if (dragStart is var d && d.HasValue && Native.LeftButtonDown)
                {
                    window.MoveTo(d.Value.wx + x - d.Value.mx, d.Value.wy + y - d.Value.my);
                    LayoutGlow();
                    DetectShake();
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
            if (window == null) return;
            int radius = (int)(TreeArt.Height * scale * 0.75);
            int size = radius * 2;
            if (glowWindow.Width != size)
            {
                glowWindow.Resize(size, size);
                DrawGlow(size);
            }
            glowWindow.Present(window.X + window.Width / 2 - radius, window.Y + (int)(window.Height * 0.45) - radius);
        }

        /// A soft golden radial glow (premultiplied).
        private void DrawGlow(int size)
        {
            uint* bits = glowWindow.Bits;
            double r = size / 2.0;
            for (int y = 0; y < size; y++)
                for (int x = 0; x < size; x++)
                {
                    double d = U.Hypot(x + 0.5 - r, y + 0.5 - r) / r;
                    if (d >= 1) { bits[y * size + x] = 0; continue; }
                    double a = d < 0.5 ? 0.2 + (0.07 - 0.2) * (d / 0.5) : 0.07 * (1 - (d - 0.5) / 0.5);
                    double R = 1, G = 0.82, B = 0.45;
                    uint A = (uint)(a * 255);
                    bits[y * size + x] = (A << 24) | ((uint)(R * a * 255) << 16) | ((uint)(G * a * 255) << 8) | (uint)(B * a * 255);
                }
        }

        /// Draws the current frame (only when it changed, or while wobbling).
        private void Draw(bool force)
        {
            if (window == null || style == null) return;
            int level = Math.Max(0, Math.Min(TreeArt.SnowStages, (int)(snow * 4)));
            double wob = U.Now - wobbleStart;
            int tilt = wob < 0.6 ? (int)U.R(Math.Sin(wob * 22) * (1 - wob / 0.6) * 3 * scale / 4) : 0;
            string key = style + "-" + frame + "-" + level + "-" + tilt;
            if (key == drawnKey && !force) return;
            drawnKey = key;
            window.Clear();
            TreeArt.Staged(style.Value, frame, level).Render(window.Bits, window.Width, window.Height, tilt, 0, scale, TreeArt.Palette(style.Value));
            if (window.Visible || force) window.Present();
        }

        // Lights (≈4 fps, only while shown)

        private void Step()
        {
            if (window == null || !window.Visible) return;
            frame = (frame + 1) % TreeArt.LightFrames;
            Draw(false);
            if (U.Now - wobbleStart < 0.6) { animTimer.Interval = 40; } else if (animTimer.Interval != 280) animTimer.Interval = 280;
            glowWindow.SetOpacity((byte)(255 * U.Rand(0.85, 1)));
        }

        // Shaking: drag it quickly left and right

        private void DetectShake()
        {
            double now = U.Now;
            dragHistory.Add((now, window.X));
            dragHistory.RemoveAll(h => now - h.t > 0.9);
            if (now < shakeCooldown || dragHistory.Count <= 4) return;
            double amp = 24 * (Screen?.Scale ?? 1);
            double anchor = dragHistory[0].x;
            int dir = 0, count = 0;
            foreach (var (_, x) in dragHistory)
            {
                switch (dir)
                {
                    case 0: if (Math.Abs(x - anchor) > amp) { dir = x > anchor ? 1 : -1; anchor = x; } break;
                    case 1: if (x > anchor) anchor = x; else if (anchor - x > amp) { count++; dir = -1; anchor = x; } break;
                    default: if (x < anchor) anchor = x; else if (x - anchor > amp) { count++; dir = 1; anchor = x; } break;
                }
            }
            if (count >= 3)
            {
                shakeCooldown = now + 1;
                dragHistory.Clear();
                KnockOff();
                animTimer.Interval = 40;
            }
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
            window.Present(work.Right - window.Width - (int)(140 * s), work.Bottom - (int)(10 * s) - window.Height);
            LayoutGlow();
            SavePosition();
        }

        private void SavePosition()
        {
            if (window == null) return;
            int x = window.X, y = window.Y;
            Settings.Update(c => { c.treeX = x; c.treeY = y; });
        }

        // Right-click menu

        private ContextMenuStrip menu;

        private void ShowMenu(int x, int y)
        {
            menu?.Dispose();
            menu = new ContextMenuStrip();
            foreach (TreeStyle st in Enum.GetValues(typeof(TreeStyle)))
            {
                var item = new ToolStripMenuItem(TreeArt.Title(st)) { Checked = Settings.C.treeStyle == st };
                var chosen = st;
                item.Click += (s, e) => Settings.Update(c => c.treeStyle = chosen);
                menu.Items.Add(item);
            }
            menu.Items.Add(new ToolStripSeparator());
            var shake = new ToolStripMenuItem("Shake off the snow") { Enabled = snow >= 1 };
            shake.Click += (s, e) => KnockOff();
            menu.Items.Add(shake);
            var front = new ToolStripMenuItem("Keep in front of windows") { Checked = Settings.C.treeOnTop };
            front.Click += (s, e) => Settings.Update(c => c.treeOnTop = !c.treeOnTop);
            menu.Items.Add(front);
            var hide = new ToolStripMenuItem("Hide tree");
            hide.Click += (s, e) => Settings.Update(c => c.christmasTree = false);
            menu.Items.Add(hide);
            menu.Show(new Point(x, y));
        }
    }
}
