using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace VaultWallpaper
{
    /// <summary>The app's window. What it shows is ui\app.html; the two talk in small JSON messages.</summary>
    public class ControlWindow : Form
    {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int n);
        readonly App app; readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.FromArgb(14, 15, 19) };
        readonly JavaScriptSerializer json = new JavaScriptSerializer(); string last = ""; bool ready;
        public ControlWindow(App app)
        {
            this.app = app; Text = "Vault Wallpaper"; Icon = App.Icon; BackColor = Color.FromArgb(14, 15, 19); AutoScaleMode = AutoScaleMode.None; StartPosition = FormStartPosition.CenterScreen;
            float k = DeviceDpi / 96f; ClientSize = new Size((int)(860 * k), (int)(640 * k)); MinimumSize = new Size((int)(620 * k), (int)(460 * k)); Controls.Add(view);
            int dark = 1; DwmSetWindowAttribute(Handle, 20, ref dark, 4); Load += async (o, e) => { try { await Open(); } catch (Exception x) { Log.Write("The app's window: " + x.Message); MessageBox.Show("This needs the Microsoft Edge WebView2 Runtime.\n\n" + x.Message, "Vault Wallpaper"); } };
        }
        async Task Open()
        {
            await view.EnsureCoreWebView2Async(await PageView.Env()); var w = view.CoreWebView2; w.Settings.AreDefaultContextMenusEnabled = w.Settings.IsStatusBarEnabled = w.Settings.IsZoomControlEnabled = false; w.Settings.AreDevToolsEnabled = Program.Debug;
            w.SetVirtualHostNameToFolderMapping("app.vault", Path.Combine(Installer.Here, "ui"), CoreWebView2HostResourceAccessKind.Deny);
            w.NavigationStarting += (o, e) => { if (!e.Uri.StartsWith("https://app.vault/")) { e.Cancel = true; PageView.Outside(e.Uri); } }; w.NewWindowRequested += (o, e) => { e.Handled = true; PageView.Outside(e.Uri); };
            w.WebMessageReceived += async (o, e) => { if (!e.Source.StartsWith("https://app.vault/")) return; try { await Do(json.Deserialize<Dictionary<string, string>>(e.WebMessageAsJson)); } catch (Exception x) { Log.Write("Window: " + x.Message); Send(new { error = x.Message }); } };
            w.Navigate("https://app.vault/app.html");
        }
        void Send(object o) { if (ready && !IsDisposed) view.CoreWebView2.PostWebMessageAsJson(json.Serialize(o)); }

        /// <summary>How things are, whenever that changed.</summary>
        public void Push(bool always = false)
        {
            if (!ready) return; var c = app.Config; var s = Settings();
            var o = new
            {
                state = new
                {
                    version = typeof(App).Assembly.GetName().Version.ToString(3), vault = c.vault, set = c.Ready, installed = Installer.Installed, ownFiles = c.ownFiles, showOnDesktop = c.showOnDesktop, pauseFullscreen = c.pauseFullscreen, startWithWindows = c.startWithWindows,
                    wallpaper = app.Desktop == null ? (c.showOnDesktop && c.Ready ? "starting" : "off") : app.Paused ? "paused" : app.Desktop.Page.Loaded ? "on" : "starting",
                    parts = app.Engine.Parts.Where(p => p.Wanted()).Select(p => new { name = p.Name, stays = p.Stays, ok = p.Stays ? p.Running : p.Ran && p.Code == 0 || p.Running }).ToArray(),
                    project = Get(s, "projectFolder"), outputs = s.TryGetValue("extraOutputFolders", out object x) && x is System.Collections.IEnumerable l && !(x is string) ? string.Join("; ", l.Cast<object>()) : "",
                    tools = s.TryGetValue("tools", out object t) && t is System.Collections.IEnumerable tl && !(t is string) ? tl.Cast<object>().Select(z => z.ToString()).ToArray() : new[] { "claude", "codex" }
                }
            };
            string now = json.Serialize(o); if (now == last && !always) return; last = now; view.CoreWebView2.PostWebMessageAsJson(now);
        }
        static string Get(Dictionary<string, object> s, string k) => s.TryGetValue(k, out object v) ? v as string ?? "" : "";
        string SettingsFile => Path.Combine(app.Config.Folder, "settings.json");
        Dictionary<string, object> Settings() { try { return json.Deserialize<Dictionary<string, object>>(File.ReadAllText(SettingsFile, Encoding.UTF8)) ?? new Dictionary<string, object>(); } catch { return new Dictionary<string, object>(); } }

        async Task Do(Dictionary<string, string> m)
        {
            var c = app.Config; string V(string k) => m.TryGetValue(k, out string v) ? v ?? "" : ""; bool on = V("on") == "true";
            switch (V("do"))
            {
                case "ready": ready = true; break;
                case "show": app.SetShown(on); break;
                case "pause": c.pauseFullscreen = on; c.Save(); break;
                case "autostart": c.startWithWindows = on; c.Save(); Installer.StartWithWindows(on); break;
                case "reload": app.Reload(); break;
                case "page": app.OpenPage(); break;
                case "vault": if (c.vault != "") Process.Start("explorer.exe", "\"" + c.vault + "\""); break;
                case "log": if (File.Exists(Log.FilePath)) Process.Start("notepad.exe", "\"" + Log.FilePath + "\""); break;
                case "quit": app.Quit(); return;
                case "pick":
                    using (var d = new FolderBrowserDialog { Description = V("title"), ShowNewFolderButton = true, SelectedPath = V("at") }) if (d.ShowDialog(this) == DialogResult.OK) Send(new { picked = V("field"), path = d.SelectedPath });
                    return;
                case "setup":
                    {
                        // A folder that already has a wallpaper is only connected: its files may have changes of their own.
                        string vault = V("vault").Trim().TrimEnd('\\'); if (vault == "" || !Path.IsPathRooted(vault)) throw new Exception("Choose the folder of your vault first.");
                        bool there = File.Exists(Path.Combine(vault, @"_wallpaper\index.html")); app.Engine.Stop();
                        if (!there) await Task.Run(() => Installer.Setup(vault, V("tool"), V("project"), V("outputs")));
                        c.vault = vault; c.ownFiles = there; c.Save(); app.Reload(); app.Begin(); break;
                    }
                case "settings":
                    {
                        var s = Settings(); string f = V("project").Trim().TrimEnd('\\');
                        if (f != Get(s, "projectFolder")) { s["projectFolder"] = f; s["projectWord"] = f == "" ? "" : Path.GetFileName(f); }
                        s["extraOutputFolders"] = V("outputs").Split(';').Select(x => x.Trim()).Where(x => x != "").ToArray(); s["tools"] = V("tool") == "both" ? new[] { "claude", "codex" } : new[] { V("tool") };
                        File.WriteAllText(SettingsFile, json.Serialize(s), new UTF8Encoding(false)); app.Reload(); break;
                    }
                case "update":
                    {
                        if (c.ownFiles) throw new Exception("The files in this vault have changes of their own, so they are not written over.");
                        var s = Settings(); string outs = s.TryGetValue("extraOutputFolders", out object x) && x is System.Collections.IEnumerable l ? l.Cast<object>().Select(z => z.ToString()).FirstOrDefault() : ""; app.Engine.Stop();
                        await Task.Run(() => Installer.Setup(c.vault, V("tool"), Get(s, "projectFolder"), outs)); app.Reload(); break;
                    }
            }
            Push(true); Send(new { done = V("do") });
        }
    }
}
