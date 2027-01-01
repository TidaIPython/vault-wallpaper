# Passes the mouse WHEEL, and a drag with the MIDDLE button, on to the wallpaper, because Lively does not and the wallpaper's window ignores wheel
# messages posted to it. So the turned amount is written as one number to wheel-data.js, which the page reads. No keys,
# no clicks and no positions are kept (a middle-button drag over the bare desktop is kept only as how far it moved).
# One thing besides the wheel: when the chat panel's "claude" or "codex" line or a chat's core is clicked, the page asks
# for a chat at http://127.0.0.1:47613/open?s=<chat id, or new>&tool=<claude, codex or the id of an assistant from assistants-data.js>, and this starts chat\cmd-host.ps1
# (that chat in a command window in the panel's place). Only this PC can reach that address, only the wallpaper's own
# page (no web site) is listened to, and nothing but a chat id and the tool's name is read from the request.
# /visit accepts only a random key for a recent HTTPS link in live-data.js.
# The page also asks it to keep what was chosen there (/save?k=<name>&v=<value>: the vault, folded panels, light or dark),
# in page-data.js, because Lively starts the page with an empty browser profile every time.
# /front?a=<claude, codex or an assistant's id> brings the window of that assistant's app to the front.
# /say opens owner-message.ps1, the box for one message to all the assistants; only the place for it (four numbers, and light or dark) is read.
# It never swallows or delays the wheel for any program: every event is handed on unchanged,
# and a copy goes to the wallpaper only when the pointer is over the bare desktop. No administrator rights, no port.
# It stops when neither Lively nor the app (VaultWallpaper.exe) runs. To switch it off: create an empty file "wheel-off.txt" beside this script.
param([int]$TestSteps = 0)    # a number posts that many wheel steps to the wallpaper once and exits (for testing)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$off = Join-Path $here 'wheel-off.txt'
if ((Test-Path -LiteralPath $off) -and -not $TestSteps) { exit 0 }
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\VaultWallpaperWheel', [ref]$created)
if (-not $created -and -not $TestSteps) { exit 0 }
Add-Type -ReferencedAssemblies System.Windows.Forms,System.Web.Extensions @"
using System; using System.Text; using System.IO; using System.Diagnostics; using System.Net; using System.Net.Sockets; using System.Text.RegularExpressions; using System.Runtime.InteropServices; using System.Windows.Forms;
public static class Wheel {
  delegate IntPtr HookProc(int code, IntPtr w, IntPtr l);
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct MSLL { public POINT pt; public uint mouseData, flags, time; public IntPtr extra; }
  [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int id, HookProc f, IntPtr mod, uint thread);
  [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint f);
  [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
  [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string n);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern uint GetDpiForSystem();
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
  [DllImport("kernel32.dll")] static extern bool SetHandleInformation(IntPtr h, uint mask, uint flags);
  static volatile bool openAsked = false, vaultAsked = false, projectAsked = false; static volatile string openSession = "", openTool = "claude", openVault = "0"; static DateTime lastOpen = DateTime.MinValue; static string hostScript;
  // The page's request when a chat's core is clicked. A request carrying a web site's address (Origin or Referer with
  // http or https) is refused, so no page on the internet can open a chat here.
  static System.Collections.Generic.SortedDictionary<string, string> saved = new System.Collections.Generic.SortedDictionary<string, string>();
  static string savedFile { get { return Path.Combine(Path.GetDirectoryName(outFile), "page-data.js"); } }
  // The wallpaper sends only an opaque key. Look up the recent page locally.
  public class Feed { public Session[] sessions {get;set;} }
  public class Session { public Page[] pages {get;set;} }
  public class Helper { public string id {get;set;} public string tool {get;set;} public string url {get;set;} public string @in {get;set;} public string app {get;set;} public string window {get;set;} }
  public class Page { public string key {get;set;} public string url {get;set;} public long t {get;set;} }
  public static string PageForKey(string file, string key) {
    if (!Regex.IsMatch(key, @"\A[a-f0-9]{32}\z")) return null;
    string raw = File.ReadAllText(file).Trim();
    const string prefix = "window.LIVE = ";
    if (!raw.StartsWith(prefix) || !raw.EndsWith(";")) return null;
    var json = new System.Web.Script.Serialization.JavaScriptSerializer();
    json.MaxJsonLength = 8 * 1024 * 1024;
    var data = json.Deserialize<Feed>(raw.Substring(prefix.Length, raw.Length-prefix.Length-1));
    if (data == null || data.sessions == null) return null;
    long now = (long)(DateTime.UtcNow-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalSeconds;
    foreach (Session s in data.sessions) {
      if (s.pages == null) continue;
      foreach (Page p in s.pages) {
        if (p.key != key || p.t < now-21600 || p.t > now+60 || String.IsNullOrEmpty(p.url) || p.url.Length > 240) continue;
        Uri u;
        if (Regex.IsMatch(p.url, @"\Ahttps://(?:[a-z0-9][a-z0-9-]{0,62}\.)+[a-z]{2,24}/[A-Za-z0-9_./~-]*\z")
            && !p.url.Contains("..") && Uri.TryCreate(p.url, UriKind.Absolute, out u)
            && u.HostNameType == UriHostNameType.Dns && !u.IsLoopback) return u.AbsoluteUri;
      }
    }
    return null;
  }
  static DateTime lastVisit = DateTime.MinValue;
  static bool Visit(string key) {
    if ((DateTime.UtcNow - lastVisit).TotalMilliseconds < 700) return false;
    try {
      string url = PageForKey(Path.Combine(Path.GetDirectoryName(outFile),"live-data.js"),key);
      if (url == null) return false;
      lastVisit = DateTime.UtcNow;
      Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
      return true;
    } catch { return false; }
  }
  static void LoadSaved() {
    try { foreach (Match m in Regex.Matches(File.ReadAllText(savedFile), "\"([A-Za-z]{1,20})\":\"([A-Za-z0-9]{0,20})\"")) saved[m.Groups[1].Value] = m.Groups[2].Value; } catch { }
  }
  static void Save(string k, string v) {
    if (!saved.ContainsKey(k) && saved.Count >= 20) return;
    saved[k] = v; var parts = new System.Collections.Generic.List<string>();
    foreach (var p in saved) parts.Add("\"" + p.Key + "\":\"" + p.Value + "\"");
    File.WriteAllText(savedFile, "window.SAVED = {" + string.Join(",", parts.ToArray()) + "};");
  }
  static void Listen() {
    LoadSaved();
    // The port can still be held by an earlier copy that is shutting down, or by the one this replaced; a single try
    // that gave up left the helper running with a dead port, and the page's clicks went nowhere until it was restarted
    //, so keep trying every few seconds instead.
    TcpListener l = null;
    while (l == null) { try { l = new TcpListener(IPAddress.Loopback, 47613); l.Start(); } catch { l = null; System.Threading.Thread.Sleep(3000); } }
    // The chat window this starts must not inherit the listening socket: when it did, the port stayed taken by the
    // window's processes after the helper itself had ended, and no new helper could listen until the window closed.
    SetHandleInformation(l.Server.Handle, 1, 0);
    while (true) {
      try {
        using (var c = l.AcceptTcpClient()) {
          c.ReceiveTimeout = 2000; var st = c.GetStream(); var buf = new byte[4096]; int n = st.Read(buf, 0, buf.Length);
          string req = Encoding.ASCII.GetString(buf, 0, Math.Max(0, n));
          // v: which of the wallpaper's vaults the page is showing (0 = this one, then vaults.json in order), so a new chat
          // opens in it; only a number is read, and cmd-host.ps1 looks the folder up itself.
          var m = Regex.Match(req, @"^GET /open\?s=([0-9a-f-]{36}|cloud|new)(&tool=([a-z]{2,12}))?(&v=(\d{1,3}))?(&t=\d+)? HTTP");
          bool web = Regex.IsMatch(req, @"(?im)^(origin|referer):\s*https?:");
          if (m.Success && !web) { openSession = m.Groups[1].Value; openTool = m.Groups[3].Success ? m.Groups[3].Value : "claude"; openVault = m.Groups[5].Success ? m.Groups[5].Value : "0"; openAsked = true; }
          var visit = Regex.Match(req, @"^GET /visit\?key=([a-f0-9]{32})&t=\d+ HTTP");
          if (visit.Success && !web && Regex.IsMatch(req, @"(?im)^Host:\s*127\.0\.0\.1:47613\r?$") && Visit(visit.Groups[1].Value)) {
            var gif = Convert.FromBase64String("R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==");
            var hdr = Encoding.ASCII.GetBytes("HTTP/1.1 200 OK\r\nContent-Type: image/gif\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: "+gif.Length+"\r\n\r\n");
            st.Write(hdr,0,hdr.Length); st.Write(gif,0,gif.Length); continue;
          }
          var sv = Regex.Match(req, @"^GET /save\?k=([A-Za-z]{1,20})&v=([A-Za-z0-9]{0,20})(&t=\d+)? HTTP");
          if (sv.Success && !web) Save(sv.Groups[1].Value, sv.Groups[2].Value);
          // /front: a click on "needs you" brings the app or browser window of the assistant that asks to the front
          var fr = Regex.Match(req, @"^GET /front\?a=([a-z]{2,12})(&t=\d+)? HTTP");
          if (fr.Success && !web) Front(fr.Groups[1].Value);
          // the vault menu's +: new-vault.ps1 asks for a name and makes the vault
          if (!web && Regex.IsMatch(req, @"^GET /newvault(\?t=\d+)? HTTP")) vaultAsked = true;
          // the bar's "Add project", Manual: add-project.ps1 asks for the folder
          if (!web && Regex.IsMatch(req, @"^GET /addproject(\?t=\d+)? HTTP")) projectAsked = true;
          // the Handoff panel's bubble: the text field is a window of its own, because the wallpaper gets no keys
          var say = Regex.Match(req, @"^GET /say\?x=(\d{1,5})&y=(\d{1,5})&w=(\d{1,5})&h=(\d{1,5})&l=([01])(&q=(\d{12}h\d{1,10}))?(&p=1)?(&to=([a-z]{2,12}))?(&t=\d+)? HTTP");
          if (say.Success && !web) { sayAt = " -X " + say.Groups[1].Value + " -Y " + say.Groups[2].Value + " -W " + say.Groups[3].Value + " -H " + say.Groups[4].Value + " -Light " + say.Groups[5].Value + (say.Groups[7].Success ? " -Q " + say.Groups[7].Value : "") + (say.Groups[8].Success ? " -Project" : "") + (say.Groups[10].Success ? " -Tab " + say.Groups[10].Value : ""); sayAsked = true; }
          var r = Encoding.ASCII.GetBytes("HTTP/1.1 204 No Content\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"); st.Write(r, 0, r.Length);
        }
      } catch { }
    }
  }
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  // The Claude and Codex apps, or what assistants-data.js names: "app" (a program) or "window" (part of a window's title).
  // Only windows that are already there are shown; a "web" assistant without one gets its page opened in the browser.
  static void Front(string id) {
    try {
      string app = id == "claude" ? "claude" : id == "codex" ? "ChatGPT" : null, title = null; IntPtr h = IntPtr.Zero;
      string f = Path.Combine(Path.GetDirectoryName(outFile), "assistants-data.js");
      if (app == null && File.Exists(f)) {
        string raw = File.ReadAllText(f); int a = raw.IndexOf('['), b = raw.LastIndexOf(']');
        foreach (Helper x in new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<Helper[]>(raw.Substring(a, b-a+1))) if (x.id == id) { app = x.app; title = x.window; }
      }
      if (!String.IsNullOrEmpty(app)) foreach (Process p in Process.GetProcessesByName(app)) if (p.MainWindowHandle != IntPtr.Zero && p.MainWindowTitle != "") { h = p.MainWindowHandle; break; }
      if (h == IntPtr.Zero && !String.IsNullOrEmpty(title)) EnumWindows((w, l) => {
        if (!IsWindowVisible(w)) return true; var s = new StringBuilder(300); GetWindowText(w, s, 300);
        if (s.ToString().IndexOf(title, StringComparison.OrdinalIgnoreCase) < 0) return true; h = w; return false; }, IntPtr.Zero);
      if (h == IntPtr.Zero) { InBrowser(id); return; }
      if (IsIconic(h)) ShowWindow(h, 9);
      uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
      bool j = other != 0 && other != me && AttachThreadInput(me, other, true);
      SetForegroundWindow(h); if (j) AttachThreadInput(me, other, false);
    } catch { }
  }
  static volatile bool sayAsked = false; static string sayAt = ""; static DateTime lastSay = DateTime.MinValue;
  static void Say() {
    if (!sayAsked) return; sayAsked = false;
    if ((DateTime.UtcNow - lastSay).TotalSeconds < 1) return; lastSay = DateTime.UtcNow;
    string script = Path.Combine(Path.GetDirectoryName(outFile), "owner-message.ps1"); if (!File.Exists(script)) return;
    try { var si = new ProcessStartInfo("powershell.exe", "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"" + sayAt); si.UseShellExecute = false; si.CreateNoWindow = true; Process.Start(si); } catch { }
  }
  static DateTime lastVault = DateTime.MinValue;
  static void NewVault() {
    if (!vaultAsked && !projectAsked) return; string which = vaultAsked ? "new-vault.ps1" : "add-project.ps1"; vaultAsked = projectAsked = false;
    if ((DateTime.UtcNow - lastVault).TotalSeconds < 5) return; lastVault = DateTime.UtcNow;
    string script = Path.Combine(Path.GetDirectoryName(hostScript), "..", which); if (!File.Exists(script)) return;
    try { var si = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + Path.GetFullPath(script) + "\""); si.UseShellExecute = false; si.CreateNoWindow = true; Process.Start(si); } catch { }
  }
  // An assistant from assistants-data.js with "tool":"web" and "in":"browser" has no window here: its page opens in the
  // default browser. True: that was done.
  static bool InBrowser(string tool) {
    try {
      string raw = File.ReadAllText(Path.Combine(Path.GetDirectoryName(outFile),"assistants-data.js"));
      int a = raw.IndexOf('['), b = raw.LastIndexOf(']'); if (a < 0 || b < a) return false;
      foreach (Helper h in new System.Web.Script.Serialization.JavaScriptSerializer().Deserialize<Helper[]>(raw.Substring(a, b-a+1))) {
        if (h.id != tool || h.tool != "web" || h.@in != "browser") continue;
        if (Regex.IsMatch(h.url ?? "", @"\Ahttps://(?:[a-z0-9][a-z0-9-]{0,62}\.)+[a-z]{2,24}/[A-Za-z0-9_./~-]*\z")) Process.Start(new ProcessStartInfo(h.url) { UseShellExecute = true });
        return true;
      }
    } catch { }
    return false;
  }
  static void OpenChat() {
    NewVault();
    if (!openAsked) return; openAsked = false;
    if ((DateTime.UtcNow - lastOpen).TotalSeconds < 3 || !File.Exists(hostScript)) return;
    lastOpen = DateTime.UtcNow;
    if (InBrowser(openTool)) { openSession = ""; return; }
    try {
      string sid = openSession, tool = openTool; openSession = "";
      var si = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + hostScript + "\"" + (sid.Length == 36 ? " -Session " + sid : "") + " -Tool " + tool + " -VaultIndex " + openVault);
      si.UseShellExecute = false; si.CreateNoWindow = true; Process.Start(si);
    } catch { }
  }
  static HookProc proc = Hook; static IntPtr hook = IntPtr.Zero, target = IntPtr.Zero; static string offFile, outFile; static long total = 0, written = 0, panX = 0, panY = 0, panXw = 0, panYw = 0; static bool panning = false, panningW = false; static POINT panPt;
  // One small file: the wheel total, and how far a middle-button drag has moved (and whether it is still held).
  static void Flush() {
    if (total == written && panX == panXw && panY == panYw && panning == panningW) return;
    written = total; panXw = panX; panYw = panY; panningW = panning;
    try { File.WriteAllText(outFile, "window.WHEEL = " + total + "; window.PAN = [" + panX + ", " + panY + ", " + (panning ? 1 : 0) + "];"); } catch { }
  }
  static string Cls(IntPtr h) { var s = new StringBuilder(80); GetClassName(h, s, 80); return s.ToString(); }
  // The wallpaper is the browser surface that Lively has placed under the desktop's own windows.
  public static IntPtr Target() {
    if (target != IntPtr.Zero && IsWindow(target)) return target;
    target = IntPtr.Zero;
    EnumWindows((top, l) => {
      string c = Cls(top);
      if (c == "WorkerW" || c == "Progman") EnumChildWindows(top, (ch, l2) => { if (Cls(ch) == "Chrome_RenderWidgetHostHWND") { target = ch; return false; } return true; }, IntPtr.Zero);
      return target == IntPtr.Zero;
    }, IntPtr.Zero);
    return target;
  }
  static bool OverDesktop(POINT p) {
    IntPtr h = WindowFromPoint(p); if (h == IntPtr.Zero) return false;
    string c = Cls(h), r = Cls(GetAncestor(h, 2));
    return (r == "WorkerW" || r == "Progman") && (c == "SysListView32" || c == "SHELLDLL_DefView" || c == "WorkerW" || c == "Progman" || c.StartsWith("Chrome_") || c.StartsWith("Intermediate D3D"));
  }
  public static bool Send(int delta, int x, int y) {
    IntPtr t = Target(); if (t == IntPtr.Zero) return false;
    return PostMessage(t, 0x020A, (IntPtr)(delta << 16), (IntPtr)((y << 16) | (x & 0xFFFF)));
  }
  static IntPtr Hook(int code, IntPtr w, IntPtr l) {
    try {
      int msg = (int)w;
      if (code >= 0 && msg == 0x020A) {
        var m = (MSLL)Marshal.PtrToStructure(l, typeof(MSLL));
        if (OverDesktop(m.pt)) total += (short)(m.mouseData >> 16);
      } else if (code >= 0 && msg == 0x0207) {           // middle button down over the bare desktop starts a drag of the picture
        var m = (MSLL)Marshal.PtrToStructure(l, typeof(MSLL));
        if (OverDesktop(m.pt)) { panning = true; panPt = m.pt; }
      } else if (code >= 0 && msg == 0x0208) {           // middle button up ends it
        panning = false;
      } else if (code >= 0 && msg == 0x0200 && panning) {   // while held, only how far it moved is kept
        var m = (MSLL)Marshal.PtrToStructure(l, typeof(MSLL));
        panX += m.pt.X - panPt.X; panY += m.pt.Y - panPt.Y; panPt = m.pt;
      }
    } catch { }
    return CallNextHookEx(hook, code, w, l);       // always handed on unchanged
  }
  public static void Run(string off, string outp) {
    // Without this the pointer position Windows reports and the window lookup disagree on a scaled screen.
    if (!SetProcessDpiAwarenessContext((IntPtr)(-4))) SetProcessDPIAware();
    offFile = off; outFile = outp; hostScript = Path.Combine(Path.GetDirectoryName(outp), "chat", "cmd-host.ps1"); total = written = DateTime.UtcNow.Ticks / 10000000 % 100000 * 1000;   // a fresh starting number, so the page sees no jump
    var fast = new Timer(); fast.Interval = 15; fast.Tick += (s, e) => { Flush(); OpenChat(); Say(); }; fast.Start();
    hook = SetWindowsHookEx(14, proc, GetModuleHandle(null), 0);
    var lt = new System.Threading.Thread(Listen); lt.IsBackground = true; lt.Start();
    var timer = new Timer(); timer.Interval = 5000;
    timer.Tick += (s, e) => { if (File.Exists(offFile) || Process.GetProcessesByName("Lively").Length == 0 && Process.GetProcessesByName("VaultWallpaper").Length == 0) Application.ExitThread(); };
    timer.Start();
    Application.Run();
    UnhookWindowsHookEx(hook);
  }
  public static string Test(int steps, string outp) {
    long v = 0; try { var t = File.ReadAllText(outp); v = long.Parse(t.Substring(t.IndexOf('=') + 1).Trim(' ', ';')); } catch { }
    File.WriteAllText(outp, "window.WHEEL = " + (v + steps * 120) + ";"); return "wrote " + (v + steps * 120);
  }
}
"@
$data = Join-Path $here 'wheel-data.js'
if ($TestSteps) { [Wheel]::Test($TestSteps, $data); exit 0 }
try { [Wheel]::Run($off, $data) } finally { $mutex.ReleaseMutex() }
