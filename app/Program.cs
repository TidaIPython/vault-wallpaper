using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace VaultWallpaper
{
    static class Program
    {
        public static bool Debug;
        // a copy with settings of its own (VAULT_APP_DIR, for testing) runs beside the real one
        static readonly string Name = @"Local\VaultWallpaperApp" + (Environment.GetEnvironmentVariable("VAULT_APP_DIR") == null ? "" : "Test");
        static bool Ask(string what) { if (!EventWaitHandle.TryOpenExisting(Name + what, out EventWaitHandle e)) return false; using (e) e.Set(); return true; }
        /// <summary>Waits until a running copy has ended.</summary>
        static bool EndOther()
        {
            Ask("Quit");
            for (int i = 0; i < 100; i++) { using (var m = new Mutex(false, Name, out bool free)) if (free) return true; Thread.Sleep(150); }
            return false;
        }

        // (nothing)      open the app's window, in the running copy if there is one; from a downloaded folder: install first
        // --setup <vault> [claude|codex|both]   put the page and scripts into that vault and use it (the window does the same)
        // --tray         start quietly, as at sign-in
        // --install      put the app in its place, then start it from there
        // --telegram     open the Telegram window of the running copy
        // --quit, --uninstall [--quiet], --debug
        [STAThread]
        static int Main(string[] args)
        {
            bool Has(string a) => args.Contains(a); Debug = Has("--debug");
            Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += (o, e) => Log.Write("Error: " + e.Exception); AppDomain.CurrentDomain.UnhandledException += (o, e) => Log.Write("Stopped by an error: " + e.ExceptionObject);
            if (Has("--quit")) return EndOther() ? 0 : 1;
            if (!Directory.Exists(Path.Combine(Installer.Here, "ui")) || !File.Exists(Path.Combine(Installer.Here, "Microsoft.Web.WebView2.Core.dll")))
            {
                MessageBox.Show("Please unzip the whole download first, then start Vault Wallpaper from the unzipped folder.", "Vault Wallpaper", MessageBoxButtons.OK, MessageBoxIcon.Information); return 1;
            }
            if (Has("--setup"))
            {
                int i = Array.IndexOf(args, "--setup"); if (i + 1 >= args.Length) return 2;
                try { Connect(Config.Load(), Path.GetFullPath(args[i + 1]), i + 2 < args.Length && !args[i + 2].StartsWith("--") ? args[i + 2] : "both", "", ""); return 0; } catch (Exception e) { Log.Write("Setup: " + e.Message); return 1; }
            }
            if (Has("--install") || args.Length == 0 && !Installer.Installed)
            {
                if (!EndOther()) return 1; Installer.Install(Config.Load());
                Process.Start(new ProcessStartInfo(Path.Combine(Installer.Target, "VaultWallpaper.exe"), Has("--tray") ? "--tray" : "") { UseShellExecute = false, WorkingDirectory = Installer.Target }); return 0;
            }
            if (Has("--uninstall"))
            {
                if (!Has("--quiet") && MessageBox.Show("Remove Vault Wallpaper from this PC?\n\nYour vault, your notes and your settings stay.", "Vault Wallpaper", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return 0;
                EndOther(); Installer.Uninstall(Config.Load()); return 0;
            }
            if (Has("--telegram") && Ask("Telegram")) return 0;
            using (var mutex = new Mutex(true, Name, out bool first))
            {
                if (!first) { Ask(Has("--tray") ? "Nothing" : "Show"); return 0; }
                Run(!Has("--tray"));
            }
            return 0;
        }

        /// <summary>Apart, so that installing never loads the browser parts from a folder Windows marked as downloaded.</summary>
        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        static void Run(bool open) => Application.Run(new App(open));

        /// <summary>Uses this vault. A folder that already has a wallpaper is only connected: its files may have changes of their own.</summary>
        public static void Connect(Config c, string vault, string tool, string project, string outputs)
        {
            bool there = File.Exists(Path.Combine(vault, @"_wallpaper\index.html")); if (!there) Installer.Setup(vault, tool, project, outputs);
            c.vault = vault; c.ownFiles = there; c.Save();
        }

        /// <summary>A running copy listens for these, so that a second start opens its window and an update can end it.</summary>
        public static void Listen(string what, Action act, SynchronizationContext ui)
        {
            var e = new EventWaitHandle(false, EventResetMode.AutoReset, Name + what);
            new Thread(() => { while (true) { e.WaitOne(); ui.Post(_ => act(), null); } }) { IsBackground = true }.Start();
        }
    }

    /// <summary>The app: an icon by the clock, the helpers, the wallpaper, and a window to set it up.</summary>
    public class App : ApplicationContext
    {
        public readonly Config Config = Config.Load(); public readonly Engine Engine = new Engine();
        public Desktop Desktop { get; private set; }
        public bool Paused { get; private set; }
        readonly SynchronizationContext ui; readonly NotifyIcon tray; readonly Mouse mouse; readonly SystemInfo info = new SystemInfo(); readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer { Interval = 1000 };
        readonly ToolStripMenuItem showItem; ControlWindow window; PageWindow pageWindow; TelegramWindow telegram; readonly TelegramBot bot = new TelegramBot(); int tick, tries; bool making, measuring; DateTime nextTry;
        public static Icon Icon { get; } = System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);

        public App(bool open)
        {
            if (SynchronizationContext.Current == null) SynchronizationContext.SetSynchronizationContext(new WindowsFormsSynchronizationContext());
            ui = SynchronizationContext.Current;      // not the tray's menu: that has no window before it was opened once
            Program.Listen("Show", OpenWindow, ui); Program.Listen("Quit", Quit, ui); Program.Listen("Telegram", OpenTelegram, ui);
            var menu = new ContextMenuStrip(); menu.Items.Add("Open Vault Wallpaper", null, (o, e) => OpenWindow()).Font = new Font(menu.Font, FontStyle.Bold);
            menu.Items.Add("Open in a window", null, (o, e) => OpenPage()); menu.Items.Add("Telegram", null, (o, e) => OpenTelegram()); menu.Items.Add(new ToolStripSeparator());
            showItem = new ToolStripMenuItem("Show on the desktop", null, (o, e) => SetShown(!Config.showOnDesktop)); menu.Items.Add(showItem);
            menu.Items.Add("Reload", null, (o, e) => Reload()); menu.Items.Add(new ToolStripSeparator()); menu.Items.Add("Quit", null, (o, e) => Quit());
            menu.Opening += (o, e) => showItem.Checked = Config.showOnDesktop;
            tray = new NotifyIcon { Icon = Icon, Text = "Vault Wallpaper", ContextMenuStrip = menu, Visible = true }; tray.MouseClick += (o, e) => { if (e.Button == MouseButtons.Left) OpenWindow(); };
            mouse = new Mouse(() => Paused ? null : Desktop); mouse.ExplorerRestarted += () => { Log.Write("Explorer started anew"); nextTry = DateTime.UtcNow.AddSeconds(2); CloseDesktop(); };
            Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (o, e) => ui.Post(_ => { if (Desktop?.Alive == true) Desktop.Fit(); telegram?.Place(); }, null);
            Log.Write("Started, version " + typeof(App).Assembly.GetName().Version.ToString(3)); timer.Tick += (o, e) => Tick(); timer.Start();
            bot.Changed += Badge; bot.Start(); Begin(); if (open || !Config.Ready) OpenWindow();
        }
        /// <summary>After the start, and after the vault was chosen.</summary>
        public void Begin()
        {
            if (!Config.Ready) return;
            if (Installer.Installed) Installer.TasksOff(Config);
            Engine.Start(Config); if (Config.showOnDesktop) _ = MakeDesktop();
        }

        async Task MakeDesktop()
        {
            if (making || Desktop != null || !Config.Ready) return; making = true; var d = new Desktop();
            try
            {
                d.Show(); if (!d.Attach()) throw new Exception("Windows gave the wallpaper no place behind the icons.");
                d.Page.Broken += () => ui.Post(_ => CloseDesktop(), null); d.Page.Asked += Asked; Desktop = d; await d.Page.Open(Config.Page); tries = 0; Lively.PutAway(Config); Log.Write("The wallpaper is on the desktop");
            }
            catch (Exception e)
            {
                Log.Write("The wallpaper could not be shown: " + e.Message); CloseDesktop(); if (!d.IsDisposed) d.Dispose();
                nextTry = DateTime.UtcNow.AddSeconds(Math.Min(300, 5 << Math.Min(6, tries++))); if (tries == 3) tray.ShowBalloonTip(8000, "Vault Wallpaper", "The wallpaper could not be shown: " + e.Message, ToolTipIcon.Warning);
            }
            finally { making = false; }
        }
        void CloseDesktop() { var d = Desktop; Desktop = null; Paused = false; try { d?.Dispose(); } catch { } }

        void Tick()
        {
            tick++; Engine.Tick();
            if (Config.showOnDesktop && Config.Ready && !making)
            {
                if (Desktop != null && !Desktop.Alive) { Log.Write("The desktop was made anew"); CloseDesktop(); nextTry = DateTime.UtcNow.AddSeconds(2); }
                if (Desktop == null && DateTime.UtcNow > nextTry) _ = MakeDesktop();
            }
            if (Desktop != null && Desktop.Page.Loaded)
            {
                bool p = Config.pauseFullscreen && Desktop.Covered(); if (p != Paused) { Paused = p; Desktop.Page.Visible = !p; telegram?.Pause(p); }
            }
            if (tick % 2 == 0 && !measuring && (Desktop != null && !Paused || pageWindow != null))
            {
                measuring = true;
                Task.Run(() => { string s = null; try { s = info.Script(); } catch { } ui.Post(_ => { measuring = false; if (s == null) return; if (!Paused) Desktop?.Page.Run(s); pageWindow?.Page.Run(s); }, null); });
            }
            if (tick % 5 == 0) { Badge(); bot.GuardTick(); } bot.SayTick(); telegram?.Push(); window?.Push();
        }
        public void Badge() { string s = "window.telegramBadge&&telegramBadge(" + bot.Unread + "," + (telegram?.Visible == true ? "true" : "false") + ")"; if (!Paused) Desktop?.Page.Run(s); pageWindow?.Page.Run(s); }
        void Asked(string what) { if (what == "telegram") Telegram().Toggle(); else if (what == "telegram away") telegram?.Away(); }
        TelegramWindow Telegram() => telegram ?? (telegram = NewTelegram());
        TelegramWindow NewTelegram() { var t = new TelegramWindow(this, bot); t.Broken += () => ui.Post(_ => { if (telegram == t) telegram = null; try { t.End(); } catch (Exception e) { Log.Write("Telegram panel: " + e.Message); } Badge(); }, null); return t; }
        public void OpenTelegram() => Telegram().Front();

        public void SetShown(bool on) { Config.showOnDesktop = on; Config.Save(); if (on) { nextTry = DateTime.MinValue; _ = MakeDesktop(); } else CloseDesktop(); window?.Push(); }
        public void Reload() { Engine.Stop(); Engine.Start(Config); CloseDesktop(); nextTry = DateTime.MinValue; if (Config.showOnDesktop) _ = MakeDesktop(); }
        public void OpenWindow() { if (window == null) { window = new ControlWindow(this); window.FormClosed += (o, e) => window = null; window.Show(); } if (window.WindowState == FormWindowState.Minimized) window.WindowState = FormWindowState.Normal; window.Activate(); }
        public void OpenPage() { if (!Config.Ready) { OpenWindow(); return; } if (pageWindow == null) { pageWindow = new PageWindow(Config.Page); pageWindow.Page.Asked += Asked; pageWindow.FormClosed += (o, e) => pageWindow = null; pageWindow.Show(); } pageWindow.Activate(); }
        public void Quit() { Log.Write("Quit"); timer.Stop(); bot.Stop(); telegram?.End(); Engine.Stop(); CloseDesktop(); tray.Visible = false; mouse.Dispose(); ExitThread(); }
    }

    /// <summary>The same page as an ordinary window, for a second look or a second screen.</summary>
    public class PageWindow : Form
    {
        public readonly PageView Page = new PageView();
        public PageWindow(string file) { Text = "Vault Wallpaper"; Icon = App.Icon; BackColor = Color.FromArgb(8, 9, 12); StartPosition = FormStartPosition.CenterScreen; var s = Screen.PrimaryScreen.WorkingArea; ClientSize = new Size(s.Width * 7 / 10, s.Height * 7 / 10); Controls.Add(Page); Load += async (o, e) => { try { await Page.Open(file); } catch (Exception x) { Log.Write("Window: " + x.Message); } }; }
    }
}
