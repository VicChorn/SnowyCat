using System;

namespace SnowyCat
{
    /// Colour of settled and breaking snow. A flat tint keeps it visible on white windows.
    internal enum SnowTint { White, Ice, Lavender, Grey, Mint }
    /// How a falling flake is drawn. The first two are flat and made of pixels, the others soft and round.
    internal enum FlakeLook { Powder, Crystals, Round, Outlined, Shadow }
    /// What sets settled snow apart from a white window.
    internal enum SnowEdge { Halo, Shadow, Outline, Both, None }

    /// The colours in use, worked out once each time the settings change. A port of SnowLook.swift.
    internal static class SnowLook
    {
        public static string Title(SnowTint t) =>
            t == SnowTint.Ice ? "Ice blue" : t == SnowTint.Lavender ? "Lavender" : t == SnowTint.Grey ? "Cool grey" : t == SnowTint.Mint ? "Frosty mint" : "White";
        public static string Title(FlakeLook l) =>
            l == FlakeLook.Powder ? "Powder" : l == FlakeLook.Crystals ? "Specks and crystals" : l == FlakeLook.Round ? "Round" :
            l == FlakeLook.Outlined ? "Round, outlined" : "Round, shadow";
        public static string Title(SnowEdge e) =>
            e == SnowEdge.Halo ? "Soft halo" : e == SnowEdge.Shadow ? "Shadow" : e == SnowEdge.Outline ? "Outline" :
            e == SnowEdge.Both ? "Shadow and outline" : "Nothing";

        private static double[] DeepOf(SnowTint t) =>
            t == SnowTint.Lavender ? new double[] { 150, 140, 214 } : t == SnowTint.Grey ? new double[] { 128, 142, 160 } :
            t == SnowTint.Mint ? new double[] { 104, 180, 178 } : new double[] { 118, 164, 222 };

        public static double[] Deep, Fill;              // 0…255
        public static uint FillInk, LineInk, ShadowInk; // premultiplied; 0: not drawn
        public static int FillColour => (int)Fill[0] << 16 | (int)Fill[1] << 8 | (int)Fill[2];
        public static uint SpeckInk;                    // flat flakes
        public static uint[] Halo = new uint[0];        // by distance in quarters of a point; empty: none
        public static bool Pixels => Look == FlakeLook.Powder || Look == FlakeLook.Crystals;
        public static FlakeLook Look;
        public static double Strength;

        static SnowLook() { Apply(new Config()); }

        /// True if anything changed.
        public static bool Apply(Config c)
        {
            var before = (FillInk, LineInk, ShadowInk, Look, Strength, Halo.Length);
            Deep = DeepOf(c.snowTint);
            Fill = Mix(new double[] { 249, 251, 255 }, Deep, c.snowTint == SnowTint.White ? 0 : 0.32);
            FillInk = Ink(Fill, 1);
            var e = c.snowEdge;
            var dark = new[] { Deep[0] * 0.55, Deep[1] * 0.6, Deep[2] * 0.64 };
            LineInk = e == SnowEdge.Outline || e == SnowEdge.Both ? Ink(Mix(Fill, Deep, 0.35), 1) : 0;
            ShadowInk = e == SnowEdge.Shadow || e == SnowEdge.Both ? Ink(dark, 0.36) : 0;
            Halo = new uint[e == SnowEdge.Halo ? 24 : 0];
            for (int i = 0; i < Halo.Length; i++) Halo[i] = Ink(dark, 0.5 / (1 + Math.Exp(i / 4.0 / 1.3)));
            Look = c.flakeLook;
            Strength = c.flakeStrength * 2;
            SpeckInk = Ink(Mix(new double[] { 255, 255, 255 }, Deep, 0.475 * Strength), 1);
            return !before.Equals((FillInk, LineInk, ShadowInk, Look, Strength, Halo.Length));
        }

        public static double[] Mix(double[] a, double[] b, double f) => new[] { a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f };

        public static uint Ink(double[] c, double a) => (uint)(255 * a) << 24 | (uint)(c[0] * a) << 16 | (uint)(c[1] * a) << 8 | (uint)(c[2] * a);

        /// How much bigger a flake's picture is than the flake itself.
        public static double Room => Look == FlakeLook.Shadow ? 1.55 : Look == FlakeLook.Outlined ? 1.2 : 1;

        private static double Ball(double x, double y) => 1 - U.Smoothstep(0.35, 1.0, U.Hypot(x, y));

        /// A flake `d` pixels across, room included.
        public static uint[] Flake(int d)
        {
            var px = new uint[d * d];
            double[] c = { 255, 255, 255 }, under = Deep;
            if (Look == FlakeLook.Shadow) under = new[] { Deep[0] * 0.55, Deep[1] * 0.55, Deep[2] * 0.62 };
            for (int i = 0; i < px.Length; i++)
            {
                double x = ((i % d + 0.5) / d - 0.5) * 2 * Room, y = ((i / d + 0.5) / d - 0.5) * 2 * Room, a = Ball(x, y), b = 0;
                if (Look == FlakeLook.Shadow) b = Ball(x - 0.15, y - 0.5) * Math.Min(0.7, 0.3 * Strength);
                else if (Look == FlakeLook.Outlined) { b = Ball(x / 1.2, y / 1.2) * Math.Min(0.8, 0.24 * Strength); a = Ball(x / 0.9, y / 0.9); }
                b *= 1 - a;
                uint Ch(int k) => (uint)(c[k] * a + under[k] * b);
                px[i] = (uint)(255 * (a + b)) << 24 | Ch(0) << 16 | Ch(1) << 8 | Ch(2);
            }
            return px;
        }

        /// A soft dot of settled snow: crumbs, powder and clumps.
        public static uint[] Dot(int d)
        {
            var px = new uint[d * d];
            var c = Mix(Fill, Deep, 0.18);      // a touch deeper, to show on white
            for (int i = 0; i < px.Length; i++) px[i] = Ink(c, Ball((i % d + 0.5) / d * 2 - 1, (i / d + 0.5) / d * 2 - 1));
            return px;
        }

        /// Rows of the little crystals 3, 5 and 7 cells across.
        public static readonly int[][] Crystals = { new[] { 2, 7, 2 }, new[] { 4, 21, 14, 21, 4 }, new[] { 8, 42, 28, 127, 28, 42, 8 } };
        private static readonly int[] speck = { 1 };

        /// The shape of a flat flake, and how many pixels each of its cells takes.
        public static (int[] rows, int cell) Shape(bool near, double dice, double sizeScale, double scale)
        {
            double z = sizeScale / 0.65;
            int px = Math.Max(1, (int)Math.Round(scale));
            bool mixed = Look == FlakeLook.Crystals;
            if (mixed && near && dice < 0.55) { double s = (4.4 + dice * 3) * z; return (Crystals[s < 4 ? 0 : s < 6 ? 1 : 2], px); }
            return (speck, px * Math.Max(1, (int)Math.Round(z * (near || mixed && dice > 0.5 ? 2 : 1), MidpointRounding.AwayFromZero)));
        }
    }
}
