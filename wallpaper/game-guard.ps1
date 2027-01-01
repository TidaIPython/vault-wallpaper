# Notices when a game is open, so the wallpaper hides and stops working. Writes game-data.js, which
# the page (index.html), watch-live.ps1 and update-graph.ps1 read. Started by update-graph.ps1, one copy at a time.
# A game is: a program from a game folder (Steam, Epic, Xbox, Riot, GOG, Ubisoft, EA, Minecraft), the Roblox player, or a
# name listed in games.txt beside this script (one per line, such as "mygame.exe"), with a window that is not minimized;
# or any other program that fills the whole screen, except browsers and the desktop's own programs.
# It looks at program paths and window sizes only, writes down only the open game's name until it is closed, closes nothing and sends nothing anywhere.
# To switch it off: create an empty file "game-off.txt" beside this script.
param([switch]$Once)   # testing: say once what it sees, and write nothing
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$offFile = Join-Path $here 'game-off.txt'
function Test-Needed { -not (Test-Path -LiteralPath $offFile) -and @(Get-Process -Name Lively, VaultWallpaper -ErrorAction SilentlyContinue).Count -gt 0 }
if (-not $Once) {
    if (-not (Test-Needed)) { exit 0 }
    $created = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Local\VaultWallpaperGameGuard', [ref]$created)
    if (-not $created) { exit 0 }
}
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.IO; using System.Runtime.InteropServices; using System.Text; using System.Text.RegularExpressions;
public static class GameGuard {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct MONITORINFO { public int Size; public RECT Mon, Work; public int Flags; }
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h, uint f);
  [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, uint pid);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, uint f, StringBuilder s, ref uint n);
  static readonly Regex Games = new Regex(@"\\steamapps\\common\\|\\Epic Games\\(?!Launcher\\)|\\XboxGames\\|\\Riot Games\\(?!Riot Client\\)|\\GOG Games\\|\\GOG Galaxy\\Games\\|\\Ubisoft Game Launcher\\games\\|\\EA Games\\|\\RobloxPlayerBeta\.exe$|\\Minecraft\.Windows\.exe$|\\(\.?minecraft|curseforge|PrismLauncher|Modrinth)[^\\]*\\.*\\javaw\.exe$|\\Minecraft Launcher\\runtime\\.*\\javaw\.exe$|\\Microsoft\.4297127D64EC6_[^\\]*\\.*\\javaw\.exe$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
  // Tools that Steam or a full screen would otherwise make look like games.
  static readonly Regex Never = new Regex(@"^(lively.*|vaultwallpaper|wallpaper32|wallpaper64|blender|obs64|steamwebhelper|explorer|msedge|msedgewebview2|chrome|firefox|brave|opera|vivaldi|zen|lockapp|logonui|searchhost|shellexperiencehost|startmenuexperiencehost|textinputhost|screenclippinghost|snippingtool|applicationframehost|robloxstudiobeta|powershell|pwsh|conhost|cmd|windowsterminal|code|claude|codex|obsidian|rainmeter|nvidia overlay)$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
  static string PathOf(uint pid) {
    IntPtr p = OpenProcess(0x1000, false, pid); if (p == IntPtr.Zero) return "";
    try { var s = new StringBuilder(1024); uint n = 1024; return QueryFullProcessImageName(p, 0, s, ref n) ? s.ToString() : ""; } finally { CloseHandle(p); }
  }
  static bool Fills(IntPtr h) {
    RECT r; if (!GetWindowRect(h, out r)) return false;
    var i = new MONITORINFO(); i.Size = Marshal.SizeOf(typeof(MONITORINFO)); if (!GetMonitorInfo(MonitorFromWindow(h, 2), ref i)) return false;
    return r.L <= i.Mon.L && r.T <= i.Mon.T && r.R >= i.Mon.R && r.B >= i.Mon.B;
  }
  public static void Init() { try { SetProcessDPIAware(); } catch { } }
  // The name of the open game, or "" when there is none.
  public static string Find(string[] extra) {
    string found = ""; var seen = new Dictionary<uint, string>(); IntPtr fore = GetForegroundWindow();
    EnumProc look = delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h) || IsIconic(h)) return true;
      RECT r; if (!GetWindowRect(h, out r) || r.R - r.L < 400 || r.B - r.T < 300) return true;
      uint pid; GetWindowThreadProcessId(h, out pid); string path;
      if (!seen.TryGetValue(pid, out path)) { path = PathOf(pid); seen[pid] = path; }
      if (path == "") return true;
      string exe = Path.GetFileName(path), name = Path.GetFileNameWithoutExtension(path);
      bool own = false; foreach (var e in extra) if (string.Equals(e, exe, StringComparison.OrdinalIgnoreCase) || string.Equals(e, name, StringComparison.OrdinalIgnoreCase)) own = true;
      if (!own && Never.IsMatch(name)) return true;
      if (own || Games.IsMatch(path) || (h == fore && Fills(h))) { found = name; return false; }
      return true;
    };
    EnumWindows(look, IntPtr.Zero); GC.KeepAlive(look); return found;
  }
}
'@
[GameGuard]::Init()
$list = Join-Path $here 'games.txt'
function Get-Extra { if (Test-Path -LiteralPath $list) { return ,[string[]]@(Get-Content -LiteralPath $list | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) }; return ,[string[]]@() }
if ($Once) { $g = [GameGuard]::Find((Get-Extra)); if ($g) { "Game: $g" } else { 'No game open' }; exit 0 }

$out = Join-Path $here 'game-data.js'
$utf8 = New-Object System.Text.UTF8Encoding $false
$epoch = [datetime]'1970-01-01'
function Set-Game([bool]$on) {
    $t = [int64]((Get-Date).ToUniversalTime() - $epoch).TotalSeconds
    try { [System.IO.File]::WriteAllText($out, ('window.GAME = {"on":' + $(if ($on) { 'true' } else { 'false' }) + ',"t":' + $t + $(if ($on) { ',"name":"' + ($script:name -replace '[^\w .-]', '') + '"' } else { '' }) + '};'), $utf8) } catch { }
}
$started = Get-Date; $tick = 0; $on = $false; $name = ''; $miss = 0; $extra = Get-Extra
Set-Game $false
try {
    while ($true) {
        if ($tick % 15 -eq 14) {
            if (-not (Test-Needed)) { break }
            if ((Get-Item -LiteralPath $PSCommandPath).LastWriteTime -gt $started) { break }   # a newer version: the next minute starts it
            $extra = Get-Extra
            if ($on) { Set-Game $true }   # still playing; without this the page comes back by itself after two minutes
        }
        $g = ''; try { $g = [GameGuard]::Find($extra) } catch { }
        if ($g) { $miss = 0; $name = $g; if (-not $on) { $on = $true; Set-Game $true } }
        elseif ($on) { $miss++; if ($miss -ge 2) { $on = $false; Set-Game $false } }   # two looks, so a loading screen does not flash it back
        $tick++
        Start-Sleep -Seconds 2
    }
} finally { Set-Game $false }
