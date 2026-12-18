using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows.Forms;

namespace SnowyCat
{
    /// Little scenes between the pets, every few minutes when two or more are free on one screen:
    ///
    /// - Two pets: snuggle (walk up, boop noses, nap side by side with hearts) and chase
    ///   (an invitation, one runs off, the other zooms after, hearts). Noodle also greets a cat
    ///   (bow and woof, the cat mews back, both happy). Mochi nibbles Waffles' bottom or ear.
    /// - All three: parade (Noodle leads, the cats follow in a line) and pile-up nap
    ///   (Noodle sploots in the middle, a cat curled at each end).
    ///
    /// A scene is a list of steps; each step starts something and waits until it's done (or times
    /// out). If you pick up, click or stroke a pet mid-scene, the scene ends and everyone carries on.
    internal sealed class PetDirector
    {
        private readonly List<PetController> pets;
        private readonly Timer timer = new Timer { Interval = 250 };

        private sealed class Step
        {
            public Action Start;
            public Func<bool> Done;
            public double Timeout;
        }

        private List<Step> steps = new List<Step>();
        private int index;
        private double stepStart;
        private List<PetController> cast = new List<PetController>();
        private double nextTry = U.Now + 45;
        /// `--scenes` on the command line: a scene every few seconds, to watch them all.
        private readonly bool demo = Environment.GetCommandLineArgs().Contains("--scenes");
        private readonly string onlyScene = Environment.GetCommandLineArgs()
            .Where(a => a.StartsWith("--scene=")).Select(a => a.Substring(8)).FirstOrDefault();

        public PetDirector(List<PetController> pets)
        {
            this.pets = pets;
            if (demo) nextTry = U.Now + 8;
            timer.Tick += (s, e) => Tick();
            timer.Start();
        }

        /// Start a scene right away if anyone is free (Settings button).
        public void BringTogether()
        {
            if (cast.Count == 0) TryStart(true);
        }

        // Running scenes

        private void Tick()
        {
            double now = U.Now;
            if (!Settings.C.petsTogether)
            {
                if (cast.Count > 0) End(60);
                return;
            }
            if (cast.Count == 0)
            {
                if (now > nextTry) TryStart(false);
                return;
            }
            if (cast.Any(p => !p.IsShown || !p.IsDirected)) { End(90); return; }
            var s = steps[index];
            if (s.Done()) Advance();
            else if (now - stepStart > s.Timeout) Advance();
        }

        private bool Begin(string name, List<PetController> who, List<Step> list)
        {
            if (onlyScene != null && onlyScene != name) return false;
            cast = who;
            steps = list;
            index = -1;
            Advance();
            return true;
        }

        private void Advance()
        {
            index++;
            if (index >= steps.Count)
            {
                End(demo ? 10 : U.Rand(150, 300));
                return;
            }
            stepStart = U.Now;
            steps[index].Start();
        }

        private void End(double pause)
        {
            foreach (var p in cast) p.Release();
            cast = new List<PetController>();
            steps = new List<Step>();
            nextTry = U.Now + (demo ? Math.Min(pause, 10) : pause);
        }

        private static Step Wait(double seconds, Action start = null) =>
            new Step { Start = start ?? (() => { }), Done = () => false, Timeout = seconds };

        private static Step Arrive(IEnumerable<PetController> who, Action start, double timeout = 40)
        {
            var list = who.ToList();
            return new Step { Start = start, Done = () => list.All(p => p.HasArrived), Timeout = timeout };
        }

        // Choosing a scene

        private void TryStart(bool force)
        {
            nextTry = U.Now + (demo ? 3 : 25);
            var free = pets.Where(p => p.IsFree).ToList();
            if (free.Count == 0) return;
            var screen = free[0].Screen;
            free = free.Where(p => p.Screen.Handle == screen.Handle).ToList();
            if (free.Count < 2) return;
            if (!force && !demo && U.Rng.NextDouble() >= 0.45) return;

            var dog = free.FirstOrDefault(p => p.IsDog);
            var bear = free.FirstOrDefault(p => p.IsBear);
            var cats = free.Where(p => !p.IsDog && !p.IsBear).ToList();
            var options = new List<(double weight, Func<bool> run)>();
            if (dog != null && cats.Count >= 2)
            {
                var followers = cats.ToList();
                if (bear != null) followers.Add(bear);
                options.Add((3, () => Parade(dog, followers)));
                options.Add((3, () => PileNap(dog, cats)));
            }
            if (bear != null)
            {
                var friends = free.Where(p => p != bear).ToList();
                var f = U.Pick(friends);
                options.Add((2.2, () => BearHug(bear, f)));
                options.Add((2.2, () => HoneyShare(bear, f)));
                options.Add((1.2, () => Snuggle(bear, f)));
                options.Add((1.8, () => SnowCatch(bear, friends.OrderBy(_ => U.Rng.Next()).Take(2).ToList())));
                if (friends.Count >= 2)
                {
                    options.Add((2, () => BearNap(bear, friends.OrderBy(_ => U.Rng.Next()).Take(2).ToList())));
                    if (dog == null) options.Add((1.5, () => Parade(bear, friends)));
                }
                if (dog != null)
                {
                    options.Add((1.5, () => Chase(dog, bear)));
                    options.Add((1.3, () => Greet(dog, bear)));
                }
                if (cats.Count > 0)
                {
                    var c = U.Pick(cats);
                    options.Add((1.2, () => Chase(c, bear)));
                }
            }
            if (dog != null && cats.Count > 0)
            {
                var c = U.Pick(cats);
                options.Add((2, () => Greet(dog, c)));
                options.Add((2, () => Chase(dog, c)));
                options.Add((1.5, () => Snuggle(dog, c)));
            }
            if (cats.Count >= 2)
            {
                var mochi = cats.FirstOrDefault(p => p.Species.Id == "mochi") ?? cats[0];
                var other = cats.FirstOrDefault(p => p != mochi) ?? cats[1];
                options.Add((2, () => Snuggle(cats[0], cats[1])));
                options.Add((1.5, () => Chase(mochi, other)));
                if (mochi.Species.Id == "mochi" && other.Species.Id == "waffles")
                {
                    options.Add((1.6, () => ButtNibble(mochi, other)));
                    options.Add((1.4, () => EarNibble(mochi, other)));
                }
            }
            // Try in a weighted-random order until one fits on screen.
            var pool = options.ToList();
            while (pool.Count > 0)
            {
                double total = pool.Sum(o => o.weight);
                double r = U.Rand(0, total);
                int i = 0;
                for (; i < pool.Count - 1; i++)
                {
                    r -= pool[i].weight;
                    if (r < 0) break;
                }
                if (pool[i].run()) return;
                pool.RemoveAt(i);
            }
        }

        private static bool Fits(double x, PetController p) => x >= p.AllowedX.lo && x <= p.AllowedX.hi;

        // Scenes

        /// Walk up, boop noses, nap side by side.
        private bool Snuggle(PetController a, PetController b)
        {
            var (l, r) = a.CentreX <= b.CentreX ? (a, b) : (b, a);
            double mid = (l.CentreX + r.CentreX) / 2;
            mid = Math.Min(Math.Max(mid, l.AllowedX.lo + l.NoseOffset(true) + 2),
                           r.AllowedX.hi + r.NoseOffset(false) - 2);
            double lx = mid - l.NoseOffset(true) + 1;
            double rx = mid - r.NoseOffset(false) - 1;
            if (!Fits(lx, l) || !Fits(rx, r)) return false;
            double nap = U.Rand(50, 100);
            return Begin("snuggle", new List<PetController> { l, r }, new List<Step>
            {
                Arrive(new[] { l, r }, () => { l.GoTo(lx, true); r.GoTo(rx, false); }),
                Wait(2.6, () => { l.Heart(); r.Heart(); }),
                Wait(nap, () => { l.Nap(nap + 5, true); r.Nap(nap + 5, true); }),
            });
        }

        /// An invitation (play bow or crouch), the runner dashes off, the chaser zooms after.
        private bool Chase(PetController c, PetController r)
        {
            double s = r.Dpi;
            bool right = r.CentreX >= c.CentreX;
            var b = r.AllowedX;
            double rTarget = right ? b.hi - U.Rand(0, 60 * s) : b.lo + U.Rand(0, 60 * s);
            if (Math.Abs(rTarget - r.X) <= 220 * s) return false;
            double cTarget = right ? rTarget + r.Width * 0.2 - c.NoseOffset(true)
                                   : rTarget + r.Width * 0.8 - c.NoseOffset(false);
            return Begin("chase", new List<PetController> { c, r }, new List<Step>
            {
                Wait(1.5, () =>
                {
                    if (c.IsBear) c.Hold(PetAction.Wave); else c.Hold(c.IsDog ? PetAction.Bow : PetAction.Crouch, right);
                    r.Hold(PetAction.Stand, !right);
                    c.Speak();
                }),
                Wait(0.45, () => r.GoTo(rTarget, right, 175, true)),
                Arrive(new[] { c, r }, () => c.GoTo(cTarget, right, 165, true), 25),
                Wait(2.6, () =>
                {
                    r.Hold(PetAction.Stand, !right);
                    c.Hold(c.IsDog ? PetAction.Bow : PetAction.Stand, right);
                    r.Heart(); c.Heart();
                }),
            });
        }

        /// Noodle trots up to a cat, bows and woofs; the cat mews back; both are delighted.
        private bool Greet(PetController d, PetController c)
        {
            bool dogFacesRight = c.CentreX > d.CentreX;
            double catNose = c.X + c.NoseOffset(!dogFacesRight);
            double dx = dogFacesRight ? catNose - d.NoseOffset(true) - 3 * d.Pixel
                                      : catNose - d.NoseOffset(false) + 3 * d.Pixel;
            if (!Fits(dx, d)) return false;
            return Begin("greet", new List<PetController> { d, c }, new List<Step>
            {
                Arrive(new[] { d }, () =>
                {
                    c.Hold(PetAction.Stand, !dogFacesRight);
                    d.GoTo(dx, dogFacesRight);
                }, 30),
                Wait(1.4, () => { d.Hold(PetAction.Bow, dogFacesRight); d.Speak(); }),
                Wait(1.2, () => { c.Hold(PetAction.Meow); c.Speak(); d.Hold(PetAction.Stand, dogFacesRight); }),
                Wait(2.6, () => { c.Hold(PetAction.Purr); d.Hold(PetAction.Purr); c.Heart(); d.Heart(); }),
            });
        }

        /// Mochi sneaks up behind Waffles and nibbles his bottom. He jumps, turns round, she bolts
        /// and he trots after her; they end up nose to nose with hearts.
        private bool ButtNibble(PetController l, PetController t)
        {
            double s = l.Dpi;
            bool mochiLeft = l.CentreX < t.CentreX;
            bool tFace = mochiLeft;                 // Waffles looks away from Mochi
            bool lFace = mochiLeft;                 // Mochi looks at Waffles
            double butt = tFace ? t.X + 6 * t.Pixel : t.X + t.Width - 6 * t.Pixel;
            double lx = butt - l.NoseOffset(lFace);
            double away = mochiLeft ? -1 : 1;
            double lRun = lx + away * 170 * s;
            double tRun = mochiLeft ? lRun + l.Width * 0.8 - t.NoseOffset(false)
                                    : lRun + l.Width * 0.2 - t.NoseOffset(true);
            if (!Fits(lx, l) || !Fits(lRun, l) || !Fits(tRun, t)) return false;
            return Begin("buttNibble", new List<PetController> { l, t }, new List<Step>
            {
                Arrive(new[] { l }, () =>
                {
                    t.Hold(PetAction.Stand, tFace);
                    l.GoTo(lx, lFace, l.Species.WalkSpeed * 0.8);
                }, 40),
                Wait(1.0, () => l.Hold(PetAction.Crouch, lFace)),
                Wait(0.9, () => l.Hold(PetAction.Nibble, lFace)),
                Wait(1.3, () => { t.Hold(PetAction.Startle, tFace); t.Hop(); t.Speak(); }),
                Wait(0.9, () => { t.Hold(PetAction.Stand, !tFace); l.Hold(PetAction.Stand, lFace); }),
                Wait(0.35, () => l.GoTo(lRun, !lFace, 150, true)),
                Arrive(new[] { l, t }, () => t.GoTo(tRun, !tFace, 95), 15),
                Wait(2.6, () =>
                {
                    l.Hold(PetAction.Stand, lFace);
                    t.Hold(PetAction.Stand, !tFace);
                    l.Heart(); t.Heart();
                }),
            });
        }

        /// Waffles dozes off; Mochi tiptoes over and gently chews his ear. He wakes with a start,
        /// gets up, and they make up with a nose boop.
        private bool EarNibble(PetController l, PetController t)
        {
            bool mochiRight = l.CentreX > t.CentreX;
            bool tFace = mochiRight;                // Waffles' head points towards Mochi
            bool lFace = !mochiRight;               // Mochi faces Waffles
            double ear = tFace ? t.X + 29 * t.Pixel : t.X + t.Width - 29 * t.Pixel;
            double lx = ear - l.NoseOffset(lFace);
            double tNose = t.X + t.NoseOffset(tFace);
            double lBack = tNose - l.NoseOffset(lFace) + (lFace ? -1 : 1) * 2 * l.Pixel;
            if (!Fits(lx, l) || !Fits(lBack, l)) return false;
            return Begin("earNibble", new List<PetController> { l, t }, new List<Step>
            {
                Wait(2.5, () => { t.Nap(90, false, tFace); l.Hold(PetAction.Sit); }),
                Arrive(new[] { l }, () => l.GoTo(lx, lFace, l.Species.WalkSpeed * 0.7), 40),
                Wait(0.8, () => l.Hold(PetAction.Stand, lFace)),
                Wait(1.8, () => l.Hold(PetAction.Nibble, lFace)),
                Wait(1.2, () => { t.Hold(PetAction.Startle, tFace); t.Hop(); t.Speak(); }),
                Arrive(new[] { l }, () => { t.Hold(PetAction.Stand, tFace); l.GoTo(lBack, lFace, 60); }, 6),
                Wait(2.6, () => { l.Heart(); t.Heart(); t.Hold(PetAction.Stand, tFace); }),
            });
        }

        /// Mishytka waves, walks over and gives a friend a big bear hug; the friend purrs.
        private bool BearHug(PetController b, PetController f)
        {
            bool right = f.CentreX > b.CentreX;           // Mishytka faces his friend
            // Line up his paws (column 37 of the hug pose) with the friend's middle.
            double bx = f.CentreX - b.Offset(right ? 36 : 37, right) + (right ? -2 : 2) * b.Pixel;
            if (!Fits(bx, b)) return false;
            return Begin("bearHug", new List<PetController> { b, f }, new List<Step>
            {
                Arrive(new[] { b }, () => { f.Hold(PetAction.Sit); b.GoTo(bx, right); }, 40),
                Wait(1.6, () => { b.Hold(PetAction.Wave); b.Speak(); }),
                Wait(3.4, () => { b.Hold(PetAction.Hug, right); f.Hold(PetAction.Purr); b.Heart(); f.Heart(); }),
                Wait(1.6, () => { b.Heart(); f.Heart(); }),
                Wait(2.2, () => { b.Hold(PetAction.Purr); f.Hold(PetAction.Purr); }),
            });
        }

        /// Mishytka is having honey; a friend wanders over, he holds out the pot, they share.
        private bool HoneyShare(PetController b, PetController f)
        {
            bool right = f.CentreX > b.CentreX;
            // The pot in the "offer" pose spans columns 30–41 (facing right).
            double potEdge = right ? b.X + 41 * b.Pixel : b.X + (b.Species.CanvasW - 41) * b.Pixel;
            double fx = potEdge - f.NoseOffset(!right) + (right ? 1 : -1) * f.Pixel;
            if (!Fits(fx, f)) return false;
            return Begin("honeyShare", new List<PetController> { b, f }, new List<Step>
            {
                Arrive(new[] { f }, () => { b.Hold(PetAction.Honey); f.GoTo(fx, !right); }, 40),
                Wait(1.4, () => { b.Hold(PetAction.Offer, right); b.Speak(); }),
                Wait(3.2, () => f.Hold(PetAction.Nibble, !right)),
                Wait(2.8, () => { f.Hold(PetAction.Purr); b.Hold(PetAction.Honey); f.Heart(); b.Heart(); }),
                Wait(2.0, () => b.Heart()),
            });
        }

        /// Everyone gathers round Mishytka and they catch snowflakes on their tongues.
        private bool SnowCatch(PetController b, List<PetController> friends)
        {
            var xs = new List<double>();
            bool firstLeft = friends[0].CentreX < b.CentreX;
            for (int i = 0; i < friends.Count; i++)
            {
                bool left = i == 0 ? firstLeft : !firstLeft;
                xs.Add(left ? b.X - friends[i].Width * 0.82 : b.X + b.Width - friends[i].Width * 0.18);
            }
            for (int i = 0; i < friends.Count; i++) if (!Fits(xs[i], friends[i])) return false;
            var all = new List<PetController> { b };
            all.AddRange(friends);
            return Begin("snowCatch", all, new List<Step>
            {
                Arrive(friends, () =>
                {
                    b.Hold(PetAction.Sit);
                    for (int i = 0; i < friends.Count; i++) friends[i].GoTo(xs[i], xs[i] < b.X);
                }, 40),
                Wait(1.4, () => { b.Hold(PetAction.Wave); b.Speak(); }),
                Wait(6, () => all.ForEach(p => p.Hold(PetAction.LookUp))),
                Wait(2.8, () => all.ForEach(p => { p.Hold(PetAction.Purr); p.Heart(); })),
            });
        }

        /// Mishytka curls up for a nap; one friend snuggles at his back, one nose to nose.
        private bool BearNap(PetController b, List<PetController> friends)
        {
            var sorted = friends.OrderBy(c => c.CentreX).ToList();
            var lc = sorted[0];
            var rc = sorted[sorted.Count - 1];
            double bx = b.X;
            double Lcx(double x) => x + 5 * b.Pixel - lc.NoseOffset(true);
            double Rcx(double x) => x + 45 * b.Pixel - rc.NoseOffset(false);
            if (Lcx(bx) < lc.AllowedX.lo) bx += lc.AllowedX.lo - Lcx(bx);
            if (Rcx(bx) > rc.AllowedX.hi) bx -= Rcx(bx) - rc.AllowedX.hi;
            if (!Fits(bx, b) || !Fits(Lcx(bx), lc) || !Fits(Rcx(bx), rc)) return false;
            double nap = U.Rand(60, 110);
            var all = new List<PetController> { b, lc, rc };
            double fbx = bx;
            return Begin("bearNap", all, new List<Step>
            {
                Arrive(all, () =>
                {
                    b.GoTo(fbx, true);
                    lc.GoTo(Lcx(fbx), true);
                    rc.GoTo(Rcx(fbx), false);
                }),
                Wait(1.8, () => { b.Hold(PetAction.Wave); b.Speak(); }),
                Wait(2.0, () => all.ForEach(p => p.Heart())),
                Wait(nap, () => all.ForEach(p => p.Nap(nap + 5, true, p != rc))),
            });
        }

        /// Noodle leads, the cats line up behind him and they all march along together.
        private bool Parade(PetController leader, List<PetController> followers)
        {
            double s = leader.Dpi;
            var b = leader.AllowedX;
            bool right = (b.hi - leader.X) >= (leader.X - b.lo);
            // Line-up positions behind the leader, nose to tail.
            var xs = new List<double>();
            double prevX = leader.X, prevW = leader.Width, prevPixel = leader.Pixel;
            foreach (var f in followers)
            {
                double x = right ? prevX + 2 * prevPixel - f.NoseOffset(true) - 4 * s
                                 : prevX + prevW - 2 * prevPixel - f.NoseOffset(false) + 4 * s;
                xs.Add(x);
                prevX = x; prevW = f.Width; prevPixel = f.Pixel;
            }
            double room = right ? b.hi - leader.X : leader.X - b.lo;
            double distance = Math.Min(room - 10 * s, 380 * s);
            if (distance <= 150 * s) return false;
            for (int i = 0; i < followers.Count; i++) if (!Fits(xs[i], followers[i])) return false;
            double step = right ? distance : -distance;
            var everyone = new List<PetController> { leader };
            everyone.AddRange(followers);
            return Begin("parade", everyone, new List<Step>
            {
                Arrive(followers, () =>
                {
                    leader.Hold(PetAction.Stand, right);
                    for (int i = 0; i < followers.Count; i++) followers[i].GoTo(xs[i], right);
                }, 40),
                Wait(1.0, () => leader.Speak()),
                Arrive(everyone, () =>
                {
                    leader.GoTo(leader.X + step, right, 48);
                    for (int i = 0; i < followers.Count; i++) followers[i].GoTo(xs[i] + step, right, 48);
                }, 30),
                Wait(2.6, () =>
                {
                    if (leader.IsBear) leader.Hold(PetAction.Wave); else leader.Hold(PetAction.Bow, right);
                    leader.Speak();
                    foreach (var f in followers) { f.Hold(PetAction.Purr); f.Heart(); }
                }),
            });
        }

        /// Noodle sploots in the middle; one cat curls up by his fluffy bottom, the other nose to nose.
        private bool PileNap(PetController d, List<PetController> cats)
        {
            var sorted = cats.OrderBy(c => c.CentreX).ToList();
            var lc = sorted[0];
            var rc = sorted[sorted.Count - 1];
            double dx = d.X;
            // left cat faces right, nose at Noodle's bottom; right cat faces left, nose at his nose
            double Lcx(double x) => x + 7 * d.Pixel - lc.NoseOffset(true);
            double Rcx(double x) => x + 42 * d.Pixel - rc.NoseOffset(false);
            if (Lcx(dx) < lc.AllowedX.lo) dx += lc.AllowedX.lo - Lcx(dx);
            if (Rcx(dx) > rc.AllowedX.hi) dx -= Rcx(dx) - rc.AllowedX.hi;
            if (!Fits(dx, d) || !Fits(Lcx(dx), lc) || !Fits(Rcx(dx), rc)) return false;
            double nap = U.Rand(60, 110);
            var all = new List<PetController> { d, lc, rc };
            double fdx = dx;
            return Begin("pileNap", all, new List<Step>
            {
                Arrive(all, () =>
                {
                    d.GoTo(fdx, true);
                    lc.GoTo(Lcx(fdx), true);
                    rc.GoTo(Rcx(fdx), false);
                }),
                Wait(2.2, () => all.ForEach(p => p.Heart())),
                Wait(nap, () => all.ForEach(p => p.Nap(nap + 5, true))),
            });
        }
    }
}
