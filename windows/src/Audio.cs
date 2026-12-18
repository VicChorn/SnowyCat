using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace SnowyCat
{
    /// One sound being played: a buffer of samples, looping or once.
    internal sealed class Voice
    {
        public float[] L, R;
        public int Pos;
        public bool Loop;
        public volatile float Volume;
        public volatile bool Stopped;
    }

    /// A tiny software mixer on top of the classic Windows waveOut API.
    /// The sound device is only open while something is playing.
    internal static class Audio
    {
        public const int Rate = 44100;
        private const int FramesPerBuffer = 2048;     // ≈ 46 ms
        private const int BufferCount = 3;

        private static readonly List<Voice> voices = new List<Voice>();
        private static readonly object gate = new object();
        private static readonly AutoResetEvent wake = new AutoResetEvent(false);
        private static Thread thread;

        public static Voice Play(float[] left, float[] right, bool loop, double volume)
        {
            var v = new Voice { L = left, R = right ?? left, Loop = loop, Volume = (float)volume };
            lock (gate) voices.Add(v);
            if (thread == null)
            {
                thread = new Thread(Run) { IsBackground = true, Name = "SnowyCat sound", Priority = ThreadPriority.AboveNormal };
                thread.Start();
            }
            wake.Set();
            return v;
        }

        private static void Run()
        {
            IntPtr device = IntPtr.Zero;
            var headers = new IntPtr[BufferCount];
            var data = new IntPtr[BufferCount];
            var queued = new bool[BufferCount];
            int hdrSize = Marshal.SizeOf(typeof(Native.WAVEHDR));
            int flagsOffset = (int)Marshal.OffsetOf(typeof(Native.WAVEHDR), "dwFlags");
            int bytesPerBuffer = FramesPerBuffer * 4;
            var mixL = new float[FramesPerBuffer];
            var mixR = new float[FramesPerBuffer];
            var pcm = new short[FramesPerBuffer * 2];
            double idleSince = -1;

            void Close()
            {
                if (device == IntPtr.Zero) return;
                Native.waveOutReset(device);
                for (int i = 0; i < BufferCount; i++)
                {
                    Native.waveOutUnprepareHeader(device, headers[i], hdrSize);
                    Marshal.FreeHGlobal(headers[i]);
                    Marshal.FreeHGlobal(data[i]);
                    queued[i] = false;
                }
                Native.waveOutClose(device);
                device = IntPtr.Zero;
            }

            bool Open()
            {
                var fmt = new Native.WAVEFORMATEX
                {
                    wFormatTag = 1, nChannels = 2, nSamplesPerSec = Rate, wBitsPerSample = 16,
                    nBlockAlign = 4, nAvgBytesPerSec = Rate * 4, cbSize = 0,
                };
                if (Native.waveOutOpen(out device, -1, ref fmt, IntPtr.Zero, IntPtr.Zero, 0) != 0)
                {
                    device = IntPtr.Zero;
                    return false;
                }
                for (int i = 0; i < BufferCount; i++)
                {
                    data[i] = Marshal.AllocHGlobal(bytesPerBuffer);
                    headers[i] = Marshal.AllocHGlobal(hdrSize);
                    var h = new Native.WAVEHDR { lpData = data[i], dwBufferLength = (uint)bytesPerBuffer };
                    Marshal.StructureToPtr(h, headers[i], false);
                    Native.waveOutPrepareHeader(device, headers[i], hdrSize);
                    queued[i] = false;
                }
                return true;
            }

            while (true)
            {
                bool any;
                lock (gate)
                {
                    voices.RemoveAll(v => v.Stopped);
                    any = voices.Count > 0;
                }
                if (!any)
                {
                    if (device == IntPtr.Zero) { wake.WaitOne(); continue; }
                    if (idleSince < 0) idleSince = U.Now;
                    else if (U.Now - idleSince > 1.5) { Close(); continue; }
                }
                else idleSince = -1;

                if (device == IntPtr.Zero && !Open())
                {
                    // No sound device: drop what was asked for and wait for the next request.
                    lock (gate) voices.Clear();
                    Thread.Sleep(500);
                    continue;
                }

                for (int i = 0; i < BufferCount; i++)
                {
                    uint flags = (uint)Marshal.ReadInt32(headers[i], flagsOffset);
                    if (queued[i] && (flags & Native.WHDR_DONE) == 0) continue;
                    Mix(mixL, mixR);
                    for (int k = 0; k < FramesPerBuffer; k++)
                    {
                        pcm[k * 2] = ToShort(mixL[k]);
                        pcm[k * 2 + 1] = ToShort(mixR[k]);
                    }
                    Marshal.Copy(pcm, 0, data[i], pcm.Length);
                    Marshal.WriteInt32(headers[i], flagsOffset, (int)(flags & ~Native.WHDR_DONE));
                    Native.waveOutWrite(device, headers[i], hdrSize);
                    queued[i] = true;
                }
                Thread.Sleep(10);
            }
        }

        private static short ToShort(float v)
        {
            if (v > 1) v = 1; else if (v < -1) v = -1;
            return (short)(v * 32000);
        }

        private static void Mix(float[] l, float[] r)
        {
            Array.Clear(l, 0, l.Length);
            Array.Clear(r, 0, r.Length);
            lock (gate)
            {
                foreach (var v in voices)
                {
                    if (v.Stopped) continue;
                    float vol = v.Volume;
                    int n = v.L.Length;
                    for (int k = 0; k < l.Length; k++)
                    {
                        if (v.Pos >= n)
                        {
                            if (v.Loop && n > 0) v.Pos = 0;
                            else { v.Stopped = true; break; }
                        }
                        l[k] += v.L[v.Pos] * vol;
                        r[k] += v.R[v.Pos] * vol;
                        v.Pos++;
                    }
                }
            }
        }
    }

    /// Two-pole resonator (band-pass) used for vowel formants.
    internal struct Resonator
    {
        private double y1, y2;
        public double Run(double x, double freq, double bw, double rate)
        {
            double r = Math.Exp(-Math.PI * bw / rate);
            double a1 = 2 * r * Math.Cos(2 * Math.PI * freq / rate), a2 = -r * r;
            double y = (1 - r) * x + a1 * y1 + a2 * y2;
            y2 = y1; y1 = y;
            return y;
        }
    }

    /// A repeatable pseudo-random source, so every sound comes out the same each time.
    internal sealed class Lcg
    {
        private ulong seed;
        public Lcg(ulong seed) { this.seed = seed; }
        private ulong Next() { unchecked { seed = seed * 6364136223846793005UL + 1442695040888963407UL; } return seed; }
        /// -1…1
        public double Noise() => (double)(Next() >> 11) / (1UL << 53) * 2 - 1;
        /// 0…1
        public float Unit() => (float)(Next() >> 40) / (1 << 24);
    }

    /// Synthesised pet sounds: a soft "mew" (harmonic voice through moving vowel formants) and a
    /// looping purr; for the dog a "woof woof" and happy panting.
    internal sealed class PetSound
    {
        private readonly PetVoice voice;
        private float[][] meows;
        private float[] purr;
        private Voice meowVoice, purrVoice;

        public PetSound(PetVoice voice) { this.voice = voice; }

        private void Prepare()
        {
            if (meows != null) return;
            if (voice.Kind == VoiceKind.Dog)
            {
                meows = new[] { RenderBark(0.95), RenderBark(1.0), RenderBark(1.06) };
                purr = RenderPant();
            }
            else if (voice.Kind == VoiceKind.Bear)
            {
                meows = new[] { RenderGrowl(0.94), RenderGrowl(1.0), RenderGrowl(1.08) };
                purr = RenderHum();
            }
            else
            {
                meows = new[] { RenderMeow(0.95), RenderMeow(1.0), RenderMeow(1.08) };
                purr = RenderPurr();
            }
        }

        public void Meow(double volume)
        {
            if (volume <= 0.001) return;
            Prepare();
            if (meowVoice != null) meowVoice.Stopped = true;
            var m = U.Pick(meows);
            meowVoice = Audio.Play(m, m, false, volume * volume);
        }

        public void SetPurring(bool on, double volume)
        {
            bool want = on && volume > 0.001;
            if (purrVoice != null) purrVoice.Volume = (float)(volume * volume * 0.8);
            if (want == (purrVoice != null)) return;
            if (want)
            {
                Prepare();
                purrVoice = Audio.Play(purr, purr, true, volume * volume * 0.8);
            }
            else
            {
                purrVoice.Stopped = true;
                purrVoice = null;
            }
        }

        private static float[] Normalise(double[] x, double level)
        {
            double peak = 1e-6;
            foreach (var v in x) peak = Math.Max(peak, Math.Abs(v));
            var o = new float[x.Length];
            for (int i = 0; i < x.Length; i++) o[i] = (float)(x[i] / peak * level);
            return o;
        }

        private float[] RenderMeow(double pitchScale)
        {
            double rate = Audio.Rate;
            int n = (int)(rate * voice.MeowLength);
            double phase = 0;
            var f1 = new Resonator(); var f2 = new Resonator(); var f3 = new Resonator();
            var rnd = new Lcg(99);
            var o = new double[n];
            for (int i = 0; i < n; i++)
            {
                double t = (double)i / n;
                // pitch: rise then fall ("mi-aaow")
                double shape = t < 0.3 ? 1 + 0.3 * (t / 0.3) : 1.3 - 0.45 * ((t - 0.3) / 0.7);
                double f0 = voice.MeowPitch * pitchScale * shape * (1 + 0.012 * Math.Sin(2 * Math.PI * 6 * i / rate));
                phase += f0 / rate;
                if (phase > 1) phase -= 1;
                double src = 0;
                for (int k = 1; k <= 10; k++) src += Math.Sin(2 * Math.PI * k * phase) / k;
                src += rnd.Noise() * 0.08;
                // vowel: "i" → "a" → "o"
                double v1 = t < 0.35 ? 450 + 550 * (t / 0.35) : 1000 - 350 * ((t - 0.35) / 0.65);
                double v2 = t < 0.35 ? 2400 - 800 * (t / 0.35) : 1600 - 500 * ((t - 0.35) / 0.65);
                double s = f1.Run(src, v1, 160, rate) * 1.0
                         + f2.Run(src, v2, 220, rate) * 0.6
                         + f3.Run(src, 3200, 400, rate) * 0.15;
                double env = Math.Min(1, t / 0.08) * Math.Min(1, (1 - t) / 0.35);
                o[i] = s * env;
            }
            return Normalise(o, 0.55);
        }

        /// "Woof woof": two short, bright barks.
        private float[] RenderBark(double pitchScale)
        {
            double rate = Audio.Rate;
            double one = 0.16, gap = 0.1;
            int n = (int)(rate * (one * 2 + gap + 0.05));
            var o = new double[n];
            var rnd = new Lcg(5);
            double[] starts = { 0.0, one + gap };
            for (int k = 0; k < 2; k++)
            {
                double phase = 0;
                var f1 = new Resonator(); var f2 = new Resonator();
                int s0 = (int)(starts[k] * rate), len = (int)(one * rate);
                double pitch = voice.MeowPitch * pitchScale * (k == 0 ? 1 : 0.94);
                for (int i = 0; i < len && s0 + i < n; i++)
                {
                    double t = (double)i / len;
                    double f0 = pitch * (1.15 - 0.45 * t);
                    phase += f0 / rate;
                    if (phase > 1) phase -= 1;
                    double src = 0;
                    for (int h = 1; h <= 8; h++) src += Math.Sin(2 * Math.PI * h * phase) / h;
                    src += rnd.Noise() * 0.35;
                    double v = f1.Run(src, 700 - 200 * t, 200, rate) + 0.7 * f2.Run(src, 1500 - 300 * t, 300, rate);
                    double env = Math.Min(1, t / 0.06) * Math.Exp(-t * 3.2);
                    o[s0 + i] += v * env;
                }
            }
            return Normalise(o, 0.5);
        }

        /// A small, friendly bear "hrrm-hm!": a low rolled voice that rises, then a little bounce.
        private float[] RenderGrowl(double pitchScale)
        {
            double rate = Audio.Rate;
            int n = (int)(rate * voice.MeowLength);
            var o = new double[n];
            var rnd = new Lcg(21);
            double phase = 0;
            var f1 = new Resonator(); var f2 = new Resonator();
            for (int i = 0; i < n; i++)
            {
                double t = (double)i / n, time = i / rate;
                bool second = t > 0.62;
                double st = second ? (t - 0.62) / 0.38 : t / 0.62;
                double f0 = voice.MeowPitch * pitchScale * (second ? 1.35 - 0.15 * st : 0.9 + 0.35 * st);
                phase += f0 / rate;
                if (phase > 1) phase -= 1;
                double src = 0;
                for (int k = 1; k <= 12; k++) src += Math.Sin(2 * Math.PI * k * phase) / k;
                src += rnd.Noise() * 0.12;
                double roll = second ? 1 : 0.65 + 0.35 * Math.Sin(2 * Math.PI * 26 * time);
                double v = f1.Run(src, 520 + 120 * st, 180, rate) + 0.55 * f2.Run(src, 1050, 260, rate);
                double env = second ? Math.Min(1, st / 0.15) * Math.Min(1, (1 - st) / 0.5)
                                    : Math.Min(1, st / 0.12) * Math.Min(1, (1 - st) / 0.12);
                o[i] = v * env * roll;
            }
            return Normalise(o, 0.55);
        }

        /// A contented closed-mouth hum ("mmm…"), swelling with each breath.
        private float[] RenderHum()
        {
            double rate = Audio.Rate;
            double breath = 1 / voice.PurrRate * 2.4;
            int n = (int)(rate * breath * 2);
            var o = new double[n];
            double phase = 0;
            var f1 = new Resonator();
            for (int i = 0; i < n; i++)
            {
                double time = i / rate;
                double b = (time / breath) % 1;
                double f0 = voice.MeowPitch * (0.72 + 0.05 * Math.Sin(Math.PI * b));
                phase += f0 / rate;
                if (phase > 1) phase -= 1;
                double src = 0;
                for (int k = 1; k <= 6; k++) src += Math.Sin(2 * Math.PI * k * phase) / (k * k);
                double env = Math.Pow(Math.Sin(Math.PI * b), 2);       // silent at the loop point: no click
                o[i] = f1.Run(src, 300, 220, rate) * env;
            }
            return Normalise(o, 0.45);
        }

        /// Happy panting: breathy noise puffs, in and out.
        private float[] RenderPant()
        {
            double rate = Audio.Rate;
            int n = (int)(rate * 2.0);
            var rnd = new Lcg(13);
            var r1 = new Resonator(); var r2 = new Resonator();
            var o = new double[n];
            for (int i = 0; i < n; i++)
            {
                double time = i / rate;
                double p = (time * voice.PurrRate * 2) % 1;
                bool inhale = (int)(time * voice.PurrRate * 2) % 2 == 0;
                double env = Math.Sin(Math.PI * p) * (inhale ? 0.55 : 1);
                double x = rnd.Noise();
                double v = r1.Run(x, inhale ? 1900 : 1300, 900, rate) + 0.5 * r2.Run(x, 3000, 1200, rate);
                o[i] = v * env * env;
            }
            return Normalise(o, 0.35);
        }

        private float[] RenderPurr()
        {
            double rate = Audio.Rate;
            double breath = 2.6;
            int n = (int)(rate * breath * 2);
            var rnd = new Lcg(7);
            double lp1 = 0, lp2 = 0;
            var o = new double[n];
            for (int i = 0; i < n; i++)
            {
                double time = i / rate;
                lp1 += (rnd.Noise() - lp1) * 0.03;
                lp2 += (lp1 - lp2) * 0.05;
                double pulsePhase = (time * voice.PurrRate) % 1;
                double pulse = Math.Exp(-pulsePhase * 5);
                double b = (time / breath) % 1;
                double breathEnv = b < 0.45 ? 0.55 + 0.25 * Math.Sin(Math.PI * b / 0.45) : 0.75 + 0.25 * Math.Sin(Math.PI * (b - 0.45) / 0.55);
                double gapEnv = Math.Min(1, Math.Abs(b - 0.45) / 0.04);
                double tone = Math.Sin(2 * Math.PI * voice.PurrRate * 2 * time) * 0.15;
                o[i] = (lp2 * 6 + tone) * pulse * breathEnv * gapEnv;
            }
            return Normalise(o, 0.5);
        }
    }

    /// Crackling-fire ambience, synthesised once: a soft low rumble plus random pops and the
    /// occasional bigger snap, rendered into a 24-second loop.
    internal sealed class FireSound
    {
        private float[] left, right;
        private Voice voice;

        public void Update(bool active, double volume)
        {
            bool want = active && volume > 0.001;
            if (voice != null) voice.Volume = (float)(volume * volume * 0.9);
            if (want == (voice != null)) return;
            if (want)
            {
                if (left == null) Render();
                voice = Audio.Play(left, right, true, volume * volume * 0.9);
            }
            else
            {
                voice.Stopped = true;
                voice = null;
            }
        }

        private void Render()
        {
            double rate = Audio.Rate;
            double seconds = 24.0;
            int fade = (int)(rate * 1.0);
            int n = (int)(rate * seconds) + fade;
            var l = new float[n];
            var r = new float[n];
            var rnd = new Lcg(0x5eed);

            float brown = 0, lp = 0;
            for (int i = 0; i < n; i++)
            {
                brown = (brown + (rnd.Unit() * 2 - 1) * 0.02f) * 0.998f;
                lp += (brown - lp) * 0.02f;
                float breathe = 0.8f + 0.2f * (float)Math.Sin(i / rate * 0.9);
                l[i] = lp * 0.9f * breathe; r[i] = l[i];
            }
            double t = 0;
            while (t < n / rate)
            {
                bool busy = rnd.Unit() < 0.25;
                t += busy ? 0.02 + rnd.Unit() * 0.08 : 0.08 + rnd.Unit() * 0.45;
                int start = (int)(t * rate);
                bool big = rnd.Unit() < 0.07;
                float amp = big ? 0.35f + rnd.Unit() * 0.3f : 0.05f + rnd.Unit() * 0.2f;
                float decay = (float)rate * (big ? 0.012f + rnd.Unit() * 0.02f : 0.0015f + rnd.Unit() * 0.004f);
                int length = (int)(decay * 6);
                float pan = rnd.Unit();
                float prev = 0, low = 0;
                for (int k = 0; k < length && start + k < n; k++)
                {
                    float white = rnd.Unit() * 2 - 1;
                    low += (white - low) * (big ? 0.35f : 0.8f);
                    float hp = low - prev; prev = low;
                    float s = hp * amp * (float)Math.Exp(-k / decay);
                    l[start + k] += s * (1.2f - pan * 0.4f); r[start + k] += s * (0.8f + pan * 0.4f);
                }
            }
            int loopLen = n - fade;
            for (int i = 0; i < fade; i++)
            {
                float a = (float)i / fade;
                l[i] = l[i] * a + l[loopLen + i] * (1 - a);
                r[i] = r[i] * a + r[loopLen + i] * (1 - a);
            }
            left = new float[loopLen];
            right = new float[loopLen];
            for (int i = 0; i < loopLen; i++)
            {
                left[i] = (float)Math.Tanh(l[i] * 1.3) * 0.8f;
                right[i] = (float)Math.Tanh(r[i] * 1.3) * 0.8f;
            }
        }
    }
}
