using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using static VaultWallpaper.Native;

namespace VaultWallpaper
{
    /// <summary>The page, in a browser surface of its own. Used behind the desktop icons and in an ordinary window.</summary>
    public class PageView : WebView2
    {
        static Task<CoreWebView2Environment> env;
        /// <summary>One browser for everything the app shows, with a profile that stays.</summary>
        public static Task<CoreWebView2Environment> Env() => env ?? (env = CoreWebView2Environment.CreateAsync(null, Path.Combine(Config.Dir, "browser"),
            new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required --disable-features=CalculateNativeWinOcclusion")));
        public static void Lost() => env = null;      // the next one to ask starts a new browser
        public bool Loaded { get; private set; }
        public event Action Broken;
        /// <summary>A button of the page that the app has to do: only the word, and only from the page itself.</summary>
        public event Action<string> Asked;
        public PageView() { Dock = DockStyle.Fill; DefaultBackgroundColor = Color.FromArgb(8, 9, 12); }
        public async Task Open(string file)
        {
            await EnsureCoreWebView2Async(await Env()); var s = CoreWebView2.Settings;
            s.AreDefaultContextMenusEnabled = s.IsStatusBarEnabled = s.IsZoomControlEnabled = s.AreBrowserAcceleratorKeysEnabled = false;
            s.AreDevToolsEnabled = Program.Debug; s.IsGeneralAutofillEnabled = s.IsPasswordAutosaveEnabled = false;
            string home = new Uri(file).AbsoluteUri;
            CoreWebView2.NavigationStarting += (o, e) => { if (!e.Uri.Split('?', '#')[0].Equals(home, StringComparison.OrdinalIgnoreCase)) { e.Cancel = true; Outside(e.Uri); } };
            CoreWebView2.NewWindowRequested += (o, e) => { e.Handled = true; Outside(e.Uri); };
            CoreWebView2.NavigationCompleted += (o, e) => { Loaded = e.IsSuccess; if (!e.IsSuccess) Log.Write("The page did not load: " + e.WebErrorStatus); };
            CoreWebView2.ProcessFailed += (o, e) => { Log.Write("The browser part stopped: " + e.ProcessFailedKind); if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) { env = null; Broken?.Invoke(); } else if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) BeginInvoke((Action)Reload); };
            CoreWebView2.WebMessageReceived += (o, e) => { if (!e.Source.Split('?', '#')[0].Equals(home, StringComparison.OrdinalIgnoreCase)) return; string what; try { what = e.TryGetWebMessageAsString(); } catch (ArgumentException) { return; } BeginInvoke((Action)(() => Asked?.Invoke(what))); };
            CoreWebView2.Navigate(home);
        }
        /// <summary>Links go to the owner's own browser.</summary>
        public static void Outside(string uri) { if (uri.StartsWith("https://") || uri.StartsWith("http://")) try { Process.Start(new ProcessStartInfo(uri) { UseShellExecute = true }); } catch { } }
        public void Run(string script) { if (Loaded && !IsDisposed && CoreWebView2 != null) _ = CoreWebView2.ExecuteScriptAsync(script); }
    }

    /// <summary>The wallpaper itself: a window without a frame, set between the desktop's picture and its icons.</summary>
    public class Desktop : Form
    {
        public readonly PageView Page = new PageView();
        public bool Attached { get; private set; }
        public Desktop()
        {
            FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; BackColor = Color.FromArgb(8, 9, 12);
            AutoScaleMode = AutoScaleMode.None; Bounds = new Rectangle(-32000, -32000, 100, 100); Controls.Add(Page);
        }
        protected override bool ShowWithoutActivation => true;
        protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x80 | 0x08000000; return p; } }      // not in Alt+Tab, never takes the keyboard

        /// <summary>
        /// Windows makes room for a wallpaper when its desktop window gets message 0x052C. Since Windows 11 24H2 the icons and
        /// the picture are both children of that window ("raised desktop"), and the wallpaper goes between them as a layered
        /// child; before, the picture had a window of its own to go into.
        /// </summary>
        public bool Attach()
        {
            IntPtr progman = FindWindow("Progman", null); if (progman == IntPtr.Zero) return false;
            SendMessageTimeout(progman, 0x052C, (IntPtr)0xD, (IntPtr)1, 0, 1000, out _);
            bool raised = (GetWindowLong(progman, -20) & 0x00200000) != 0; IntPtr parent = progman, icons = FindWindowEx(progman, IntPtr.Zero, "SHELLDLL_DefView", null), after = IntPtr.Zero;
            if (raised) after = icons;
            else
            {
                parent = IntPtr.Zero;
                EnumWindows((h, l) => { if (FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null) != IntPtr.Zero) parent = FindWindowEx(IntPtr.Zero, h, "WorkerW", null); return parent == IntPtr.Zero; }, IntPtr.Zero);
                if (parent == IntPtr.Zero) parent = progman;
            }
            SetWindowLong(Handle, -16, (GetWindowLong(Handle, -16) & ~unchecked((int)0x80000000)) | 0x40000000);
            if (raised) { SetWindowLong(Handle, -20, GetWindowLong(Handle, -20) | 0x80000); SetLayeredWindowAttributes(Handle, 0, 255, 2); }
            SetParent(Handle, parent); if (GetAncestor(Handle, 1) != parent) { Log.Write("Windows did not take the wallpaper window"); return Attached = false; }
            Fit(after); return Attached = true;
        }
        /// <summary>Over the main screen, right behind the icons.</summary>
        public void Fit(IntPtr after = default)
        {
            Rectangle s = Screen.PrimaryScreen.Bounds; var p = new POINT { X = s.Left, Y = s.Top }; MapWindowPoints(IntPtr.Zero, GetAncestor(Handle, 1), ref p, 1);
            SetWindowPos(Handle, after, p.X, p.Y, s.Width, s.Height, 0x0010 | (after == IntPtr.Zero ? 0x0004u : 0));
        }
        /// <summary>False when the desktop was made anew (Explorer restarted) and took this window with it.</summary>
        public bool Alive => IsHandleCreated && !IsDisposed && IsWindow(Handle) && GetAncestor(Handle, 1) != GetDesktop() && Class(GetAncestor(Handle, 1)) is string c && (c == "Progman" || c == "WorkerW");
        static IntPtr GetDesktop() => GetAncestor(FindWindow("Progman", null), 1);

        /// <summary>Is a program filling the whole main screen, so that nobody can see the wallpaper?</summary>
        public static bool Covered()
        {
            IntPtr h = GetForegroundWindow(); if (h == IntPtr.Zero) return false; string c = Class(h);
            if (c == "Progman" || c == "WorkerW" || c == "XamlExplorerHostIslandWindow" || c == "Shell_TrayWnd" || (GetWindowLong(h, -20) & 0x20) != 0) return false;
            Rectangle s = Screen.PrimaryScreen.Bounds; return GetWindowRect(h, out RECT r) && r.L <= s.Left && r.T <= s.Top && r.R >= s.Right && r.B >= s.Bottom && (GetWindowLong(h, -16) & 0x00C00000) != 0x00C00000;
        }
    }

    /// <summary>
    /// Behind the icons a window gets no mouse, so the moves and the left and right button are read beside it and handed on to
    /// the page. A press counts only over the bare desktop. The wheel and the middle button come by wheel-helper.ps1. No keys.
    /// </summary>
    public class Mouse : NativeWindow, IDisposable
    {
        readonly Func<Desktop> desk; IntPtr surface; int held; bool clicked, away; long lastMove; readonly byte[] raw = new byte[64];
        public event Action ExplorerRestarted; readonly uint restarted = RegisterWindowMessage("TaskbarCreated");
        public Mouse(Func<Desktop> desk)
        {
            this.desk = desk; CreateHandle(new CreateParams { Caption = "VaultWallpaperMouse" });      // a hidden top window, so that it also hears of a new taskbar
            RegisterRawInputDevices(new[] { new RawDevice { page = 1, usage = 2, flags = 0x100, target = Handle } }, 1, (uint)System.Runtime.InteropServices.Marshal.SizeOf(typeof(RawDevice)));
        }
        public void Dispose() => DestroyHandle();
        IntPtr Surface(Desktop d)
        {
            if (surface != IntPtr.Zero && IsWindow(surface) && GetWindow(surface, 4) == IntPtr.Zero) return surface; surface = IntPtr.Zero;
            EnumChildWindows(d.Handle, (h, l) => { if (Class(h) == "Chrome_RenderWidgetHostHWND") surface = h; return surface == IntPtr.Zero; }, IntPtr.Zero); return surface;
        }
        static bool OverDesktop(POINT p)
        {
            IntPtr h = WindowFromPoint(p); string c = Class(h), r = Class(GetAncestor(h, 2));
            return (r == "Progman" || r == "WorkerW") && (c == "SysListView32" || c == "SHELLDLL_DefView" || c == "Progman" || c == "WorkerW" || c.StartsWith("Chrome_") || c.StartsWith("Intermediate D3D"));
        }
        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x00FF) { try { Input(m.LParam); } catch (Exception e) { Log.Write("Mouse: " + e.Message); } }
            else if (m.Msg == restarted && restarted != 0) ExplorerRestarted?.Invoke();
            base.WndProc(ref m);
        }
        void Input(IntPtr handle)
        {
            Desktop d = desk(); if (d == null || !d.Attached || !d.Page.Loaded || !d.Page.Visible) return;
            uint size = (uint)raw.Length; if (GetRawInputData(handle, 0x10000003, raw, ref size, (uint)(8 + 2 * IntPtr.Size)) == uint.MaxValue || BitConverter.ToInt32(raw, 0) != 0) return;
            int buttons = BitConverter.ToUInt16(raw, 8 + 2 * IntPtr.Size + 4); long now = Stopwatch.GetTimestamp();
            if ((buttons & 0xF) == 0 && now - lastMove < Stopwatch.Frequency / 125) return;      // a fast mouse reports a thousand times a second
            lastMove = now; GetCursorPos(out POINT p); IntPtr t = Surface(d); if (t == IntPtr.Zero) return;
            bool over = OverDesktop(p); if (!over && held == 0) { if (away) return; away = true; d.Page.Run("window.mouseAway&&mouseAway()"); return; } away = false;      // over another window: the page is told once, so nothing stays lit
            POINT q = p; ScreenToClient(t, ref q); IntPtr at = (IntPtr)((q.Y << 16) | (q.X & 0xFFFF));
            PostMessage(t, 0x0200, (IntPtr)held, at);
            if ((buttons & 1) != 0 && over) { if (!clicked) { clicked = true; Log.Write("The first click reached the wallpaper"); } held |= 1; PostMessage(t, 0x0201, (IntPtr)held, at); }
            if ((buttons & 2) != 0 && (held & 1) != 0) { held &= ~1; PostMessage(t, 0x0202, (IntPtr)held, at); }
            if ((buttons & 4) != 0 && over) { held |= 2; PostMessage(t, 0x0204, (IntPtr)held, at); }
            if ((buttons & 8) != 0 && (held & 2) != 0) { held &= ~2; PostMessage(t, 0x0205, (IntPtr)held, at); }
        }
    }
}
