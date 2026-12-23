using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;

namespace SnowyCat
{
    /// Christmas lights on windows.
    ///
    /// Performance: each window with visible lights has one small click-through window per strip. It is
    /// looked at a few times a second and redrawn only if a light changed. Windows covered by others
    /// have none at all. Moving a window only moves its strips.
    internal sealed unsafe class LightsController
    {
        private sealed class Strip
        {
            public LightStrip Art;
            public LayeredWindow Window;
            public uint[] Picture;
            public int[] Levels = new int[0];
            public (int up, bool deep)[] Stands;    // lights in the snow: where each one stands
            public List<Rectangle> Visible = new List<Rectangle>();     // from the followed window's top-left corner
        }

        private sealed class Garland
        {
            public Size Size;
            public double Unit;
            public Point At;
            public double Shift;            // so windows don't twinkle in step
            public LightsArt Art;
            public bool Faded;              // the pointer is near
            public bool Leaving;            // no longer the window in use
            public double Opacity;
            public List<Strip> Strips;
            public void Remove() { foreach (var s in Strips) s.Window?.Dispose(); }
        }

        private readonly Dictionary<IntPtr, Garland> garlands = new Dictionary<IntPtr, Garland>();
        private readonly Dictionary<double, LightsArt> arts = new Dictionary<double, LightsArt>();     // by display scale
        private readonly Timer timer = new Timer(), swingTimer = new Timer { Interval = 16 }, fadeTimer = new Timer { Interval = 30 };
        private LightBlink blink = LightBlink.Steady;

        public LightsController()
        {
            timer.Tick += (s, e) => { foreach (var g in garlands.Values) Paint(g, false); LookForPointer(); };
            fadeTimer.Tick += (s, e) => FadeStep();
            swingTimer.Tick += (s, e) => Swing();
        }

        /// The same lights as one string along the bottom of the screen: it's treated as the top of a window that lies just below.
        public static Config BottomString(Config c)
        {
            bool snowy = LightsArt.InSnow(c.lightsPlace), spaced = snowy && c.lightsPlace != LightPlace.Corner;
            return new Config
            {
                windowLights = c.lightsString, lightsActiveOnly = false, lightsStyle = c.lightsStyle, lightsBlink = c.lightsBlink,
                lightsPlace = c.lightsPlace == LightPlace.Dots ? LightPlace.Dots : LightPlace.Tuck, lightsX = spaced ? c.lightsX * 1.3 : 84,
                lightsSize = (snowy ? c.lightsSize : 1.1) * 1.3, lightsGlow = c.lightsGlow, lightsOutline = c.lightsOutline, lightsFade = c.lightsFade,
                snowOnWindows = c.snowOnGround, windowSnowDepth = c.groundDepth, snowTint = c.snowTint,
            };
        }

        public static LightSpec SpecFor(Config c, double unit) => new LightSpec
        {
            Snow = SnowLook.FillColour, Style = c.lightsStyle, Place = c.lightsPlace, X = Math.Round(c.lightsX) * unit,
            Y = (LightsArt.InSnow(c.lightsPlace) ? (c.snowOnWindows ? Math.Ceiling(c.windowSnowDepth) : 0) : Math.Round(Math.Min(c.lightsY, LightsArt.Deepest(c.lightsX)))) * unit,
            Count = LightsArt.InSnow(c.lightsPlace) ? 1 : (int)Math.Min(Math.Round(c.lightsCount), LightsArt.Most(c.lightsX, c.lightsSize)), Size = Math.Round(c.lightsSize * 20) / 20 * unit,
            Glow = c.lightsGlow, Outline = c.lightsOutline,
        };

        private LightsArt ArtFor(Config c, double unit)
        {
            var spec = SpecFor(c, unit);
            if (!arts.TryGetValue(unit, out var a) || !a.Spec.Equals(spec)) arts[unit] = a = new LightsArt(spec, unit);
            return a;
        }

        private IntPtr lead;

        /// The window you're using. A dialog counts as its owner; the taskbar or desktop as the window before.
        private IntPtr InUse(List<TrackedWindow> windows)
        {
            IntPtr f = Native.GetForegroundWindow(), owner = f == IntPtr.Zero ? f : Native.GetAncestor(f, 3);
            foreach (var h in new[] { owner, f, lead }) if (h != IntPtr.Zero && windows.Any(w => w.Hwnd == h)) return h;
            return windows.Count > 0 ? windows[0].Hwnd : IntPtr.Zero;
        }

        /// Call after the windows were looked at. `held` is moved by `Move` instead.
        /// `snow`: how deep it is on a window, so many pixels from its left edge, at a display scale.
        public void Update(List<TrackedWindow> windows, List<Rectangle> occluders, Config c, Func<Display, bool> covered, IntPtr held, Func<IntPtr, double, double, double> snow,
                           Func<IntPtr, Display> on = null)
        {
            if (!c.windowLights) { Clear(); return; }
            bool newBlink = blink != c.lightsBlink;
            blink = c.lightsBlink;
            var seen = new HashSet<IntPtr>();
            if (c.lightsActiveOnly) lead = InUse(windows);
            foreach (var w in windows)
            {
                var screen = on != null ? on(w.Hwnd) : Displays.At(w.Frame.Left + w.Frame.Width / 2.0, w.Frame.Top + 1);
                double unit = screen.Scale;
                if (w.Frame.Width < 240 * unit || w.Frame.Height < 140 * unit || covered(screen)) continue;
                garlands.TryGetValue(w.Hwnd, out var g);
                bool leaving = c.lightsActiveOnly && w.Hwnd != lead;            // fades out, then goes
                if (leaving && (g == null || g.Opacity <= 0 || g.Size != w.Frame.Size)) continue;
                if (g != null) g.Leaving = leaving;
                var art = ArtFor(c, unit);
                bool fresh = g == null || g.Size != w.Frame.Size || g.Art != art;
                var strips = fresh ? art.Strips(w.Frame.Width, w.Frame.Height) : g.Strips.Select(s => s.Art).ToList();
                var shown = strips.Select(s => VisibleParts(new Rectangle(s.OX, s.OY, s.W, s.H), w.Frame.Location, occluders, w.OccluderIndex, s.InSnow)).ToList();
                if (shown.All(v => v.Count == 0)) continue;
                seen.Add(w.Hwnd);
                if (fresh)
                {
                    double before = g?.Opacity ?? 0;                            // resized or restyled: no new fade
                    g?.Remove();
                    g = garlands[w.Hwnd] = new Garland
                    {
                        Size = w.Frame.Size, Unit = unit, Art = art, Opacity = before, Leaving = leaving, At = w.Frame.Location, Shift = w.Hwnd.ToInt64() % 97,
                        Strips = strips.Select(s => new Strip { Art = s, Picture = new uint[s.W * s.H] }).ToList(),
                    };
                }
                bool force = newBlink;
                for (int k = 0; k < g.Strips.Count; k++)
                    if (!g.Strips[k].Visible.SequenceEqual(shown[k])) { g.Strips[k].Visible = shown[k]; force = true; }
                if (g.Strips[0].Art.InSnow && Settle(g, w.Frame.Width, x => snow(w.Hwnd, x, unit))) force = true;
                if (w.Hwnd != held) MoveTo(g, w.Frame.Location);
                if (force) Paint(g, true);
            }
            foreach (var id in garlands.Keys.Where(k => !seen.Contains(k)).ToList())
            {
                garlands[id].Remove();
                garlands.Remove(id);
            }
            fades = c.lightsFade;
            LookForPointer();
            double every = LightsArt.Interval(blink);
            if (fades) every = every > 0 ? Math.Min(every, 1.0 / 8) : 1.0 / 8;
            if (garlands.Count == 0) every = 0;
            if (every > 0) timer.Interval = (int)(every * 1000);
            if (timer.Enabled != every > 0) timer.Enabled = every > 0;
        }

        /// Lets the lights rise and sink with the snow under them. True if any did.
        private static bool Settle(Garland g, int width, Func<double, double> snow)
        {
            var s = g.Strips[0];
            // The snow gets thin where a window in front cuts it.
            var cuts = s.Visible.SelectMany(v => new[] { v.Left, v.Right }).Where(x => x > 1 && x < width - 1).ToList();
            var stands = s.Art.Bulbs.Select(b =>
            {
                double x = s.Art.Together ?? b.x + s.Art.OX, near = 1;
                foreach (int cut in cuts) near = Math.Min(near, Math.Abs(cut - x) / (14 * g.Unit));
                return g.Art.Stand(snow(x) * (0.06 + 0.94 * Math.Sin(near * Math.PI / 2)));
            }).ToArray();
            if (s.Stands != null && stands.SequenceEqual(s.Stands)) return false;
            s.Stands = stands;
            s.Levels = new int[0];      // draw again
            return true;
        }

        /// Lights in the snow go in front of it, the others behind.
        public bool InFront => garlands.Values.Any(g => g.Strips[0].Art.InSnow);

        public void Clear()
        {
            foreach (var g in garlands.Values) g.Remove();
            garlands.Clear();
            arts.Clear();
            timer.Stop();
            fadeTimer.Stop();
            EndSwing();
        }

        public void RaiseToTop() { foreach (var g in garlands.Values) foreach (var s in g.Strips) s.Window?.RaiseOrSink(); }
        public void ApplyCaptureExclusion() { foreach (var g in garlands.Values) foreach (var s in g.Strips) s.Window?.ApplyCaptureExclusion(); }

        // Out of the way

        private const double Faint = 0.06;
        private bool fades;

        /// Lights fade while the pointer is near them, so tabs and titles are easy to read and click.
        /// They stay lit on a window being dragged.
        private void LookForPointer()
        {
            var p = Cursor.Position;
            bool changed = false;
            foreach (var kv in garlands)
            {
                var g = kv.Value;
                var at = new Point(p.X - g.At.X, p.Y - g.At.Y);
                bool near = fades && swinging != kv.Key &&
                    g.Strips.Any(s => s.Visible.Any(v =>        // those in the snow cover nothing you'd read, so only when pointed at
                        Rectangle.Inflate(v, s.Art.InSnow ? 0 : (int)(14 * g.Unit), (int)((s.Art.InSnow ? 2 : 20) * g.Unit)).Contains(at)));
                g.Faded = near;
                changed |= g.Opacity != Target(g);
            }
            if (changed) fadeTimer.Start();
        }

        private static double Target(Garland g) => g.Leaving ? 0 : g.Faded ? Faint : 1;

        private void FadeStep()
        {
            bool busy = false;
            foreach (var g in garlands.Values)
            {
                double to = Target(g);
                if (g.Opacity == to) continue;
                g.Opacity = g.Opacity > to ? Math.Max(to, g.Opacity - (g.Leaving ? 0.06 : 0.17)) : Math.Min(to, g.Opacity + 0.07);
                busy |= g.Opacity != to;
                foreach (var s in g.Strips) s.Window?.SetOpacity((byte)(255 * g.Opacity));
            }
            if (!busy) fadeTimer.Stop();
        }

        /// The parts of `r` (measured from `o`) that no window in front covers.
        /// `standing`: what stands on the edge goes away together with the edge below it.
        private static List<Rectangle> VisibleParts(Rectangle r, Point o, List<Rectangle> occluders, int count, bool standing)
        {
            var parts = new List<Rectangle> { r };
            for (int i = 0; i < count && parts.Count > 0; i++)
            {
                var c = occluders[i];
                c.Offset(-o.X, -o.Y);
                if (standing && c.Top <= 1 && c.Bottom >= -3) c = Rectangle.FromLTRB(c.Left, Math.Min(c.Top, r.Top), c.Right, Math.Max(c.Bottom, r.Bottom));
                if (!c.IntersectsWith(r)) continue;
                var next = new List<Rectangle>();
                foreach (var p in parts)
                {
                    var x = Rectangle.Intersect(p, c);
                    if (x.IsEmpty) { next.Add(p); continue; }
                    foreach (var q in new[]
                    {
                        Rectangle.FromLTRB(p.Left, p.Top, p.Right, x.Top), Rectangle.FromLTRB(p.Left, x.Bottom, p.Right, p.Bottom),
                        Rectangle.FromLTRB(p.Left, x.Top, x.Left, x.Bottom), Rectangle.FromLTRB(x.Right, x.Top, p.Right, x.Bottom),
                    })
                        if (q.Width > 0 && q.Height > 0) next.Add(q);
                }
                parts = next;
            }
            return parts;
        }

        private void Paint(Garland g, bool force)
        {
            double t = U.Now + g.Shift;
            foreach (var s in g.Strips)
            {
                if (s.Visible.Count == 0) { s.Window?.Dispose(); s.Window = null; s.Levels = new int[0]; continue; }
                var levels = s.Art.Bulbs.Select(b => LightsArt.LevelOf(blink, b.i, t)).ToArray();
                bool changed = !levels.SequenceEqual(s.Levels);
                if (!changed && !force) continue;
                if (changed) { s.Levels = levels; g.Art.Draw(s.Art, levels, s.Picture, s.Stands); }
                Show(g, s);
            }
        }

        /// Copies what can be seen to the screen, leaning sideways while the window swings.
        private void Show(Garland g, Strip s)
        {
            var a = s.Art;
            if (s.Window == null) { s.Window = new LayeredWindow(clickThrough: true, topmost: true); s.Window.Resize(a.W, a.H); s.Window.SetOpacity((byte)(255 * g.Opacity)); }
            s.Window.Clear();
            bool leaning = lean != 0 && garlands.TryGetValue(swinging, out var sw) && sw == g;
            fixed (uint* src = s.Picture)
                foreach (var v in s.Visible)
                    for (int y = v.Top - a.OY; y < v.Bottom - a.OY; y++)
                    {
                        int shift = leaning ? (int)Math.Round(lean * 0.55 * g.Unit * (y + a.OY) / a.Reach) : 0;
                        int x0 = Math.Max(v.Left - a.OX, shift), x1 = Math.Min(v.Right - a.OX, a.W + shift);
                        x0 = Math.Max(0, x0); x1 = Math.Min(a.W, x1);
                        if (x1 <= x0) continue;
                        Buffer.MemoryCopy(src + y * a.W + x0 - shift, s.Window.Bits + y * a.W + x0, (x1 - x0) * 4L, (x1 - x0) * 4L);
                    }
            s.Window.Present(g.At.X + a.OX, g.At.Y + a.OY);
            s.Window.Show();
        }

        private static void MoveTo(Garland g, Point p)
        {
            if (g.At == p) return;
            g.At = p;
            foreach (var s in g.Strips) s.Window?.MoveTo(p.X + s.Art.OX, p.Y + s.Art.OY);
        }

        // Moving and swinging

        private IntPtr swinging;
        private double lean, leanSpeed, lastSwing;

        /// Moves the lights of the window being dragged.
        public void Move(IntPtr id, Point p)
        {
            if (!garlands.TryGetValue(id, out var g)) return;
            if (swinging != id) { EndSwing(); swinging = id; }
            leanSpeed = U.Clamp(leanSpeed - (p.X - g.At.X) / g.Unit * 5, -260, 260);
            MoveTo(g, p);
            if (!swingTimer.Enabled && Math.Abs(leanSpeed) > 5) { lastSwing = U.Now; swingTimer.Start(); }
        }

        private void Swing()
        {
            double now = U.Now, dt = Math.Min(0.03, now - lastSwing);
            lastSwing = now;
            leanSpeed += (-lean * 70 - leanSpeed * 5) * dt;
            lean += leanSpeed * dt;
            if (!garlands.TryGetValue(swinging, out var g) || Math.Abs(lean) <= 0.3 && Math.Abs(leanSpeed) <= 3) { EndSwing(); return; }
            foreach (var s in g.Strips) if (s.Visible.Count > 0) Show(g, s);
        }

        private void EndSwing()
        {
            swingTimer.Stop();
            bool was = lean != 0;
            lean = leanSpeed = 0;
            if (was && garlands.TryGetValue(swinging, out var g)) foreach (var s in g.Strips) if (s.Visible.Count > 0) Show(g, s);
            swinging = IntPtr.Zero;
        }
    }
}
