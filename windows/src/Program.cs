using System;
using System.Threading;
using System.Windows.Forms;

namespace SnowyCat
{
    internal static class Program
    {
        [STAThread]
        private static void Main()
        {
            Native.MakeDpiAware();

            // One SnowyCat at a time: starting it again just opens the settings of the running one.
            using (var mutex = new Mutex(true, @"Local\SnowyCat.Windows.Running", out bool first))
            using (var showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\SnowyCat.Windows.Show"))
            {
                if (!first)
                {
                    showSignal.Set();
                    return;
                }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.ThreadException += (s, e) => Report(e.Exception);
                Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
                Application.Run(new TrayApp(showSignal));
                GC.KeepAlive(mutex);
            }
        }

        private static bool reported;

        /// Something went wrong: say so once and keep the snow going if we can.
        private static void Report(Exception e)
        {
            try
            {
                System.IO.Directory.CreateDirectory(Settings.Folder);
                System.IO.File.AppendAllText(System.IO.Path.Combine(Settings.Folder, "errors.txt"),
                    DateTime.Now + "  " + e + Environment.NewLine + Environment.NewLine);
            }
            catch { }
            if (reported) return;
            reported = true;
            MessageBox.Show("SnowyCat hit a snag:\n\n" + e.Message + "\n\nDetails were saved to " +
                            System.IO.Path.Combine(Settings.Folder, "errors.txt"), "SnowyCat",
                            MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    /// The tray icon and its menu; owns everything else.
    internal sealed class TrayApp : ApplicationContext
    {
        private readonly OverlayController overlay;
        private readonly NotifyIcon tray;
        private SettingsForm settingsForm;
        private readonly Control marshal = new Control();
        private readonly ToolStripMenuItem pauseItem, fireplaceItem, treeItem, lightsItem, mochiItem, wafflesItem, noodleItem, bearItem;

        public TrayApp(EventWaitHandle showSignal)
        {
            marshal.CreateControl();
            overlay = new OverlayController();

            var menu = new ContextMenuStrip();
            pauseItem = Item(menu, "Pause snow", () => Settings.Update(c => c.paused = !c.paused));
            Item(menu, "Bury my desktop", () => overlay.BuryDesktop());
            Item(menu, "Shake it all off", () => overlay.ClearAllSnow());
            menu.Items.Add(new ToolStripSeparator());
            fireplaceItem = Item(menu, "Fireplace", () => Settings.Update(c => c.fireplace = !c.fireplace));
            lightsItem = Item(menu, "Lights on windows", () => Settings.Update(c => c.windowLights = !c.windowLights));
            treeItem = Item(menu, "Christmas tree", () => Settings.Update(c => c.christmasTree = !c.christmasTree));
            mochiItem = Item(menu, Cat.Mochi.Name, () => Settings.Update(c => c.blackCat = !c.blackCat));
            wafflesItem = Item(menu, Cat.Waffles.Name, () => Settings.Update(c => c.brownCat = !c.brownCat));
            noodleItem = Item(menu, "Noodle", () => Settings.Update(c => c.corgi = !c.corgi));
            bearItem = Item(menu, "Mishytka", () => Settings.Update(c => c.bear = !c.bear));
            Item(menu, "Call the pets", () =>
            {
                var c = Settings.C;
                if (!c.blackCat && !c.brownCat && !c.corgi && !c.bear)
                    Settings.Update(x => { x.blackCat = true; x.brownCat = true; x.corgi = true; x.bear = true; });
                overlay.CallPets();
            });
            menu.Items.Add(new ToolStripSeparator());
            var settingsItem = Item(menu, "Settings…", ShowSettings);
            settingsItem.Font = new System.Drawing.Font(settingsItem.Font, System.Drawing.FontStyle.Bold);
            menu.Items.Add(new ToolStripSeparator());
            Item(menu, "Quit SnowyCat", Quit);
            menu.Opening += (s, e) => UpdateMenu();

            tray = new NotifyIcon
            {
                Icon = Icons.Tray(),
                Text = "SnowyCat",
                ContextMenuStrip = menu,
                Visible = true,
            };
            tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) ShowSettings(); };

            // A second copy of SnowyCat was started: open our settings instead.
            var waiter = new Thread(() =>
            {
                while (true)
                {
                    showSignal.WaitOne();
                    try { marshal.BeginInvoke((Action)ShowSettings); } catch { return; }
                }
            }) { IsBackground = true, Name = "SnowyCat show signal" };
            waiter.Start();

            if (Settings.IsFirstRun)
            {
                Settings.SaveNow();
                ShowSettings();
                tray.ShowBalloonTip(6000, "SnowyCat is here ❄",
                    "Find the snowflake by the clock (it may be under the ^ arrow). Click it for settings, right-click for the menu.",
                    ToolTipIcon.None);
            }
        }

        private static ToolStripMenuItem Item(ContextMenuStrip menu, string text, Action click)
        {
            var item = new ToolStripMenuItem(text);
            item.Click += (s, e) => click();
            menu.Items.Add(item);
            return item;
        }

        private void UpdateMenu()
        {
            var c = Settings.C;
            pauseItem.Text = c.paused ? "Resume snow" : "Pause snow";
            fireplaceItem.Checked = c.fireplace;
            treeItem.Checked = c.christmasTree;
            lightsItem.Checked = c.windowLights;
            mochiItem.Checked = c.blackCat;
            wafflesItem.Checked = c.brownCat;
            noodleItem.Checked = c.corgi;
            bearItem.Checked = c.bear;
        }

        private void ShowSettings()
        {
            if (settingsForm == null || settingsForm.IsDisposed)
            {
                settingsForm = new SettingsForm(overlay);
                settingsForm.FormClosed += (s, e) => settingsForm = null;
            }
            settingsForm.Show();
            if (settingsForm.WindowState == FormWindowState.Minimized) settingsForm.WindowState = FormWindowState.Normal;
            settingsForm.Activate();
            settingsForm.BringToFront();
        }

        private void Quit()
        {
            Settings.SaveNow();
            tray.Visible = false;
            tray.Dispose();
            ExitThread();
        }
    }
}
