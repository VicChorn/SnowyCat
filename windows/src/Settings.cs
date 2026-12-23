using System;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;

namespace SnowyCat
{
    internal enum FireplaceStyle { Brick, Stone, Stove }

    /// All user-adjustable options, with their first-run defaults.
    /// The Windows build starts with snow and window lights only: no fireplace, no pets.
    internal sealed class Config
    {
        // Master
        public bool paused = false;

        // Falling snow
        public bool fallingSnow = true;
        public double intensity = 1;            // 0…1 (plenty of fine flakes)
        public double flakeSize = 0.06;         // 0…1 (small flakes)
        public double wind = 0.15;              // -1…1

        public FlakeLook flakeLook = FlakeLook.Powder;
        public double flakeStrength = 0.5;      // 0…1 (how well they show on white)

        // Snow on windows
        public bool snowOnWindows = true;
        public double windowSnowDepth = 14;     // points
        public double accumulation = 1;       // 0…1
        public bool shakeToKnockOff = true;
        public ShakeStyle shakeStyle = ShakeStyle.Chunks;   // how it falls

        public SnowTint snowTint = SnowTint.White;
        public SnowEdge snowEdge = SnowEdge.Halo;   // what sets settled snow apart from a white window

        // Snow on the ground (on top of the taskbar / bottom of each screen)
        public bool snowOnGround = true;
        public double groundDepth = 20;         // points

        // Fireplace
        public bool fireplace = false;
        public FireplaceStyle fireplaceStyle = FireplaceStyle.Brick;
        public double fireplaceSize = 5;        // points per art pixel
        public double fireplaceVolume = 0.35;   // 0…1
        public bool fireplaceOnTop = true;
        public double fireplaceX = double.NaN;  // top-left, screen pixels (NaN = default spot)
        public double fireplaceY = double.NaN;

        // Christmas tree
        public bool christmasTree = false;
        public TreeStyle treeStyle = TreeStyle.Classic;
        public double treeSize = 4;             // points per art pixel
        public bool treeOnTop = true;
        public double treeX = double.NaN;       // top-left, screen pixels (NaN = default spot)
        public double treeY = double.NaN;

        // Christmas lights on windows
        public bool windowLights = true;
        public bool lightsActiveOnly = true;    // only on the window in use
        public bool lightsString = false;       // one string for the whole screen, in the snow along the bottom
        public LightStyle lightsStyle = LightStyle.Globes;
        public LightPlace lightsPlace = LightPlace.Tuck;
        public LightBlink lightsBlink = LightBlink.Twinkle;
        public double lightsX = 64;             // width of one swag, or the space between lights in the snow, points
        public double lightsY = 3;              // how low they hang, points
        public double lightsCount = 1;          // lights on each swag
        public double lightsSize = 1.1;         // points per art unit (a light is 8 tall)
        public bool lightsGlow = true;
        public bool lightsOutline = false;
        public bool lightsFade = true;          // fade while the pointer is near

        // Pets
        public bool blackCat = false;           // Mochi
        public bool brownCat = false;           // Waffles
        public bool corgi = false;              // Noodle
        public bool bear = false;               // Mishytka
        public bool petsTogether = true;
        public double petSize = 2.5;            // points per art pixel
        public double petVolume = 0.4;          // 0…1
        public bool catSleepsByFire = true;
        public bool petsChasePointer = true;    // run after the mouse pointer when it comes down near them
        public bool petsNudgeWindows = false;   // gently push windows that reach the taskbar
        public bool petsClimbWindows = false;   // demo: jump up onto low windows and walk along their tops

        // General
        public bool pauseInFullScreen = true;
        public bool hideFromCapture = true;     // screenshots, recordings, screen sharing
        public int frameRate = 30;              // 20 battery saver, 30 balanced, 60 smooth

        public Config Clone() => (Config)MemberwiseClone();
    }

    /// Loads and saves the settings (%APPDATA%\SnowyCat\settings.txt) and tells everyone when they change.
    internal static class Settings
    {
        public static Config C { get; private set; } = Load();
        public static event Action Changed;
        public static bool IsFirstRun { get; private set; }

        private static System.Windows.Forms.Timer saveTimer;

        public static string Folder =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "SnowyCat");
        private static string FilePath => Path.Combine(Folder, "settings.txt");

        /// Change settings: `Settings.Update(c => c.fireplace = true);`
        public static void Update(Action<Config> change)
        {
            change(C);
            Changed?.Invoke();
            ScheduleSave();
        }

        public static void ResetToDefaults()
        {
            bool paused = C.paused;
            var fresh = new Config { paused = paused };
            C = fresh;
            Changed?.Invoke();
            ScheduleSave();
        }

        private static void ScheduleSave()
        {
            if (saveTimer == null)
            {
                saveTimer = new System.Windows.Forms.Timer { Interval = 600 };
                saveTimer.Tick += (s, e) => { saveTimer.Stop(); Save(); };
            }
            saveTimer.Stop();
            saveTimer.Start();
        }

        public static void SaveNow()
        {
            saveTimer?.Stop();
            Save();
        }

        private static Config Load()
        {
            var c = new Config();
            try
            {
                if (!File.Exists(FilePath)) { IsFirstRun = true; return c; }
                foreach (var raw in File.ReadAllLines(FilePath, Encoding.UTF8))
                {
                    int eq = raw.IndexOf('=');
                    if (eq <= 0) continue;
                    string key = raw.Substring(0, eq).Trim(), value = raw.Substring(eq + 1).Trim();
                    var f = typeof(Config).GetField(key, BindingFlags.Public | BindingFlags.Instance);
                    if (f == null) continue;
                    try
                    {
                        object v;
                        if (f.FieldType == typeof(bool)) v = bool.Parse(value);
                        else if (f.FieldType == typeof(int)) v = int.Parse(value, CultureInfo.InvariantCulture);
                        else if (f.FieldType == typeof(double)) v = double.Parse(value, CultureInfo.InvariantCulture);
                        else if (f.FieldType.IsEnum) v = Enum.Parse(f.FieldType, value, true);
                        else v = value;
                        f.SetValue(c, v);
                    }
                    catch { /* keep the default for a value we can't read */ }
                }
            }
            catch { }
            // The drift used to be 34 points by default, which was too much: bring untouched settings along.
            if (c.groundDepth == 34) c.groundDepth = new Config().groundDepth;
            // Bring numbers from before the lights' sliders had limits back into them.
            double Fit(double v, (double min, double max) r) => U.Clamp(v, r.min, r.max);
            c.lightsX = Fit(c.lightsX, LightsArt.LimitX(c.lightsPlace));
            c.lightsY = Fit(c.lightsY, LightsArt.LimitY(c.lightsPlace));
            c.lightsCount = Fit(c.lightsCount, LightsArt.LimitCount(c.lightsPlace));
            c.lightsSize = Fit(c.lightsSize, LightsArt.LimitSize(c.lightsPlace));
            return c;
        }

        private static void Save()
        {
            try
            {
                Directory.CreateDirectory(Folder);
                var sb = new StringBuilder();
                sb.AppendLine("# SnowyCat settings");
                foreach (var f in typeof(Config).GetFields(BindingFlags.Public | BindingFlags.Instance))
                {
                    object v = f.GetValue(C);
                    string s = v is IFormattable fmt ? fmt.ToString(null, CultureInfo.InvariantCulture) : v?.ToString() ?? "";
                    if (v is bool b) s = b ? "true" : "false";
                    sb.Append(f.Name).Append('=').AppendLine(s);
                }
                string tmp = FilePath + ".tmp";
                File.WriteAllText(tmp, sb.ToString(), Encoding.UTF8);
                if (File.Exists(FilePath)) File.Delete(FilePath);
                File.Move(tmp, FilePath);
            }
            catch { }
        }
    }
}
