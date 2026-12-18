using System;
using System.Collections.Generic;
using System.Drawing;
using System.Windows.Forms;

namespace SnowyCat
{
    /// One pet's life: what it's doing, where it is, how it looks, what it says.
    ///
    /// Behaviour: sits (blinks, swishes tail, twitches an ear), wanders, naps (by the fireplace
    /// when there is one), purrs while you stroke it with the cursor, mews and hops when clicked,
    /// can be picked up and dropped. Plus each species' own tricks (stretching, zoomies, playing
    /// with a yarn ball) and, through `PetDirector`, little scenes with the others.
    ///
    /// The pet is a small transparent window: clicks only land on its own pixels.
    internal sealed unsafe class PetController
    {
        public readonly IPetSpecies Species;
        private readonly Func<Config, bool> enabled;
        public FireplaceController Fireplace;
        private readonly int slot;

        private LayeredWindow window, ballWindow;
        private PetSound sound;
        private PetSound Sound => sound ?? (sound = new PetSound(Species.Voice));
        private readonly Timer timer = new Timer();

        private enum K { Sit, Walk, Sleep, Purr, Meow, Held, Fall, Stretch, Crouch, Swat, Pose }
        private K state = K.Fall;
        private double walkTarget;
        private PetAction poseAction;
        private double stateUntil, stateStart;
        private bool goingToNap;
        private double lastNap = U.Now - 60;
        private readonly Dictionary<PetAction, double> lastTrick = new Dictionary<PetAction, double>();

        private double posX, posY;              // left edge and bottom edge of the sprite, screen pixels
        private double vy;
        private bool facingRight = true;
        private double walked;
        private double walkFromX, walkFromT;
        private double walkSpeed;               // pixels per second
        private bool running;
        private double hopStart = -10;

        // Playing with the yarn ball
        private int playRounds;
        private bool ballLaunched;
        private double ballX;
        private (double from, double to, double t, double duration)? ballRoll;
        private double ballHideAt;
        private int ballFrame;
        private bool ballShown;

        // Scenes (driven by PetDirector)
        private bool directed;
        private (double x, bool faceRight, PetAction then)? destination;
        public bool HasArrived { get; private set; }
        private bool napHearts;

        private double nextBlink, blinkUntil, nextTwitch, twitchUntil;

        private struct Particle { public char Kind; public double X, Y, Age, Seed; }
        private readonly List<Particle> particles = new List<Particle>();
        private double lastParticle;

        private (int mx, int my, double px, double py)? dragStart;
        private bool dragging;
        private double petAmount;
        private Point? lastMouse;
        private double lastMouseTime;

        private double lastTick = U.Now;
        private readonly Dictionary<string, PixelGrid> cache = new Dictionary<string, PixelGrid>();
        private string shownKey = "";
        private bool active = true, covered;
        private bool shotHidden;
        private double scale = 2.5;

        public PetController(IPetSpecies species, Func<Config, bool> enabled, int slot)
        {
            Species = species;
            this.enabled = enabled;
            this.slot = slot;
            walkSpeed = species.WalkSpeed;
            timer.Tick += (s, e) => Tick();
            Settings.Changed += () => Apply(Settings.C);
        }

        public void Start() => Apply(Settings.C);

        // Public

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

        public void SetScreenshotHidden(bool hidden)
        {
            shotHidden = hidden;
            window?.SetOpacity(hidden ? (byte)0 : (byte)255);
            ballWindow?.SetOpacity(hidden ? (byte)0 : (byte)255);
        }

        public void ApplyCaptureExclusion()
        {
            window?.ApplyCaptureExclusion();
            ballWindow?.ApplyCaptureExclusion();
        }

        public void RaiseToTop()
        {
            if (window == null || !window.Visible) return;
            window.RaiseOrSink();
            if (ballShown) ballWindow.PlaceBelow(window);
        }

        /// Drops the pet from above the main screen (`slot` spreads several pets apart).
        public void CallOver(int? at = null)
        {
            int sl = at ?? slot;
            var d = Displays.Primary;
            double offset = sl * W * 1.4 - W * 0.7;
            posX = U.R(d.Work.Left + d.Work.Width / 2.0 + offset - W / 2.0);
            posY = d.Work.Bottom - (260 + sl * 40) * d.Scale;
            vy = 0;
            Interrupted();
            Enter(K.Fall, 0);
            if (window != null && window.Visible) Tick();
        }

        public void ScreensChanged()
        {
            if (window == null) return;
            double cx = posX + W / 2.0, by = posY - 4;
            bool onScreen = false;
            foreach (var d in Displays.All)
            {
                var b = d.Bounds;
                b.Inflate(4, 4);
                if (b.Contains((int)cx, (int)by)) onScreen = true;
            }
            if (!onScreen) CallOver();
        }

        // For PetDirector

        public bool IsShown => window != null && window.Visible;
        /// Sitting around with nothing planned: free to be invited somewhere.
        public bool IsFree => IsShown && state == K.Sit && !dragging && !directed && playRounds == 0;
        public bool IsDirected => directed;
        public bool IsDog => Species.Voice.Kind == VoiceKind.Dog;
        public bool IsBear => Species.Voice.Kind == VoiceKind.Bear;
        public double X => posX;
        public double Width => W;
        public double Pixel => scale;
        public double CentreX => posX + W / 2.0;
        public Display Screen => ScreenUnderPet();
        /// Display scale where the pet is (1 = 96 dpi): turns points into pixels.
        public double Dpi => ScreenUnderPet().Scale;
        public (double lo, double hi) AllowedX => Bounds();

        /// Distance from the sprite's left edge to its nose, in pixels, when facing that way.
        public double NoseOffset(bool facingRight) =>
            (facingRight ? Species.NoseColumn : Species.CanvasW - Species.NoseColumn) * scale;

        /// Distance from the sprite's left edge to a column of the art (as drawn facing right), in pixels.
        public double Offset(int column, bool facingRight) =>
            (facingRight ? column : Species.CanvasW - column) * scale;

        /// Walk (or run) to `x`, then turn and hold `pose` until told otherwise. Speed in points per second.
        public void GoTo(double x, bool faceRight, double? speed = null, bool run = false, PetAction pose = PetAction.Stand)
        {
            directed = true;
            goingToNap = false;
            EndPlay();
            var b = Bounds();
            double tx = U.R(U.Clamp(x, b.lo, b.hi));
            destination = (tx, faceRight, pose);
            HasArrived = false;
            if (Math.Abs(tx - posX) < 2) Arrive();
            else Walk(tx, speed ?? Species.WalkSpeed * 1.3, run);
        }

        public void Hold(PetAction action, bool? faceRight = null, double seconds = 40)
        {
            directed = true;
            destination = null;
            if (state == K.Walk) StopWalk();
            if (faceRight.HasValue) facingRight = faceRight.Value;
            poseAction = action;
            Enter(K.Pose, seconds);
        }

        public void Nap(double seconds, bool hearts, bool? faceRight = null)
        {
            directed = true;
            destination = null;
            if (state == K.Walk) StopWalk();
            if (faceRight.HasValue) facingRight = faceRight.Value;
            napHearts = hearts;
            Enter(K.Sleep, seconds);
        }

        /// A mew or a "woof woof", with its little symbol.
        public void Speak()
        {
            Sound.Meow(Settings.C.petVolume);
            Spawn(IsDog ? 'b' : 'n', 1);
        }

        public void Heart() => SpawnHeartAtNose();

        /// A surprised little jump with "!!".
        public void Hop()
        {
            hopStart = U.Now;
            Spawn('b', 1);
            Tick();
        }

        /// Back to its own life (a nap carries on until it wakes up by itself).
        public void Release()
        {
            if (!directed) return;
            directed = false;
            destination = null;
            HasArrived = false;
            if (state == K.Pose || state == K.Walk) Enter(K.Sit, U.Rand(3, 6));
        }

        private void Arrive()
        {
            if (!destination.HasValue) return;
            var d = destination.Value;
            posX = d.x;
            facingRight = d.faceRight;
            HasArrived = true;
            destination = null;
            poseAction = d.then;
            Enter(K.Pose, 45);
        }

        /// Any interaction from you takes priority over plans.
        private void Interrupted()
        {
            directed = false;
            destination = null;
            HasArrived = false;
            napHearts = false;
            goingToNap = false;
            EndPlay();
        }

        // Settings

        private int W => (int)Math.Ceiling(Species.CanvasW * scale);
        private int H => (int)Math.Ceiling(Species.CanvasH * scale);
        private int BallSize => (int)Math.Ceiling(YarnBall.Size * scale);

        private void Apply(Config c)
        {
            bool show = enabled(c) && active && !covered;
            if (!show)
            {
                window?.Hide();
                ballWindow?.Hide();
                timer.Stop();
                sound?.SetPurring(false, 0);
                Interrupted();
                return;
            }
            bool first = window == null;
            if (first)
            {
                window = new LayeredWindow(clickThrough: false, topmost: true);
                ballWindow = new LayeredWindow(clickThrough: true, topmost: true);
                window.LeftDown = MouseDown;
                window.MouseMoved = MouseMoved;
                window.LeftUp = MouseUp;
                window.CaptureLost = () => { if (dragging) { vy = 0; Enter(K.Fall, 0); } dragStart = null; dragging = false; };
            }
            double dpi = first ? Displays.Primary.Scale : Dpi;
            double newScale = U.R(c.petSize * Species.SizeFactor * dpi * 2) / 2;
            if (newScale != scale || first)
            {
                if (state == K.Walk) StopWalk();
                double oldCentre = posX + W / 2.0;
                scale = newScale;
                if (!first) posX = U.R(oldCentre - W / 2.0);
                window.Resize(W, H);
                ballWindow.Resize(BallSize, BallSize);
                cache.Clear();
                shownKey = "";
            }
            if (first) CallOver();
            if (!window.Visible)
            {
                shownKey = "";
                Render(U.Now, force: true);
                Place(0, true);
                window.Show();
                if (ballShown) ballWindow.Show();
            }
            if (state == K.Purr) Sound.SetPurring(true, c.petVolume);
            Schedule(1.0 / 12);
        }

        private void Schedule(double interval)
        {
            int ms = Math.Max(15, (int)(interval * 1000));
            if (timer.Interval != ms) timer.Interval = ms;
            if (!timer.Enabled) timer.Start();
        }

        // Mouse

        private void MouseDown(int x, int y)
        {
            dragStart = (x, y, WalkX(U.Now), posY);
            dragging = false;
        }

        private void MouseMoved(int x, int y)
        {
            double now = U.Now;
            if (dragStart.HasValue && Native.LeftButtonDown)
            {
                var st = dragStart.Value;
                if (!dragging && U.Hypot(x - st.mx, y - st.my) > 4)
                {
                    dragging = true;
                    Interrupted();
                    Enter(K.Held, 0);
                }
                if (dragging)
                {
                    posX = U.R(st.px + x - st.mx);
                    posY = U.R(st.py + y - st.my);
                    Place(0, true);
                }
                return;
            }

            // Stroking: moving the cursor back and forth over the pet (no button held) makes it purr.
            if (now - lastMouseTime > 0.4) { lastMouse = null; petAmount = 0; }
            lastMouseTime = now;
            var m = new Point(x, y);
            if (lastMouse.HasValue)
            {
                double moved = U.Hypot(m.X - lastMouse.Value.X, m.Y - lastMouse.Value.Y) / Dpi;
                petAmount += moved;
                if (state == K.Purr)
                {
                    if (moved > 0.5) stateUntil = Math.Max(stateUntil, now + 2.2);
                }
                else if (petAmount > 160 && state != K.Held && state != K.Fall)
                {
                    petAmount = 0;
                    Interrupted();
                    Enter(K.Purr, 2.5);
                    Spawn('h', 1);
                    Tick();
                }
            }
            lastMouse = m;
        }

        private void MouseUp(int x, int y)
        {
            bool wasDragging = dragging;
            bool hadStart = dragStart.HasValue;
            dragStart = null;
            dragging = false;
            if (wasDragging)
            {
                vy = 0;
                Enter(K.Fall, 0);
                return;
            }
            if (!hadStart) return;
            // A click: mew and hop.
            Interrupted();
            hopStart = U.Now;
            Enter(K.Meow, 0.9);
            Speak();
        }

        // State machine

        private void Enter(K s, double seconds)
        {
            double now = U.Now;
            if (s != K.Purr) sound?.SetPurring(false, Settings.C.petVolume);
            if (s == K.Purr && state != K.Purr) Sound.SetPurring(true, Settings.C.petVolume);
            if (s == K.Sleep) lastNap = now;
            if (state == K.Walk) StopWalk();
            if (state == K.Sleep && s != K.Sleep) napHearts = false;
            state = s;
            stateStart = now;
            stateUntil = now + seconds;
            walked = 0;
            if (s == K.Walk)
            {
                walkFromX = posX;
                walkFromT = now;
                if (Math.Abs(walkTarget - posX) > 0.5) facingRight = walkTarget > posX;
            }
        }

        private void Walk(double target, double speedPts, bool run = false)
        {
            walkSpeed = speedPts * Dpi;
            running = run;
            walkTarget = target;
            Enter(K.Walk, 120);
        }

        private double Since(PetAction a, double now) => now - (lastTrick.TryGetValue(a, out double t) ? t : 0);

        private void DecideNext()
        {
            double now = U.Now;
            bool napDue = now - lastNap > 150;
            var b = Bounds();
            double dpi = Dpi;
            var options = new List<(double weight, Action act)>
            {
                (4, () =>
                {
                    double dist = U.Rand(80, 420) * dpi * (U.Coin() ? 1 : -1);
                    double target = U.Clamp(posX + dist, b.lo, b.hi);
                    if (Math.Abs(target - posX) > 20 * dpi) Walk(target, Species.WalkSpeed);
                    else Enter(K.Sit, U.Rand(4, 9));
                }),
                (3, () => Enter(K.Sit, U.Rand(4, 10))),
            };
            if (napDue)
            {
                options.Add((2.5, () =>
                {
                    double? spot = Settings.C.catSleepsByFire && U.Coin() ? FireplaceSpot() : null;
                    if (spot.HasValue)
                    {
                        goingToNap = true;
                        Walk(spot.Value, Species.WalkSpeed);
                    }
                    else Enter(K.Sleep, U.Rand(25, 70));
                }));
            }
            var tricks = Species.Tricks;
            if (tricks.Contains(PetAction.Run) && Since(PetAction.Run, now) > 40)
            {
                options.Add((1.3, () =>
                {
                    // Zoomies: dash to somewhere far away.
                    lastTrick[PetAction.Run] = now;
                    double left = posX - b.lo, right = b.hi - posX;
                    double target = right > left ? b.hi - U.Rand(0, Math.Max(1, right * 0.3))
                                                 : b.lo + U.Rand(0, Math.Max(1, left * 0.3));
                    if (Math.Abs(target - posX) > 120 * dpi) Walk(target, Species.WalkSpeed * 3.4, true);
                    else Enter(K.Stretch, 2.6);
                }));
            }
            if (tricks.Contains(PetAction.Stretch) && Since(PetAction.Stretch, now) > 35)
                options.Add((1.3, () => { lastTrick[PetAction.Stretch] = now; Enter(K.Stretch, 2.6); }));
            if (tricks.Contains(PetAction.Sploot) && Since(PetAction.Sploot, now) > 30)
                options.Add((2, () => { lastTrick[PetAction.Sploot] = now; poseAction = PetAction.Sploot; Enter(K.Pose, U.Rand(8, 20)); }));
            if (tricks.Contains(PetAction.Roll) && Since(PetAction.Roll, now) > 40)
                options.Add((1.2, () => { lastTrick[PetAction.Roll] = now; poseAction = PetAction.Roll; Enter(K.Pose, 2.8); }));
            if (tricks.Contains(PetAction.Bow) && Since(PetAction.Bow, now) > 30)
                options.Add((1.2, () => { lastTrick[PetAction.Bow] = now; poseAction = PetAction.Bow; Enter(K.Pose, 1.6); }));
            if (tricks.Contains(PetAction.Honey) && Since(PetAction.Honey, now) > 50)
                options.Add((1.6, () => { lastTrick[PetAction.Honey] = now; poseAction = PetAction.Honey; Enter(K.Pose, U.Rand(5, 9)); }));
            if (tricks.Contains(PetAction.Wave) && Since(PetAction.Wave, now) > 35)
                options.Add((1.2, () => { lastTrick[PetAction.Wave] = now; poseAction = PetAction.Wave; Enter(K.Pose, 2.2); }));
            if (tricks.Contains(PetAction.LookUp) && Since(PetAction.LookUp, now) > 45)
                options.Add((1.3, () => { lastTrick[PetAction.LookUp] = now; poseAction = PetAction.LookUp; Enter(K.Pose, U.Rand(4, 6)); }));
            if (tricks.Contains(PetAction.Crouch) && Since(PetAction.Crouch, now) > 45)
                options.Add((2.2, () => { lastTrick[PetAction.Crouch] = now; StartPlay(); }));

            double total = 0;
            foreach (var o in options) total += o.weight;
            double r = U.Rand(0, total);
            foreach (var o in options)
            {
                if (r < o.weight) { o.act(); return; }
                r -= o.weight;
            }
            Enter(K.Sit, 5);
        }

        // Walking

        private double WalkX(double now)
        {
            if (state != K.Walk) return posX;
            double dist = Math.Min(Math.Abs(walkTarget - walkFromX), walkSpeed * (now - walkFromT));
            return walkFromX + (walkTarget >= walkFromX ? dist : -dist);
        }

        private void StopWalk()
        {
            posX = U.R(WalkX(U.Now));
        }

        private void Place(double hop, bool redraw)
        {
            int x = (int)U.R(state == K.Walk ? WalkX(U.Now) : posX);
            int y = (int)U.R(posY - H - hop);
            if (redraw) window.Present(x, y); else window.MoveTo(x, y);
        }

        /// Where to curl up next to the fireplace (same screen only).
        private double? FireplaceSpot()
        {
            var fire = Fireplace?.VisibleFrame;
            if (!fire.HasValue) return null;
            var screen = ScreenUnderPet();
            if (!screen.Bounds.IntersectsWith(fire.Value)) return null;
            var b = Bounds();
            double right = fire.Value.Right - W * 0.12;
            double left = fire.Value.Left - W * 0.88;
            if (right <= b.hi) return right;
            if (left >= b.lo) return left;
            return null;
        }

        private Display ScreenUnderPet() => Displays.At(posX + W / 2.0, posY - 4);

        private double Ground() => ScreenUnderPet().Work.Bottom;

        private (double lo, double hi) Bounds()
        {
            var d = ScreenUnderPet();
            double m = 4 * d.Scale;
            return (d.Work.Left + m, Math.Max(d.Work.Left + m + 1, d.Work.Right - W - m));
        }

        // Yarn ball

        private void StartPlay()
        {
            var d = ScreenUnderPet();
            var vf = d.Work;
            double roomRight = vf.Right - (posX + W), roomLeft = posX - vf.Left;
            facingRight = roomRight >= roomLeft;
            if (Math.Max(roomRight, roomLeft) <= 220 * d.Scale) { Enter(K.Sit, 5); return; }
            ballX = facingRight ? posX + NoseOffset(true) + scale
                                : posX + NoseOffset(false) - scale - BallSize;
            ballRoll = null;
            ballFrame = 0;
            ballShown = true;
            DrawBall();
            ballWindow.Show();
            ballWindow.PlaceBelow(window);
            playRounds = U.RandInt(3, 5);
            Enter(K.Crouch, U.Rand(0.9, 1.6));
        }

        private void EndPlay()
        {
            if (playRounds == 0 && ballRoll == null) return;
            playRounds = 0;
            ballHideAt = U.Now + 40;
        }

        private double BallCurrentX(double now)
        {
            if (!ballRoll.HasValue) return ballX;
            var r = ballRoll.Value;
            double t = Math.Min(1, (now - r.t) / r.duration);
            double eased = 1 - (1 - t) * (1 - t);
            return r.from + (r.to - r.from) * eased;
        }

        private void LaunchBall()
        {
            var d = ScreenUnderPet();
            var vf = d.Work;
            ballLaunched = true;
            double dir = facingRight ? 1 : -1;
            double to = ballX + dir * U.Rand(70, 150) * d.Scale;
            // Leave room for the cat to follow.
            to = U.Clamp(to, vf.Left + W + 4 * d.Scale, vf.Right - W - BallSize - 4 * d.Scale);
            if (Math.Abs(to - ballX) <= 25 * d.Scale) { playRounds = 1; return; }
            double duration = Math.Abs(to - ballX) / (150 * d.Scale) + 0.4;
            ballRoll = (ballX, to, U.Now, duration);
            ballX = to;
        }

        private void DrawBall()
        {
            ballWindow.Clear();
            YarnBall.Frames[ballFrame % 4].Render(ballWindow.Bits, ballWindow.Width, ballWindow.Height, 0, 0, scale, YarnBall.Palette);
            ballWindow.Present((int)U.R(BallCurrentX(U.Now)), (int)(Ground() - BallSize));
        }

        private void UpdateBall(double now)
        {
            if (!ballShown) return;
            if (ballRoll.HasValue)
            {
                var r = ballRoll.Value;
                double x = BallCurrentX(now);
                int frame = (int)(Math.Abs(x - r.from) / (2.5 * scale)) % 4;
                int shown = r.to > r.from ? frame : 3 - frame;
                if (shown != ballFrame) { ballFrame = shown; DrawBall(); }
                else ballWindow.MoveTo((int)U.R(x), (int)(Ground() - BallSize));
                if (now - r.t >= r.duration) ballRoll = null;
            }
            if (playRounds == 0 && ballRoll == null && ballHideAt > 0 && now > ballHideAt)
            {
                ballHideAt = 0;
                ballShown = false;
                ballWindow.Hide();
            }
        }

        // Tick

        private void Tick()
        {
            if (window == null || !window.Visible) return;
            double now = U.Now;
            double dt = Math.Min(0.25, now - lastTick);
            lastTick = now;
            var c = Settings.C;
            var b0 = Bounds();
            double dpi = Dpi;

            switch (state)
            {
                case K.Sit:
                    if (now > stateUntil && !directed) DecideNext();
                    break;
                case K.Walk:
                    walked = Math.Abs(WalkX(now) - walkFromX);
                    if (Math.Abs(walkTarget - WalkX(now)) < 0.5)
                    {
                        posX = walkTarget;
                        state = K.Sit;          // stop walking first so Enter doesn't re-read the walk
                        running = false;
                        if (destination.HasValue) Arrive();
                        else if (playRounds > 0) Enter(K.Crouch, U.Rand(0.7, 1.4));
                        else if (goingToNap)
                        {
                            goingToNap = false;
                            var fire = Fireplace?.VisibleFrame;
                            if (fire.HasValue) facingRight = fire.Value.Left + fire.Value.Width / 2.0 > posX + W / 2.0;
                            Enter(K.Sleep, U.Rand(40, 90));
                        }
                        else Enter(K.Sit, U.Rand(4, 9));
                    }
                    break;
                case K.Sleep:
                    if (now > stateUntil) { directed = false; Enter(K.Sit, U.Rand(3, 6)); }
                    if (napHearts) { if (now - lastParticle > 2.2) Spawn(U.Coin() ? 'h' : 'z', 1); }
                    else if (now - lastParticle > 1.8) Spawn('z', 1);
                    break;
                case K.Purr:
                    if (now > stateUntil) Enter(K.Sit, U.Rand(3, 6));
                    if (now - lastParticle > 0.5) Spawn('h', 1);
                    Sound.SetPurring(state == K.Purr, c.petVolume);
                    break;
                case K.Meow:
                    if (now > stateUntil) Enter(K.Sit, U.Rand(3, 7));
                    break;
                case K.Stretch:
                    if (now > stateUntil) Enter(K.Sit, U.Rand(3, 6));
                    break;
                case K.Crouch:
                    if (now > stateUntil) { ballLaunched = false; Enter(K.Swat, 0.45); }
                    break;
                case K.Swat:
                    if (!ballLaunched && now - stateStart > 0.16) LaunchBall();
                    if (now > stateUntil)
                    {
                        playRounds--;
                        if (playRounds > 0)
                        {
                            // Chase: stop with the nose right behind where the ball ends up.
                            double target = facingRight ? ballX - NoseOffset(true) - scale
                                                        : ballX + BallSize + scale - NoseOffset(false);
                            Walk(U.Clamp(target, b0.lo, b0.hi), Species.WalkSpeed * 2.2);
                        }
                        else
                        {
                            EndPlay();
                            Enter(K.Sit, U.Rand(4, 8));
                        }
                    }
                    break;
                case K.Pose:
                    // Catching snowflakes on the tongue: flakes drift down towards the face.
                    if (poseAction == PetAction.LookUp && now - lastParticle > 0.55) Spawn('s', 1);
                    if (now > stateUntil)
                    {
                        directed = false;
                        destination = null;
                        Enter(K.Sit, U.Rand(3, 6));
                    }
                    break;
                case K.Held:
                    break;
                case K.Fall:
                    vy += 2400 * dpi * dt;
                    posY += vy * dt;
                    double g = Ground();
                    if (posY >= g)
                    {
                        posY = g;
                        vy = 0;
                        hopStart = now - 0.05;
                        Enter(K.Sit, U.Rand(2, 5));
                    }
                    break;
            }

            // Keep on screen horizontally (e.g. after the taskbar or resolution changes).
            if (!dragging && state != K.Fall && state != K.Walk)
            {
                var b = Bounds();
                posX = U.Clamp(posX, b.lo, b.hi);
                if (state != K.Held) posY = Ground();
            }

            // Blinks and ear twitches while sitting.
            if (now > nextBlink) { blinkUntil = now + 0.16; nextBlink = now + U.Rand(2.5, 6); }
            if (now > nextTwitch) { twitchUntil = now + 0.3; nextTwitch = now + U.Rand(7, 16); }

            UpdateParticles(dt);
            UpdateBall(now);
            bool redraw = Render(now, force: false);

            bool hopping = now - hopStart < 0.34;
            double hop = hopping ? 14 * Math.Sin(Math.PI * (now - hopStart) / 0.34) * scale / 2.5 : 0;
            Place(hop, redraw);

            if (state == K.Fall || state == K.Held || hopping || now - hopStart < 0.4) Schedule(1.0 / 30);
            else if (state == K.Walk) Schedule(1.0 / 30);
            else if (ballRoll.HasValue) Schedule(1.0 / 30);
            else if (state == K.Crouch || state == K.Swat) Schedule(1.0 / 12);
            else if (state == K.Sleep) Schedule(1.0 / 4);
            else Schedule(1.0 / 8);
        }

        // Particles (hearts, z's, notes)

        private void Spawn(char kind, int count)
        {
            lastParticle = U.Now;
            for (int i = 0; i < count; i++)
            {
                double x, y;
                double w = Species.CanvasW, h = Species.CanvasH;
                switch (kind)
                {
                    case 'z': x = facingRight ? w * 0.75 : w * 0.17; y = h * 0.62; break;
                    case 'n':
                    case 'b': x = w * 0.68; y = 6; break;
                    case 's': x = U.Rand(w * 0.3, w * 0.62); y = 0; break;
                    default:
                        if (state == K.Sleep) { x = facingRight ? w * 0.8 : w * 0.06; y = h * 0.6; }
                        else { x = U.Rand(w * 0.3, w * 0.6); y = 10; }
                        break;
                }
                particles.Add(new Particle { Kind = kind, X = x, Y = y, Age = 0, Seed = U.Rand(0, 6) });
            }
        }

        private void SpawnHeartAtNose()
        {
            lastParticle = U.Now;
            double w = Species.CanvasW, nose = Species.NoseColumn;
            particles.Add(new Particle { Kind = 'h', X = facingRight ? nose - 4 : w - nose - 1, Y = Species.CanvasH * 0.3 });
        }

        private void UpdateParticles(double dt)
        {
            for (int i = 0; i < particles.Count; i++)
            {
                var p = particles[i];
                p.Age += dt;
                p.Y += dt * (p.Kind == 's' ? 9 : p.Kind == 'z' ? -4 : -7);
                p.X += Math.Sin(p.Age * 3 + p.Seed) * dt * 3;
                particles[i] = p;
            }
            particles.RemoveAll(p => p.Age > 2.2 || p.Y < -4);
        }

        private static readonly Dictionary<char, string[]> shapes = new Dictionary<char, string[]>
        {
            ['h'] = new[] { "hh.hh", "hhhhh", ".hhh.", "..h.." },
            ['z'] = new[] { "zzzz", "..z.", ".z..", "zzzz" },
            ['n'] = new[] { "..zz", "..z.", "..z.", "zzz.", "zz.." },
            ['b'] = new[] { "z.z", "z.z", "z.z", "...", "z.z" },          // "!!" for a woof
            ['s'] = new[] { ".z.", "z.z", ".z." },                         // a snowflake to catch
        };

        // Render

        /// Draws the current frame into the window; returns true when the picture changed.
        private bool Render(double now, bool force)
        {
            PetAction action;
            switch (state)
            {
                case K.Sit: action = PetAction.Sit; break;
                case K.Walk: action = running ? PetAction.Run : PetAction.Walk; break;
                case K.Sleep: action = PetAction.Sleep; break;
                case K.Purr: action = PetAction.Purr; break;
                case K.Meow: action = PetAction.Meow; break;
                case K.Held: action = PetAction.Held; break;
                case K.Fall: action = PetAction.Fall; break;
                case K.Stretch: action = PetAction.Stretch; break;
                case K.Crouch: action = PetAction.Crouch; break;
                case K.Swat: action = PetAction.Swat; break;
                default: action = poseAction; break;
            }
            var anim = Species.Animations.TryGetValue(action, out var a) ? a : new PetAnimation(1, 1);
            int frame;
            if (action == PetAction.Walk) frame = (int)(walked / (5 * scale)) % anim.Frames;
            else if (action == PetAction.Run) frame = (int)(walked / (6 * scale)) % anim.Frames;
            else if (action == PetAction.Swat) frame = Math.Min(anim.Frames - 1, (int)((now - stateStart) * anim.Fps));
            else frame = (int)((now - stateStart) * anim.Fps) % anim.Frames;
            var mods = new PetMods
            {
                Blink = action == PetAction.Sit && now < blinkUntil,
                EarTwitch = action == PetAction.Sit && now < twitchUntil,
            };
            bool flip = !facingRight && action.IsSideView();
            string key = action + "-" + frame + "-" + mods.Blink + "-" + mods.EarTwitch + "-" + flip;
            if (!cache.TryGetValue(key, out var grid))
            {
                grid = Species.Draw(action, frame, mods);
                if (flip) grid = grid.Flipped();
                cache[key] = grid;
            }
            if (particles.Count == 0)
            {
                if (key == shownKey && !force) return false;
                shownKey = key;
                Draw(grid);
                return true;
            }
            shownKey = "";
            var g = grid.Copy();
            foreach (var p in particles)
            {
                if (!shapes.TryGetValue(p.Kind, out var shape)) continue;
                bool fading = p.Age > 1.7;   // drop every other pixel in the last half-second
                for (int r = 0; r < shape.Length; r++)
                    for (int col = 0; col < shape[r].Length; col++)
                    {
                        char ch = shape[r][col];
                        if (ch == '.') continue;
                        int x = (int)p.X + col, y = (int)p.Y + r;
                        if (fading && (x + y) % 2 == 0) continue;
                        g[x, y] = ch;
                    }
            }
            Draw(g);
            return true;
        }

        private void Draw(PixelGrid g)
        {
            window.Clear();
            g.Render(window.Bits, window.Width, window.Height, 0, 0, scale, Species.Palette);
        }
    }
}
