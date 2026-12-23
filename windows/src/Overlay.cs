using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using Microsoft.Win32;

namespace SnowyCat
{
    /// Owns the snow windows (one per display), the window tracker, the fireplace and the pets.
    ///
    /// Performance: frames are drawn at the chosen frame rate only while snow is falling or
    /// something moves; the window tracker runs every frame while windows are being moved and
    /// 5 times a second otherwise; everything idles at 1 Hz while paused or locked.
    internal sealed class OverlayController
    {
        private readonly WindowTracker tracker = new WindowTracker();
        private readonly CarriedSnow carried = new CarriedSnow();
        private readonly LightsController lights = new LightsController();
        private readonly LightsController bottomLights = new LightsController();     // one string along the bottom of the screen
        private List<ScreenSnow> overlays = new List<ScreenSnow>();
        private readonly Timer timer = new Timer();
        private double lastTick = U.Now, lastTrack = -10, lastChange, lastRaise;
        private double boost = 1, boostUntil;
        private bool locked;
        private bool energySaver;
        private double lastPowerCheck = -100;

        public readonly FireplaceController Fireplace;
        public readonly TreeController Tree;
        public readonly List<PetController> Pets;
        public readonly PetDirector Director;

        public OverlayController()
        {
            Fireplace = new FireplaceController();
            Tree = new TreeController();
            Pets = new List<PetController>
            {
                new PetController(Cat.Mochi, c => c.blackCat, 0),
                new PetController(Cat.Waffles, c => c.brownCat, 1),
                new PetController(new Corgi(), c => c.corgi, 2),
                new PetController(new Bear(), c => c.bear, 3),
            };
            foreach (var p in Pets)
            {
                p.Fireplace = Fireplace;
                p.Tree = Tree;
                p.GetLedges = () => tracker.Ledges;
                p.GetWindows = () => tracker.Windows;
                p.Start();
            }
            Director = new PetDirector(Pets);

            carried.OnMove = lights.Move;
            tracker.OnBurst = b => { foreach (var o in overlays) o.Burst(b); };
            Tree.OnBurst = b => { foreach (var o in overlays) o.Burst(b); };
            RebuildOverlays();

            SystemEvents.DisplaySettingsChanged += (s, e) => OnDisplaysChanged();
            SystemEvents.SessionSwitch += (s, e) =>
            {
                if (e.Reason == SessionSwitchReason.SessionLock || e.Reason == SessionSwitchReason.ConsoleDisconnect || e.Reason == SessionSwitchReason.RemoteDisconnect) locked = true;
                if (e.Reason == SessionSwitchReason.SessionUnlock || e.Reason == SessionSwitchReason.ConsoleConnect || e.Reason == SessionSwitchReason.RemoteConnect) locked = false;
                Tick();
            };
            SystemEvents.PowerModeChanged += (s, e) =>
            {
                if (e.Mode == PowerModes.Resume) { lastTick = U.Now; Tick(); }
            };

            Settings.Changed += () => { ApplySettings(); Tick(); };
            timer.Tick += (s, e) => Tick();
            timer.Interval = 33;
            timer.Start();
            ApplySettings();
        }

        // Play actions

        /// Heavy snowfall for 25 seconds; snow piles up fast.
        public void BuryDesktop()
        {
            boost = 6;
            boostUntil = U.Now + 25;
            ApplySettings();
            Tick();
        }

        public void CallPets()
        {
            for (int i = 0; i < Pets.Count; i++) Pets[i].CallOver(i);
        }

        /// Knock all snow off every window and melt the drift.
        public void ClearAllSnow()
        {
            tracker.KnockOffAll();
            Tree.KnockOff();
            foreach (var o in overlays) o.MeltGround();
            lastChange = U.Now;
            lastTrack = -10;
            Tick();
        }

        // Internals

        private void OnDisplaysChanged()
        {
            Displays.Refresh();
            RebuildOverlays();
            Fireplace.ScreensChanged();
            Tree.ScreensChanged();
            foreach (var p in Pets) p.ScreensChanged();
        }

        private int EffectiveFps
        {
            get
            {
                int fps = Settings.C.frameRate;
                return energySaver ? Math.Min(fps, 20) : fps;
            }
        }

        private void RebuildOverlays()
        {
            foreach (var o in overlays) o.Dispose();
            overlays = Displays.All.Select(d => new ScreenSnow(d)).ToList();
            ApplySettings();
        }

        private void ApplySettings()
        {
            var c = Settings.C;
            if (LayeredWindow.HideFromCapture != c.hideFromCapture)
            {
                LayeredWindow.HideFromCapture = c.hideFromCapture;
                foreach (var o in overlays) o.Window.ApplyCaptureExclusion();
                carried.ApplyCaptureExclusion();
                lights.ApplyCaptureExclusion();
                bottomLights.ApplyCaptureExclusion();
                Fireplace.ApplyCaptureExclusion();
                Tree.ApplyCaptureExclusion();
                foreach (var p in Pets) p.ApplyCaptureExclusion();
            }
            foreach (var o in overlays) o.Apply(c, boost);
        }

        private void Tick()
        {
            double now = U.Now;
            double dt = Math.Min(0.5, now - lastTick);
            lastTick = now;
            var c = Settings.C;

            if (now - lastPowerCheck > 10)
            {
                lastPowerCheck = now;
                bool saver = Native.EnergySaverOn;
                if (saver != energySaver) energySaver = saver;
            }

            if (boost > 1 && now > boostUntil)
            {
                boost = 1;
                ApplySettings();
            }

            bool active = !c.paused && !locked;
            Fireplace.SetActive(active);
            Tree.SetActive(active);
            foreach (var p in Pets) p.SetActive(active);

            // Track windows: every frame while things move, otherwise 5 times a second.
            bool mouseDown = Native.AnyButtonDown;
            bool busy = mouseDown || boost > 1 || now - lastChange < 1.5 || overlays.Any(o => o.MeltingGround);
            if (active && (busy || now - lastTrack >= 0.19))
            {
                double trackDt = Math.Min(0.5, now - lastTrack);
                if (lastTrack < 0) trackDt = dt;
                lastTrack = now;
                if (tracker.Update(now, trackDt, c, boost)) lastChange = now;
                if ((c.snowOnWindows || c.windowLights) && tracker.Moved is TrackedWindow moved) carried.Follow(moved);
                Tree.Update(trackDt, c, boost);
                foreach (var p in Pets) p.WorldUpdated();
            }

            // Full-screen apps (videos, games, presentations) hide everything on their display.
            var coveredDisplays = new HashSet<IntPtr>();
            if (c.pauseInFullScreen && active)
            {
                foreach (var d in Displays.All)
                {
                    foreach (var (rect, maximized) in tracker.AppWindows)
                    {
                        var part = Rectangle.Intersect(rect, d.Bounds);
                        if (part.IsEmpty) continue;
                        if (!maximized && Math.Abs(rect.Width - d.Bounds.Width) <= 2 && Math.Abs(rect.Height - d.Bounds.Height) <= 2 &&
                            Math.Abs(rect.Left - d.Bounds.Left) <= 2 && Math.Abs(rect.Top - d.Bounds.Top) <= 2)
                        {
                            coveredDisplays.Add(d.Handle);
                            break;
                        }
                        // The front-most window on this display decides, not counting small ones
                        // (a player's pop-up over its own full-screen video).
                        if ((double)part.Width * part.Height > 0.15 * d.Bounds.Width * d.Bounds.Height) break;
                    }
                }
            }
            var fireScreen = Fireplace.Screen;
            Fireplace.SetCovered(fireScreen != null && coveredDisplays.Contains(fireScreen.Handle));
            var treeScreen = Tree.Screen;
            Tree.SetCovered(treeScreen != null && coveredDisplays.Contains(treeScreen.Handle));
            foreach (var p in Pets) p.SetCovered(coveredDisplays.Contains(p.Screen.Handle));

            // The snow of a window on the move goes into a small window of its own.
            if (!active) carried.Stop(); else carried.Step();
            var segments = tracker.Segments;
            if (carried.Id != IntPtr.Zero)
            {
                var home = tracker.Windows.Where(w => w.Hwnd == carried.Id).Select(w => Displays.At(w.Frame.Left + w.Frame.Width / 2.0, w.Frame.Top + 1)).FirstOrDefault();
                bool had = carried.Showing;
                carried.Draw(segments, home != null && !coveredDisplays.Contains(home.Handle));
                if (!had && carried.Showing && lights.InFront) lights.RaiseToTop();
                segments = segments.Where(g => g.Id != carried.Id).ToList();
            }

            if (active) lights.Update(tracker.Windows, tracker.Occluders, c, d => coveredDisplays.Contains(d.Handle), carried.Id,
                                      (id, x, scale) => tracker.SnowDepth(id, x, c, scale));
            else lights.Clear();
            if (active && c.lightsString)
            {
                var below = overlays.Select((o, i) => new TrackedWindow     // one string per screen, on top of nothing
                {
                    Hwnd = (IntPtr)(i + 1), Frame = new Rectangle(o.Screen.Bounds.Left, o.Screen.Work.Bottom, o.Screen.Bounds.Width, 1000),
                }).ToList();
                bottomLights.Update(below, new List<Rectangle>(), LightsController.BottomString(c), d => coveredDisplays.Contains(d.Handle), IntPtr.Zero,
                                    (id, x, scale) => overlays[(int)id - 1].GroundDepthAt(x, c, scale), i => overlays[(int)i - 1].Screen);
            }
            else bottomLights.Clear();

            bool needsFrames = false;
            foreach (var o in overlays)
            {
                bool visible = active && !coveredDisplays.Contains(o.Screen.Handle);
                o.WantVisible = visible;
                if (visible)
                {
                    o.SetCaps(segments, dt);
                    o.UpdateGround(c, dt, boost);
                }
                o.Frame(dt);
                needsFrames |= o.NeedsFrames;
            }

            carried.HideIfDone();

            // Other "always on top" windows (and the taskbar) can cover ours: put them back on top
            // every couple of seconds, in order: fireplace, pets, snow.
            if (now - lastRaise > 2)
            {
                lastRaise = now;
                Fireplace.RaiseOrSink();
                Tree.RaiseOrSink();
                foreach (var p in Pets) p.RaiseToTop();
                if (!lights.InFront) lights.RaiseToTop();
                foreach (var o in overlays) o.Window.RaiseOrSink();
                if (lights.InFront) lights.RaiseToTop();
                bottomLights.RaiseToTop();
            }

            int interval;
            if (needsFrames || (active && busy)) interval = Math.Max(15, 1000 / EffectiveFps);
            else interval = active ? 200 : 1000;
            if (timer.Interval != interval) timer.Interval = interval;
        }

        // Screenshots are handled by Windows itself (see LayeredWindow.HideFromCapture).
    }
}
