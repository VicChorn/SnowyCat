using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using Microsoft.Win32;

namespace SnowyCat
{
    /// The settings window. Every control writes straight into the settings, and refreshes itself
    /// when something else (the tray menu, the fireplace's right-click menu) changes them.
    internal sealed class SettingsForm : Form
    {
        private readonly OverlayController overlay;
        private readonly List<Action> refreshers = new List<Action>();
        private bool refreshing;
        private readonly Timer animTimer = new Timer { Interval = 280 };
        private int animFrame;
        private const int RowWidth = 470;

        private static readonly Color Muted = Color.FromArgb(105, 110, 125);
        private static readonly Color Accent = Color.FromArgb(52, 120, 220);

        public SettingsForm(OverlayController overlay)
        {
            this.overlay = overlay;
            Text = "SnowyCat";
            Icon = Icons.Tray();
            Font = new Font("Segoe UI", 9f);
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96f, 96f);
            ClientSize = new Size(540, 640);
            MinimumSize = new Size(480, 460);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.White;
            ShowInTaskbar = true;

            var tabs = new TabControl { Dock = DockStyle.Fill, Padding = new Point(14, 5) };
            tabs.TabPages.Add(SnowTab());
            tabs.TabPages.Add(FireplaceTab());
            tabs.TabPages.Add(TreeTab());
            tabs.TabPages.Add(LightsTab());
            tabs.TabPages.Add(PetsTab());
            tabs.TabPages.Add(GeneralTab());
            Controls.Add(tabs);
            Controls.Add(Header());

            animTimer.Tick += (s, e) => { animFrame++; foreach (var a in animations) a(); };
            Settings.Changed += OnSettingsChanged;
            FormClosed += (s, e) => { Settings.Changed -= OnSettingsChanged; animTimer.Dispose(); };
            VisibleChanged += (s, e) => animTimer.Enabled = Visible;
            RefreshAll();
        }

        private void OnSettingsChanged()
        {
            if (!IsDisposed) RefreshAll();
        }

        private void RefreshAll()
        {
            refreshing = true;
            try { foreach (var r in refreshers) r(); }
            finally { refreshing = false; }
        }

        // Header with the big switches

        private Control Header()
        {
            var p = new Panel { Dock = DockStyle.Top, Height = 92, BackColor = Color.FromArgb(236, 243, 252), Padding = new Padding(16, 10, 16, 8) };
            var logo = new PictureBox { Image = Icons.MakeBitmap(48), SizeMode = PictureBoxSizeMode.Zoom, Size = new Size(44, 44), Location = new Point(16, 12), BackColor = Color.FromArgb(60, 98, 160) };
            var title = new Label { Text = "SnowyCat", Font = new Font("Segoe UI", 15f, FontStyle.Bold), AutoSize = true, Location = new Point(70, 8) };
            var sub = new Label { Text = "Cozy winter for your desktop", ForeColor = Muted, AutoSize = true, Location = new Point(72, 38) };
            var pause = new Button { AutoSize = true, Location = new Point(16, 60), FlatStyle = FlatStyle.System };
            pause.Click += (s, e) => Settings.Update(c => c.paused = !c.paused);
            refreshers.Add(() => pause.Text = Settings.C.paused ? "▶  Resume" : "❚❚  Pause");
            var bury = new Button { Text = "Bury my desktop", AutoSize = true, Location = new Point(120, 60), FlatStyle = FlatStyle.System };
            bury.Click += (s, e) => overlay.BuryDesktop();
            var shake = new Button { Text = "Shake it all off", AutoSize = true, Location = new Point(250, 60), FlatStyle = FlatStyle.System };
            shake.Click += (s, e) => overlay.ClearAllSnow();
            p.Controls.AddRange(new Control[] { logo, title, sub, pause, bury, shake });
            // Chain everything from real sizes so bigger fonts or display scaling can't make things overlap.
            p.Layout += (s, e) =>
            {
                int gap = Math.Max(6, title.Height / 4);
                sub.Location = new Point(title.Left + 2, title.Bottom);
                int top = Math.Max(logo.Bottom, sub.Bottom) + gap;
                pause.Location = new Point(logo.Left, top);
                bury.Location = new Point(pause.Right + gap, top);
                shake.Location = new Point(bury.Right + gap, top);
                int h = shake.Bottom + gap;
                if (p.Height != h) p.Height = h;
            };
            return p;
        }

        // Building blocks

        private static FlowLayoutPanel Page(out TabPage tab, string title)
        {
            tab = new TabPage(title) { BackColor = Color.White, UseVisualStyleBackColor = false };
            var f = new FlowLayoutPanel
            {
                Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false,
                AutoScroll = true, Padding = new Padding(18, 12, 18, 18), BackColor = Color.White,
            };
            tab.Controls.Add(f);
            return f;
        }

        private static void Heading(FlowLayoutPanel f, string text, string note = null)
        {
            f.Controls.Add(new Label
            {
                Text = text, Font = new Font("Segoe UI", 11f, FontStyle.Bold), AutoSize = true,
                Margin = new Padding(0, f.Controls.Count == 0 ? 0 : 14, 0, 2),
            });
            if (note != null) Note(f, note);
        }

        private static Label Note(FlowLayoutPanel f, string text, int indent = 0)
        {
            var l = new Label
            {
                Text = text, ForeColor = Muted, AutoSize = true, MaximumSize = new Size(RowWidth - indent, 0),
                Margin = new Padding(indent, 0, 0, 6),
            };
            f.Controls.Add(l);
            return l;
        }

        private CheckBox Check(FlowLayoutPanel f, string title, Func<Config, bool> get, Action<Config, bool> set, string note = null)
        {
            var cb = new CheckBox { Text = title, AutoSize = true, Margin = new Padding(0, 6, 0, note == null ? 4 : 0) };
            cb.CheckedChanged += (s, e) => { if (!refreshing) Settings.Update(c => set(c, cb.Checked)); };
            refreshers.Add(() => cb.Checked = get(Settings.C));
            f.Controls.Add(cb);
            if (note != null) Note(f, note, 18);
            return cb;
        }

        private void Slider(FlowLayoutPanel f, string title, double min, double max, Func<Config, double> get,
                            Action<Config, double> set, string low, string high) =>
            Slider(f, c => title, c => (min, max), get, set, low, high, null);

        /// `limits`, `title` and `show` may depend on the other settings.
        private void Slider(FlowLayoutPanel f, Func<Config, string> title, Func<Config, (double min, double max)> limits, Func<Config, double> get,
                            Action<Config, double> set, string low, string high, Func<Config, bool> show)
        {
            var p = new TableLayoutPanel { ColumnCount = 3, RowCount = 2, AutoSize = true, Margin = new Padding(0, 6, 0, 2), Width = RowWidth };
            p.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 80));
            p.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, RowWidth - 160));
            p.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 80));
            var label = new Label { Text = title(Settings.C), AutoSize = true, Margin = new Padding(0, 0, 0, 0) };
            p.Controls.Add(label, 0, 0);
            p.SetColumnSpan(label, 3);
            var lo = new Label { Text = low, ForeColor = Muted, AutoSize = true, Anchor = AnchorStyles.Right, Margin = new Padding(0, 8, 4, 0) };
            var hi = new Label { Text = high, ForeColor = Muted, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(4, 8, 0, 0) };
            var tb = new TrackBar { Minimum = 0, Maximum = 100, TickStyle = TickStyle.None, Dock = DockStyle.Fill, AutoSize = false, Height = 30 };
            tb.ValueChanged += (s, e) =>
            {
                if (refreshing) return;
                var (min, max) = limits(Settings.C);
                double v = min + (max - min) * tb.Value / 100.0;
                Settings.Update(c => set(c, v));
            };
            refreshers.Add(() =>
            {
                var c = Settings.C;
                var (min, max) = limits(c);
                tb.Value = U.Clamp((int)Math.Round((get(c) - min) / (max - min) * 100), 0, 100);
                label.Text = title(c);
                if (show != null) p.Visible = show(c);
            });
            p.Controls.Add(lo, 0, 1);
            p.Controls.Add(tb, 1, 1);
            p.Controls.Add(hi, 2, 1);
            f.Controls.Add(p);
        }

        private static Button ActionButton(FlowLayoutPanel f, string text, Action click)
        {
            var b = new Button { Text = text, AutoSize = true, Margin = new Padding(0, 8, 0, 4), FlatStyle = FlatStyle.System };
            b.Click += (s, e) => click();
            f.Controls.Add(b);
            return b;
        }

        // Tabs

        private TabPage SnowTab()
        {
            var f = Page(out var tab, "Snow");
            Heading(f, "Falling snow", "Gentle flakes drifting over your desktop.");
            Check(f, "Let it snow", c => c.fallingSnow, (c, v) => c.fallingSnow = v);
            Slider(f, "Snowfall", 0, 1, c => c.intensity, (c, v) => c.intensity = v, "Light", "Blizzard");
            Slider(f, "Flake size", 0, 1, c => c.flakeSize, (c, v) => c.flakeSize = v, "Tiny", "Big");
            Choice(f, "How flakes look", SnowLook.Title, c => c.flakeLook, (c, v) => c.flakeLook = v);
            Slider(f, "How well flakes show on white", 0.1, 1, c => c.flakeStrength, (c, v) => c.flakeStrength = v, "Faint", "Clear");
            Slider(f, "Wind", -1, 1, c => c.wind, (c, v) => c.wind = v, "← Left", "Right →");

            Heading(f, "Snow on windows", "Piles up on top of your windows. Shake one to knock it off.");
            Check(f, "Snow on windows", c => c.snowOnWindows, (c, v) => c.snowOnWindows = v);
            Slider(f, "Snow height on windows", 2, 30, c => c.windowSnowDepth, (c, v) => c.windowSnowDepth = v, "Thin", "Thick");
            Slider(f, "How fast snow piles up", 0, 1, c => c.accumulation, (c, v) => c.accumulation = v, "Slowly", "Quickly");
            Choice(f, "Colour of settled snow", SnowLook.Title, c => c.snowTint, (c, v) => c.snowTint = v);
            Choice(f, "Edge of settled snow", SnowLook.Title, c => c.snowEdge, (c, v) => c.snowEdge = v);
            Check(f, "Shake windows to knock snow off", c => c.shakeToKnockOff, (c, v) => c.shakeToKnockOff = v,
                  "Grab a window by its title bar and shake it left and right.");
            Choice(f, "How it falls", Shake.Title, c => c.shakeStyle, (c, v) => c.shakeStyle = v);

            Heading(f, "Snowdrift", "A soft snowdrift along the bottom of each screen, on top of the taskbar.");
            Check(f, "Snowdrift", c => c.snowOnGround, (c, v) => c.snowOnGround = v);
            Slider(f, "Snow height along the bottom", 4, 80, c => c.groundDepth, (c, v) => c.groundDepth = v, "Low", "High");
            return tab;
        }

        private readonly List<Action> animations = new List<Action>();

        private TabPage FireplaceTab()
        {
            var f = Page(out var tab, "Fireplace");
            Heading(f, "Fireplace", "A crackling pixel fire. Drag it anywhere; right-click it for options.");
            Check(f, "Show fireplace", c => c.fireplace, (c, v) => c.fireplace = v);

            var row = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 8, 0, 4) };
            foreach (FireplaceStyle style in Enum.GetValues(typeof(FireplaceStyle)))
            {
                var st = style;
                var sprite = FireplaceArt.Sprite(st);
                var frames = sprite.Frames.Select(g => g.ToBitmap(FireplaceArt.Palette, 3)).ToArray();
                var card = new Panel { Size = new Size(150, 150), Margin = new Padding(0, 0, 10, 0), Cursor = Cursors.Hand };
                var pic = new PictureBox
                {
                    Image = frames[0], SizeMode = PictureBoxSizeMode.CenterImage, Size = new Size(146, 112),
                    Location = new Point(2, 2), BackColor = Color.FromArgb(40, 44, 58),
                };
                var radio = new RadioButton { Text = FireplaceArt.Title(st), AutoSize = true, Location = new Point(4, 120) };
                radio.CheckedChanged += (s, e) => { if (!refreshing && radio.Checked) Settings.Update(c => c.fireplaceStyle = st); };
                pic.Click += (s, e) => radio.Checked = true;
                refreshers.Add(() => radio.Checked = Settings.C.fireplaceStyle == st);
                animations.Add(() => { if (pic.Visible) pic.Image = frames[animFrame % frames.Length]; });
                card.Controls.Add(pic);
                card.Controls.Add(radio);
                row.Controls.Add(card);
            }
            f.Controls.Add(row);

            Slider(f, "Size", 3, 8, c => c.fireplaceSize, (c, v) => c.fireplaceSize = v, "Small", "Big");
            Slider(f, "Crackle volume", 0, 1, c => c.fireplaceVolume, (c, v) => c.fireplaceVolume = v, "Off", "Loud");
            Check(f, "Keep in front of windows", c => c.fireplaceOnTop, (c, v) => c.fireplaceOnTop = v,
                  "Off: it sits on the desktop, behind your windows.");
            ActionButton(f, "Move it back to the corner", () => overlay.Fireplace.ResetPosition());
            return tab;
        }

        private TabPage TreeTab()
        {
            var f = Page(out var tab, "Tree");
            Heading(f, "Christmas tree", "A twinkling pixel tree. Snow settles on its branches while it snows: drag it quickly left and right to shake it off. Right-click it for options.");
            Check(f, "Show Christmas tree", c => c.christmasTree, (c, v) => c.christmasTree = v);

            var row = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 8, 0, 4) };
            foreach (TreeStyle style in Enum.GetValues(typeof(TreeStyle)))
            {
                var st = style;
                var frames = Enumerable.Range(0, TreeArt.LightFrames).Select(i => TreeArt.Staged(st, i, 8).ToBitmap(TreeArt.Palette(st), 2)).ToArray();
                var card = new Panel { Size = new Size(150, 150), Margin = new Padding(0, 0, 10, 0), Cursor = Cursors.Hand };
                var pic = new PictureBox
                {
                    Image = frames[0], SizeMode = PictureBoxSizeMode.CenterImage, Size = new Size(146, 112),
                    Location = new Point(2, 2), BackColor = Color.FromArgb(40, 44, 58),
                };
                var radio = new RadioButton { Text = TreeArt.Title(st), AutoSize = true, Location = new Point(4, 120) };
                radio.CheckedChanged += (s, e) => { if (!refreshing && radio.Checked) Settings.Update(c => c.treeStyle = st); };
                pic.Click += (s, e) => radio.Checked = true;
                refreshers.Add(() => radio.Checked = Settings.C.treeStyle == st);
                animations.Add(() => { if (pic.Visible) pic.Image = frames[animFrame % frames.Length]; });
                card.Controls.Add(pic);
                card.Controls.Add(radio);
                row.Controls.Add(card);
            }
            f.Controls.Add(row);

            Slider(f, "Size", 3, 7, c => c.treeSize, (c, v) => c.treeSize = v, "Small", "Big");
            Check(f, "Keep in front of windows", c => c.treeOnTop, (c, v) => c.treeOnTop = v,
                  "Off: it stands on the desktop, behind your windows.");
            ActionButton(f, "Move it back to the corner", () => overlay.Tree.ResetPosition());
            return tab;
        }

        /// A row of buttons to pick one value of an enum.
        private void Choice<T>(FlowLayoutPanel f, string title, Func<T, string> name, Func<Config, T> get, Action<Config, T> set) where T : struct
        {
            f.Controls.Add(new Label { Text = title, AutoSize = true, Margin = new Padding(0, 8, 0, 0) });
            var row = new FlowLayoutPanel { AutoSize = true, MaximumSize = new Size(RowWidth, 0), Margin = new Padding(0, 2, 0, 4) };
            foreach (T value in Enum.GetValues(typeof(T)))
            {
                var v = value;
                var radio = new RadioButton { Text = name(v), AutoSize = true, Margin = new Padding(0, 2, 12, 2) };
                radio.CheckedChanged += (s, e) => { if (!refreshing && radio.Checked) Settings.Update(c => set(c, v)); };
                refreshers.Add(() => radio.Checked = get(Settings.C).Equals(v));
                row.Controls.Add(radio);
            }
            f.Controls.Add(row);
        }

        private TabPage LightsTab()
        {
            var f = Page(out var tab, "Lights");
            Heading(f, "Christmas lights", "Garlands on your windows. They swing when you drag a window, and clicks go straight through them.");
            Check(f, "Lights on windows", c => c.windowLights, (c, v) => c.windowLights = v);
            Check(f, "One string for the whole screen", c => c.lightsString, (c, v) => c.lightsString = v, "In the snow along the bottom. Works with or without lights on windows.");

            var pic = new PictureBox { Size = new Size(RowWidth, 170), Margin = new Padding(0, 8, 0, 6) };
            int shown = -1;
            string look = "";
            LightsArt art = null;
            Action draw = () =>
            {
                var c = Settings.C;
                string now = c.lightsStyle + "," + c.lightsPlace + "," + c.lightsBlink + "," + c.lightsX + "," + c.lightsY + "," + c.lightsCount + "," + c.lightsSize + "," + c.lightsGlow + "," + c.lightsOutline + "," + c.windowSnowDepth + "," + c.snowOnWindows + "," + c.snowTint;
                if (now != look) { look = now; art = new LightsArt(LightsController.SpecFor(c, 1), 1); }
                else if (c.lightsBlink == LightBlink.Steady || shown == animFrame) return;
                shown = animFrame;
                var old = pic.Image;
                pic.Image = LightsPicture(art, c.lightsBlink, pic.Width, pic.Height);
                old?.Dispose();
            };
            refreshers.Add(draw);
            animations.Add(() => { if (pic.Visible) draw(); });
            f.Controls.Add(pic);

            Choice(f, "Lights", LightsArt.Title, c => c.lightsStyle, (c, v) => c.lightsStyle = v);
            Choice(f, "Where", LightsArt.Title, c => c.lightsPlace, (c, v) =>
            {
                c.lightsPlace = v;                      // each place starts from numbers that suit it
                (c.lightsX, c.lightsY, c.lightsCount, c.lightsSize) = LightsArt.Suits(v);
            });
            Check(f, "Only on the window you're using", c => c.lightsActiveOnly, (c, v) => c.lightsActiveOnly = v,
                  "When you switch windows, the lights fade out on one and in on the other.");
            Check(f, "Fade when the pointer is near", c => c.lightsFade, (c, v) => c.lightsFade = v, "So tabs and titles stay easy to read and click.");
            Check(f, "Glow", c => c.lightsGlow, (c, v) => c.lightsGlow = v);
            Check(f, "Dark outline", c => c.lightsOutline, (c, v) => c.lightsOutline = v);
            Choice(f, "Blinking", LightsArt.Title, c => c.lightsBlink, (c, v) => c.lightsBlink = v);
            bool Hung(Config c) => !LightsArt.InSnow(c.lightsPlace);
            Slider(f, c => Hung(c) ? "Width of each swag (X)" : "Space between lights", c => LightsArt.LimitX(c.lightsPlace),
                   c => c.lightsX, (c, v) => c.lightsX = v, "Narrow", "Wide", c => c.lightsPlace != LightPlace.Corner);
            Slider(f, c => c.lightsPlace == LightPlace.Above ? "How high they rise (Y)" : "How low they hang (Y)",
                   c => (0, Math.Min(LightsArt.LimitY(c.lightsPlace).max, LightsArt.Deepest(c.lightsX))), c => c.lightsY, (c, v) => c.lightsY = v, "Straight", "Deep", Hung);
            Slider(f, c => "Lights on each swag", c => (1, Math.Max(2, Math.Min(LightsArt.LimitCount(c.lightsPlace).max, LightsArt.Most(c.lightsX, c.lightsSize)))),
                   c => c.lightsCount, (c, v) => c.lightsCount = v, "Few", "Many", Hung);
            Slider(f, c => "Light size", c => LightsArt.LimitSize(c.lightsPlace), c => c.lightsSize, (c, v) => c.lightsSize = v, "Tiny", "Big", c => true);
            ActionButton(f, "Back to the original look", () => Settings.Update(c =>
            {
                var d = new Config();
                c.lightsStyle = d.lightsStyle; c.lightsPlace = d.lightsPlace; c.lightsBlink = d.lightsBlink;
                c.lightsX = d.lightsX; c.lightsY = d.lightsY; c.lightsCount = d.lightsCount; c.lightsSize = d.lightsSize;
                c.lightsGlow = d.lightsGlow; c.lightsOutline = d.lightsOutline; c.lightsFade = d.lightsFade; c.lightsActiveOnly = d.lightsActiveOnly;
            }));
            return tab;
        }

        /// The lights on a pretend window.
        private static Bitmap LightsPicture(LightsArt art, LightBlink blink, int width, int height)
        {
            var bmp = new Bitmap(width, height, System.Drawing.Imaging.PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.FromArgb(51, 92, 97));
                var w = new Rectangle(28, 56, width - 56, height);
                using (var b = new SolidBrush(Color.FromArgb(34, 34, 34))) g.FillRectangle(b, w);
                using (var b = new SolidBrush(Color.FromArgb(225, 225, 225))) g.FillRectangle(b, w.X, w.Y, w.Width, 24);
                bool snowy = LightsArt.InSnow(art.Spec.Place) && Settings.C.snowOnWindows;
                double Snow(double x) => !snowy ? 0 : Settings.C.windowSnowDepth * (0.76 + 0.15 * Math.Sin(x / 41 + 1) + 0.06 * Math.Sin(x / 17 + 2)) *
                    Math.Pow(Math.Sin(U.Clamp((Math.Min(x, w.Width - x) - 3) / 20, 0, 1) * Math.PI / 2), 0.8);
                if (snowy)
                {
                    var top = new List<PointF> { new PointF(w.X + 3, w.Y + 1) };
                    for (int x = 2; x <= w.Width - 2; x += 3) top.Add(new PointF(w.X + x, (float)(w.Y - Snow(x))));
                    top.Add(new PointF(w.Right - 3, w.Y + 1));
                    g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
                    using (var b = new SolidBrush(Color.FromArgb(255, Color.FromArgb(SnowLook.FillColour)))) g.FillPolygon(b, top.ToArray());
                }
                foreach (var s in art.Strips(w.Width, w.Height))
                {
                    var px = new uint[s.W * s.H];
                    art.Draw(s, s.Bulbs.Select(k => LightsArt.LevelOf(blink, k.i, U.Now)).ToArray(), px,
                             s.InSnow ? s.Bulbs.Select(k => art.Stand(Snow(s.Together ?? k.x + s.OX))).ToArray() : null);
                    using (var strip = new Bitmap(s.W, s.H, System.Drawing.Imaging.PixelFormat.Format32bppPArgb))
                    {
                        var data = strip.LockBits(new Rectangle(0, 0, s.W, s.H), System.Drawing.Imaging.ImageLockMode.WriteOnly, strip.PixelFormat);
                        System.Runtime.InteropServices.Marshal.Copy((int[])(object)px, 0, data.Scan0, px.Length);
                        strip.UnlockBits(data);
                        g.DrawImage(strip, new Rectangle(w.X + s.OX, w.Y + s.OY, s.W, s.H));
                    }
                }
            }
            return bmp;
        }

        private TabPage PetsTab()
        {
            var f = Page(out var tab, "Pets");
            Heading(f, "Pets", "Little friends who live on your desktop. Click them, pick them up and drop them, or stroke them with the mouse.");

            PetCard(f, Cat.Mochi, "she", c => c.blackCat, (c, v) => c.blackCat = v,
                "A slim black cat with warm brown eyes. Loves a good stretch and the odd burst of zoomies.");
            PetCard(f, Cat.Waffles, "he", c => c.brownCat, (c, v) => c.brownCat = v,
                "A big, round brown tabby. Never far from his ball of yarn.");
            PetCard(f, new Corgi(), "he", c => c.corgi, (c, v) => c.corgi = v,
                "A cheerful corgi with big ears and a fluffy bottom. Sploots, rolls over for belly rubs, play-bows and woofs.");
            PetCard(f, new Bear(), "he", c => c.bear, (c, v) => c.bear = v,
                "A round little bear in a striped scarf. Snacks on honey, waves hello, catches snowflakes on his tongue and gives the best hugs.");

            Heading(f, "Together");
            Check(f, "Play together", c => c.petsTogether, (c, v) => c.petsTogether = v,
                  "Every few minutes friends meet up: nose boops and snuggle naps, chases, Noodle's greetings, Mochi's playful nibbles, Mishytka's bear hugs and shared honey, catching snowflakes together, a parade, or a pile-up nap.");
            var now = ActionButton(f, "Play together now!", () => overlay.Director.BringTogether());
            refreshers.Add(() =>
            {
                var c = Settings.C;
                int on = (c.blackCat ? 1 : 0) + (c.brownCat ? 1 : 0) + (c.corgi ? 1 : 0) + (c.bear ? 1 : 0);
                now.Enabled = on >= 2 && c.petsTogether;
            });

            Heading(f, "Look and sound");
            Slider(f, "Size", 2, 4, c => c.petSize, (c, v) => c.petSize = v, "Small", "Big");
            Slider(f, "Sound volume", 0, 1, c => c.petVolume, (c, v) => c.petVolume = v, "Off", "Loud");
            Check(f, "Naps by the fireplace", c => c.catSleepsByFire, (c, v) => c.catSleepsByFire = v,
                  "When the fireplace or the tree is out, they sometimes walk over and curl up next to it.");

            Heading(f, "Playing with you");
            Check(f, "Play with the pointer", c => c.petsChasePointer, (c, v) => c.petsChasePointer = v,
                  "Bring the pointer down near them and now and then one chases it and pounces. Keep it still and they curl up beside it.");
            Check(f, "Gently push windows", c => c.petsNudgeWindows, (c, v) => c.petsNudgeWindows = v,
                  "Now and then a pet gives a window that reaches down to the taskbar a gentle push, 10-20 pixels. Only while you're not using the mouse or keyboard.");
            Check(f, "Climb onto windows (demo)", c => c.petsClimbWindows, (c, v) => c.petsClimbWindows = v,
                  "They jump up onto low windows (within about three times their height) and walk along the top, riding along if you move the window. You can also drop a pet onto a window.");
            ActionButton(f, "Call them over", () => overlay.CallPets());
            return tab;
        }

        private void PetCard(FlowLayoutPanel f, IPetSpecies species, string pronoun, Func<Config, bool> get,
                             Action<Config, bool> set, string blurb)
        {
            var card = new Panel { Size = new Size(RowWidth, 104), Margin = new Padding(0, 8, 0, 0), BackColor = Color.FromArgb(246, 248, 252) };
            var frames = Enumerable.Range(0, 6).Select(i =>
            {
                var mods = new PetMods { Blink = i == 4 };
                return species.Draw(PetAction.Sit, i, mods).ToBitmap(species.Palette, 2);
            }).ToArray();
            var pic = new PictureBox
            {
                Image = frames[0], SizeMode = PictureBoxSizeMode.CenterImage, Size = new Size(96, 96),
                Location = new Point(4, 4), BackColor = Color.FromArgb(222, 232, 246),
            };
            animations.Add(() => { if (pic.Visible) pic.Image = frames[animFrame % frames.Length]; });
            var name = new Label { Text = species.Name, Font = new Font("Segoe UI", 11f, FontStyle.Bold), AutoSize = true };
            var pr = new Label { Text = pronoun, ForeColor = Muted, AutoSize = true };
            var text = new Label { Text = blurb, ForeColor = Muted, AutoSize = true };
            var cb = new CheckBox { Text = "Show " + species.Name, AutoSize = true };
            cb.CheckedChanged += (s, e) => { if (!refreshing) Settings.Update(c => set(c, cb.Checked)); };
            refreshers.Add(() => cb.Checked = get(Settings.C));
            card.Controls.AddRange(new Control[] { pic, name, pr, text, cb });
            // Stack name, description and checkbox from their real sizes (fonts and display scaling vary),
            // and grow the card to fit, so long descriptions never cover the checkbox.
            card.Layout += (s, e) =>
            {
                int x = pic.Right + 10;
                name.Location = new Point(x, 6);
                pr.Location = new Point(name.Right + 4, name.Top + Math.Max(0, (name.Height - pr.Height) / 2));
                text.MaximumSize = new Size(Math.Max(60, card.ClientSize.Width - x - 10), 0);
                text.Location = new Point(x, name.Bottom + 2);
                cb.Location = new Point(x, text.Bottom + 6);
                int h = Math.Max(pic.Bottom + 4, cb.Bottom + 8);
                if (card.Height != h) card.Height = h;
            };
            f.Controls.Add(card);
        }

        private TabPage GeneralTab()
        {
            var f = Page(out var tab, "General");
            Heading(f, "General");

            var login = new CheckBox { Text = "Open SnowyCat when I sign in to Windows", AutoSize = true, Margin = new Padding(0, 6, 0, 4) };
            login.Checked = LaunchAtLogin.Enabled;
            login.CheckedChanged += (s, e) => LaunchAtLogin.Enabled = login.Checked;
            f.Controls.Add(login);

            Check(f, "Hide from screenshots and screen sharing", c => c.hideFromCapture, (c, v) => c.hideFromCapture = v,
                  "Snow, pets and the fireplace stay on your screen but don't appear in screenshots (Print Screen, Snipping Tool, Win+Shift+S), recordings or video calls. Needs Windows 10 version 2004 or newer.");
            Check(f, "Hide in full-screen apps", c => c.pauseInFullScreen, (c, v) => c.pauseInFullScreen = v,
                  "Everything steps aside while a video, game or presentation is full screen.");
            Check(f, "Pause all effects", c => c.paused, (c, v) => c.paused = v, "Same as Pause in the tray menu.");

            f.Controls.Add(new Label { Text = "Smoothness", AutoSize = true, Margin = new Padding(0, 10, 0, 2) });
            var fps = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 200 };
            var choices = new[] { (20, "Battery saver"), (30, "Balanced"), (60, "Smooth") };
            foreach (var ch in choices) fps.Items.Add(ch.Item2);
            fps.SelectedIndexChanged += (s, e) =>
            {
                if (refreshing || fps.SelectedIndex < 0) return;
                int v = choices[fps.SelectedIndex].Item1;
                Settings.Update(c => c.frameRate = v);
            };
            refreshers.Add(() =>
            {
                int i = Array.FindIndex(choices, ch => ch.Item1 == Settings.C.frameRate);
                fps.SelectedIndex = i < 0 ? 1 : i;
            });
            f.Controls.Add(fps);
            Note(f, "Higher is smoother but uses more power. Windows' energy saver switches to battery saver automatically.");

            ActionButton(f, "Reset all settings", () =>
            {
                if (MessageBox.Show(this, "Put every setting back to how it was at the start?", "SnowyCat",
                                    MessageBoxButtons.OKCancel, MessageBoxIcon.Question) == DialogResult.OK)
                    Settings.ResetToDefaults();
            });

            var version = typeof(SettingsForm).Assembly.GetName().Version;
            Note(f, "SnowyCat " + version.ToString(3) + " for Windows").Margin = new Padding(0, 18, 0, 0);
            return tab;
        }
    }

    /// "Open at sign-in": a value under HKCU\Software\Microsoft\Windows\CurrentVersion\Run.
    internal static class LaunchAtLogin
    {
        private const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string Name = "SnowyCat";

        public static bool Enabled
        {
            get
            {
                try
                {
                    using (var k = Registry.CurrentUser.OpenSubKey(Key))
                        return k?.GetValue(Name) is string s && s.IndexOf(Application.ExecutablePath, StringComparison.OrdinalIgnoreCase) >= 0;
                }
                catch { return false; }
            }
            set
            {
                try
                {
                    using (var k = Registry.CurrentUser.CreateSubKey(Key))
                    {
                        if (value) k.SetValue(Name, "\"" + Application.ExecutablePath + "\"");
                        else k.DeleteValue(Name, false);
                    }
                }
                catch { }
            }
        }
    }
}
