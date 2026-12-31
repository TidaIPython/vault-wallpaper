# The wallpaper's live chat as a real command window: a new cmd window running Claude Code, or Codex (OpenAI's command
# line tool, -Tool codex), in the vault, its frame removed and set into a small borderless host where the wallpaper's
# chat panel is, kept behind all other windows. Started by a click on the panel's "claude" or "codex" line
# (wheel-helper.ps1) or by double-clicking "Claude in cmd on wallpaper.vbs" or "Codex in cmd on wallpaper.vbs".
# A click on a chat's core in the graph passes that chat's id: a small chat that is not running is carried on
# (claude --resume); a large one, a running one or a cloud one gets a fresh chat in the same folder.
# Without a chat id (the panel's line, the .vbs, another vault picked in the menu) it always starts a fresh chat, in the
# vault the wallpaper is showing.
# Started again while open, it brings the window back instead of opening a second one. The X ends that chat.
# It only places and colours the window, and reads only the end of that one transcript for its folder and size.
# It logs and sends nothing, presses and types nothing, opens no port.
# More assistants (assistants-data.js beside the page, optional): each has a name, the tool it runs on and a vault of its
# own, where its chats always start. -Tool takes its id (duet, dots) as well.
# An assistant with tool "web" and a url is a web page instead of a console: a browser window of its own (Chrome, else
# Edge) without its frame, set into the same host. It has its own browser profile under %LOCALAPPDATA%\VaultWallpaper, apart
# from the everyday browser, so its owner signs in there once; this script reads nothing from the page or the profile.
param([string]$Session = '', [string]$Tool = 'claude',   # Tool: claude (Claude Code), codex (OpenAI's Codex) or an assistant's id
      [int]$VaultIndex = 0,                                # which vault the wallpaper shows: 0 = this one, then vaults.json
      [switch]$Quiet,                                      # start minimized, and leave an open window as it is (the message box)
      [switch]$DryRun)                                     # testing only: say what would be opened, open nothing
$ErrorActionPreference = 'Stop'
$LargeTokens = 100000     # a chat whose context was at least this many tokens counts as large and gets a fresh one
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$wall = Split-Path -Parent $here
$vault = Split-Path -Parent $wall
# Who: whose window this is (claude, codex or an assistant's id). Tool: the program it runs, claude or codex.
$assist = @()
try { $assist = @((([System.IO.File]::ReadAllText((Join-Path $wall 'assistants-data.js'))) -replace '^\s*window\.ASSISTANTS\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.id -match '^[a-z]{2,12}$' -and $_.id -notin 'claude', 'codex' -and ($_.tool -in 'claude', 'codex' -or ($_.tool -eq 'web' -and $_.url -match '^https://[^\s"]+$')) }) } catch { $assist = @() }
$vaultPaths = @($vault); try { $vaultPaths += @(Get-Content -LiteralPath (Join-Path $wall 'vaults.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { ([string]$_.path).TrimEnd('\') }) } catch { }
function Get-Home($a) { for ($i = 1; $i -lt $vaultPaths.Count; $i++) { if ((Split-Path -Leaf $vaultPaths[$i]) -eq [string]$a.vault) { return $i } }; return -1 }
$Who = $Tool.ToLower()
# A chat named by its id belongs to the assistant in whose vault it was started.
if ($Who -in 'claude', 'codex' -and $assist.Count -and $Session -match '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') {
    $cr = $(if ($Who -eq 'codex') { Join-Path $env:USERPROFILE '.codex\sessions' } else { Join-Path $env:USERPROFILE '.claude\projects' })
    $cf = Get-ChildItem -Path $cr -Filter "*$Session.jsonl" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cf) {
        $cwd = ''
        try { $sr = New-Object System.IO.StreamReader([System.IO.File]::Open($cf.FullName, 'Open', 'Read', 'ReadWrite, Delete')); try { for ($i = 0; $i -lt 60 -and -not $cwd; $i++) { $ln = $sr.ReadLine(); if ($null -eq $ln) { break }; $cm = [regex]::Match($ln, '"cwd":"((?:[^"\\]|\\.)*)"'); if ($cm.Success) { $cwd = $cm.Groups[1].Value -replace '\\\\', '\' } } } finally { $sr.Close() } } catch { }
        foreach ($a in $assist) { $ho = Get-Home $a; if ($a.tool -eq $Who -and $ho -gt 0 -and ($cwd + '\').StartsWith($vaultPaths[$ho] + '\', [StringComparison]::OrdinalIgnoreCase)) { $Who = [string]$a.id; break } }
    }
}
# askclaude, askcodex, askdots: a message from the wallpaper's box. ask.py runs in the window and shows only the first and
# the last thing the assistant says. A window of its own, beside that tool's ordinary one.
$ask = ''; if ($Who -match '^ask(claude|codex|dots)$') { $ask = $Matches[1]; $Session = '' }
$me = $assist | Where-Object { $_.id -eq $Who } | Select-Object -First 1
if ($ask) {
    $Tool = $(if ($ask -eq 'claude') { 'claude' } else { 'codex' })
    if ($ask -eq 'dots') { $d = $assist | Where-Object { $_.id -eq 'dots' } | Select-Object -First 1; if ($d) { $VaultIndex = [Math]::Max(0, (Get-Home $d)) } }
}
elseif ($me) {
    $Tool = [string]$me.tool; $VaultIndex = Get-Home $me
    if ($Tool -eq 'web') { $VaultIndex = [Math]::Max(0, $VaultIndex) }
    elseif ($VaultIndex -lt 1) { if ($DryRun) { Write-Output "no vault called $($me.vault)" }; exit 1 }
}
else { if ($Who -ne 'codex') { $Who = 'claude' }; $Tool = $Who }
$order = @('claude', 'codex') + @($assist | ForEach-Object { [string]$_.id }) + @('askclaude', 'askcodex', 'askdots')      # from the right edge to the left
$slot = [Array]::IndexOf($order, $Who)
$web = $Tool -eq 'web'
# An assistant may have colours of its own: "colors": { "main": "#rrggbb", "light": "#rrggbb", "back": "#rrggbb" }
function Get-Own([string]$k, [int[]]$else) { $c = [string]$me.colors.$k; if ($c -match '^#([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})$') { return @([Convert]::ToInt32($Matches[1], 16), [Convert]::ToInt32($Matches[2], 16), [Convert]::ToInt32($Matches[3], 16)) }; return $else }
# A chat started from the wallpaper opens in the vault it is showing. Only folders listed in vaults.json can be named.
if ($VaultIndex -gt 0) {
    try { $vl = @(Get-Content -LiteralPath (Join-Path $wall 'vaults.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ }); $vp = [string]$vl[$VaultIndex - 1].path; if ($vp -and (Test-Path -LiteralPath $vp -PathType Container)) { $vault = $vp.TrimEnd('\') } } catch { }
}
$flag = Join-Path $wall ('window-' + $Who + '.js')         # one status file for each, so all can be open at once
# The vault's name for the window's title, from settings.json beside the page when there is one.
$settings = $null; $sf = Join-Path $wall 'settings.json'
if (Test-Path -LiteralPath $sf) { try { $settings = Get-Content -LiteralPath $sf -Raw | ConvertFrom-Json } catch { } }
$vaultName = [string]$settings.vaultName; if (-not $vaultName) { $vaultName = Split-Path -Leaf $vault }
if ($VaultIndex -gt 0) { $vaultName = Split-Path -Leaf $vault }      # another vault: its own folder name
# One window per tool: a Claude Code one and a Codex one can be open at once, side by side. Started again for the same
# tool and the same chat (or with no chat named), it brings that tool's window back (unfolded, with the focus). For a
# different chat (a click on another chat's core), that window is asked to close and this one takes its place, unless
# its chat is in the middle of a reply (its transcript written in the last 20 seconds): then it is only brought back,
# so no reply is cut off. A window that does not name its chat (not known yet, or an older version) is never switched.
# The same goes for another vault: asked for a chat in vault B while the open window works in vault A, a fresh one in B
# takes its place, unless its chat is working. The closed chat can be carried on by a click on its core.
function Get-LastText([string]$path, [int]$bytes) {
    try {
        $fs = [System.IO.File]::Open($path, 'Open', 'Read', 'ReadWrite, Delete')
        try { $n = [int][Math]::Min($fs.Length, $bytes); [void]$fs.Seek(-$n, 'End'); $buf = New-Object byte[] $n; $got = $fs.Read($buf, 0, $n); return [System.Text.Encoding]::UTF8.GetString($buf, 0, $got) } finally { $fs.Close() }
    } catch { return '' }
}
# Is that chat in the middle of something? Claude Code notes "busy" or "idle" for each running chat, and Codex logs the
# start and end of each task. Without either, a transcript line of the last 20 seconds counts (its own time stamp: the
# file's time stands still while Codex keeps the file open).
function Test-Busy([string]$id) {
    if (-not $id) { return $false }
    if ($Tool -eq 'claude') {
        foreach ($sf in Get-ChildItem -LiteralPath (Join-Path $env:USERPROFILE '.claude\sessions') -Filter '*.json' -ErrorAction SilentlyContinue) {
            try { $o = Get-Content -LiteralPath $sf.FullName -Raw | ConvertFrom-Json } catch { continue }
            if ($o.sessionId -eq $id -and $o.status -and (Get-Process -Id $o.pid -ErrorAction SilentlyContinue)) { return ($o.status -ne 'idle') }
        }
    }
    $root = $(if ($Tool -eq 'codex') { Join-Path $env:USERPROFILE '.codex\sessions' } else { Join-Path $env:USERPROFILE '.claude\projects' })
    $of = Get-ChildItem -Path $root -Filter "*$id.jsonl" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $of) { return $false }
    $tail = Get-LastText $of.FullName 4MB
    if ($Tool -eq 'codex') { $m = [regex]::Matches($tail, '"type":"event_msg","payload":\{"type":"(task_started|task_complete|turn_aborted)"'); if ($m.Count) { return ($m[$m.Count - 1].Groups[1].Value -eq 'task_started') } }
    $m = [regex]::Matches($tail, '"timestamp":"(\d{4}-[^"]+Z)"')
    if ($m.Count) { try { return ((Get-Date) - ([datetime]$m[$m.Count - 1].Groups[1].Value).ToLocalTime()).TotalSeconds -lt 20 } catch { } }
    return $false
}
$mine = $DryRun
$showName = 'Local\VaultWallpaperCmdShow-' + $Who; $closeName = 'Local\VaultWallpaperCmdClose-' + $Who
if (-not $DryRun) { $evt = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', $showName, [ref]$mine) }
$closeEvt = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', $closeName)
if (-not $mine) {
    if ($ask) { if (-not $Quiet) { [void]$evt.Set() }; exit 0 }      # ask.py in the open window finds the message by itself
    $openChat = ''
    try { $fl = Get-Content -LiteralPath $flag -Raw; if ($fl -match 'chat:\s*"([0-9a-f-]+)"') { $openChat = $Matches[1] } } catch { }
    $other = $openChat -and $Session -match '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' -and $Session -ne $openChat
    if (-not $Session) {
        # which vault the open window works in: from its status file, or for an older window from how it was started
        $openVault = $null; if ($fl -match 'vault:\s*(\d+)') { $openVault = [int]$Matches[1] }
        else {
            $op = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'cmd-host\.ps1' -and $_.CommandLine -match ('-Tool ' + $Who + '\b') } | Sort-Object CreationDate | Select-Object -First 1
            if ($op) { $openVault = $(if ($op.CommandLine -match '-VaultIndex (\d+)') { [int]$Matches[1] } else { 0 }) }
        }
        $other = $null -ne $openVault -and $openVault -ne $VaultIndex
    }
    if (-not $other) { [void]$evt.Set(); exit 0 }
    if (Test-Busy $openChat) { [void]$evt.Set(); exit 0 }
    [void]$closeEvt.Set(); $evt.Close()
    for ($i = 0; $i -lt 50 -and -not $mine; $i++) { Start-Sleep -Milliseconds 100; $evt = New-Object System.Threading.EventWaitHandle($false, 'AutoReset', $showName, [ref]$mine); if (-not $mine) { $evt.Close() } }
    if (-not $mine) { exit 0 }
}
[void]$closeEvt.WaitOne(0)      # a request left over from before is not for this window
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing @"
using System; using System.Runtime.InteropServices; using System.Windows.Forms;
public class CmdForm : Form {
  protected override bool ShowWithoutActivation { get { return true; } }
  protected override CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x80; return p; } }   // no taskbar or Alt+Tab entry
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] public static extern IntPtr SetParent(IntPtr c, IntPtr p);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool r);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern IntPtr SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetFocus();
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint f);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  // Gives the keyboard to the console. It belongs to another process, and Windows refuses SetFocus on another
  // thread's window unless the two threads' input is joined for the moment; without this every hand-over failed and
  // typing went to the heading until the window was closed and opened again.
  public static void FocusChild(IntPtr h) {
    if (h == IntPtr.Zero) return;
    uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(h, IntPtr.Zero);
    bool joined = other != me && AttachThreadInput(me, other, true);
    SetFocus(h);
    if (joined) AttachThreadInput(me, other, false);
  }
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  // For a web page's window: the browser's window, and where in it the page itself lies (below the browser's own title bar).
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
  [DllImport("user32.dll", EntryPoint = "GetWindowThreadProcessId")] static extern uint WindowPid(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  static string ClassOf(IntPtr h) { var s = new System.Text.StringBuilder(80); GetClassName(h, s, 80); return s.ToString(); }
  public static IntPtr FindBrowser(uint pid) {
    IntPtr r = IntPtr.Zero;
    EnumWindows((h, l) => { uint p; WindowPid(h, out p); if (p == pid && IsWindowVisible(h) && ClassOf(h) == "Chrome_WidgetWin_1") { r = h; return false; } return true; }, IntPtr.Zero);
    return r;
  }
  // left, top, right and bottom: how much of the browser's window lies around the page; null while there is no page yet
  public static int[] Around(IntPtr h) {
    int[] o = null; RECT a; if (!GetWindowRect(h, out a)) return null;
    EnumChildWindows(h, (c, l) => { RECT b; if (IsWindowVisible(c) && ClassOf(c) == "Chrome_RenderWidgetHostHWND" && GetWindowRect(c, out b) && b.R - b.L > 50 && b.B - b.T > 50) { o = new int[] { b.L - a.L, b.T - a.T, a.R - b.R, a.B - b.B }; return false; } return true; }, IntPtr.Zero);
    return o;
  }
  [DllImport("kernel32.dll")] static extern bool FreeConsole();
  [DllImport("kernel32.dll")] static extern bool AttachConsole(uint pid);
  [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateFile(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] struct COORD { public short X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct RECT16 { public short L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct INFOEX { public uint cb; public COORD size, cursor; public ushort attr; public RECT16 win; public COORD max; public ushort popup; public bool full;
    [MarshalAs(UnmanagedType.ByValArray, SizeConst = 16)] public uint[] table; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct FONTEX { public uint cb, index; public COORD size; public uint family, weight;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string face; }
  [DllImport("kernel32.dll")] static extern bool GetConsoleScreenBufferInfoEx(IntPtr h, ref INFOEX i);
  [DllImport("kernel32.dll")] static extern bool SetConsoleScreenBufferInfoEx(IntPtr h, ref INFOEX i);
  [DllImport("kernel32.dll")] static extern bool SetCurrentConsoleFontEx(IntPtr h, bool max, ref FONTEX f);
  // Joins the new window's console for a moment to give it the wallpaper's colours and font, and returns its window.
  public static IntPtr Style(uint pid, uint[] colours, string face, short px) {
    FreeConsole();
    if (!AttachConsole(pid)) return IntPtr.Zero;
    IntPtr win = GetConsoleWindow();
    IntPtr o = CreateFile("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (o != (IntPtr)(-1)) {
      var i = new INFOEX(); i.cb = (uint)Marshal.SizeOf(typeof(INFOEX));
      if (GetConsoleScreenBufferInfoEx(o, ref i)) { i.table = colours; i.attr = 0x07; i.popup = 0x87; i.win.R++; i.win.B++; SetConsoleScreenBufferInfoEx(o, ref i); }
      var f = new FONTEX(); f.cb = (uint)Marshal.SizeOf(typeof(FONTEX)); f.size.Y = px; f.family = 54; f.weight = 400; f.face = face;
      SetCurrentConsoleFontEx(o, false, ref f);
      CloseHandle(o);
    }
    FreeConsole();
    return win;
  }
}
"@
[void][CmdForm]::SetProcessDPIAware()
$scale = [CmdForm]::GetDpiForSystem() / 96.0

# The wallpaper's near-black and greys in the slots cmd uses for its background and text; the rest muted to match.
function C([int]$r, [int]$g, [int]$b) { [uint32]($r + 256 * $g + 65536 * $b) }
$colours = [uint32[]]@(
    (C 11 12 15), (C 70 96 150), (C 86 140 104), (C 78 140 150), (C 170 80 84), (C 138 92 245), (C 180 150 90), (C 200 204 211),
    (C 86 91 99), (C 120 150 210), (C 130 190 140), (C 120 190 200), (C 225 120 120), (C 167 139 250), (C 220 200 130), (C 232 234 238))

$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
# Alone, a window is as wide as the page's right-hand panels (#right, 525). With others open too, each is 390 wide (less
# on a small screen), side by side, 10 apart: Claude Code on the right, then Codex, then the assistants in their order.
$fullW = [int](525 * $scale); $pairW = [int](390 * $scale); $gapW = [int](10 * $scale)
$head = [int](22 * $scale); $w = $fullW; $h = [int](560 * $scale) + $head
$form = New-Object CmdForm
$form.FormBorderStyle = 'None'; $form.ShowInTaskbar = $false; $form.StartPosition = 'Manual'
$form.BackColor = [System.Drawing.Color]::FromArgb(11, 12, 15)
$form.SetBounds($screen.Right - [int](24 * $scale) - $w, $screen.Bottom - [int](72 * $scale) - $h, $w, $h)
# Colours: the wallpaper's greys, or the assistant's own, which also get a thin frame around the window
$own = $me -and $me.colors
function Get-Colour($v) { [System.Drawing.Color]::FromArgb($v[0], $v[1], $v[2]) }
$cBack = (Get-Colour (Get-Own 'back' @(11, 12, 15))); $cText = (Get-Colour (Get-Own 'light' @(138, 144, 153)))
$cLine = (Get-Colour (Get-Own 'main' @(31, 34, 39))); $cTab = (Get-Colour (Get-Own 'main' @(111, 117, 126)))
$rim = $(if ($own) { [Math]::Max(1, [int]$scale) } else { 0 }); $inset = $(if ($own) { [int](8 * $scale) } else { 0 })
$form.BackColor = $cBack
$font = New-Object System.Drawing.Font('Segoe UI', 7.5)
function New-Label([string]$text, [int]$x, [int]$width) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.Font = $font; $l.ForeColor = $cText
    $l.SetBounds($x, $rim, $width, $head - $rim - 1); $l.TextAlign = 'MiddleLeft'; $form.Controls.Add($l); return $l
}
$title = New-Label '' $inset ($w - [int](60 * $scale) - $inset)       # filled in once the folder is known
$fold = New-Label ([string][char]0x2212) ($w - [int](52 * $scale)) ([int](24 * $scale)); $fold.Cursor = 'Hand'
$shut = New-Label ([string][char]0x00D7) ($w - [int](24 * $scale)) ([int](24 * $scale) - $rim); $shut.Cursor = 'Hand'
# one hairline under the heading, like the wallpaper's own panels
$rule = New-Object System.Windows.Forms.Panel; $rule.BackColor = $cLine; $rule.SetBounds(0, $head - 1, $w, 1); $form.Controls.Add($rule)
$body = New-Object System.Windows.Forms.Panel
$gap = $(if ($web) { 0 } else { [int](4 * $scale) })
$body.BackColor = $form.BackColor; $body.SetBounds($rim, $head + $gap, $w - 2 * $rim, $h - $head - $gap - $rim)
$form.Controls.Add($body)
if ($own) {
    $form.add_Paint({ param($sender, $e) $pen = New-Object System.Drawing.Pen $cLine, $rim; $pen.Alignment = 'Inset'; $e.Graphics.DrawRectangle($pen, 0, 0, $form.ClientSize.Width - $(if ($rim -eq 1) { 1 } else { 0 }), $form.ClientSize.Height - $(if ($rim -eq 1) { 1 } else { 0 })); $pen.Dispose() })
    foreach ($b in $fold, $shut) { $b.add_MouseEnter({ $this.ForeColor = $cTab }); $b.add_MouseLeave({ $this.ForeColor = $cText }) }
}

# Which folder, and fresh or carried on. Only a chat named by its id is carried on.
$projects = Join-Path $env:USERPROFILE '.claude\projects'
function Read-Part([string]$path, [int]$bytes, [bool]$end) {
    # the first or last part of a transcript, read while Claude Code may still be writing it
    try {
        $fs = [System.IO.File]::Open($path, 'Open', 'Read', 'ReadWrite'); $n = [int][Math]::Min($fs.Length, $bytes)
        if ($end) { [void]$fs.Seek(-$n, 'End') }
        $buf = New-Object byte[] $n; [void]$fs.Read($buf, 0, $n); $fs.Close(); return [System.Text.Encoding]::UTF8.GetString($buf)
    } catch { return '' }
}
function Test-Running([string]$id, $file) {
    # Claude Code keeps one small file per running chat in ~\.claude\sessions, named by its process id. If that folder
    # is there, a chat runs when such a file names it and its process is alive; without the folder, a transcript
    # written in the last 3 minutes counts as running.
    $sdir = Join-Path $env:USERPROFILE '.claude\sessions'
    if (Test-Path -LiteralPath $sdir) {
        foreach ($sf in Get-ChildItem -LiteralPath $sdir -Filter '*.json' -ErrorAction SilentlyContinue) {
            $txt = Read-Part $sf.FullName 4000 $false
            if ($txt -notmatch ('"sessionId":"' + [regex]::Escape($id) + '"')) { continue }
            $pm = [regex]::Match($txt, '"pid":(\d+)')
            if ($pm.Success -and (Get-Process -Id ([int]$pm.Groups[1].Value) -ErrorAction SilentlyContinue)) { return $true }
        }
        return $false
    }
    return ((Get-Date) - $file.LastWriteTime).TotalMinutes -lt 3
}
$dir = $vault; $resume = ''; $what = 'fresh'; $file = $null; $run = ''
$isId = $Session -match '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
$codexDir = Join-Path $env:USERPROFILE '.codex\sessions'
function Get-CodexCwd([string]$head) { $m = [regex]::Match($head, '"cwd":"((?:[^"\\]|\\.)*)"'); if ($m.Success) { return ($m.Groups[1].Value -replace '\\\\', '\') }; return '' }
if ($Tool -eq 'codex') {
    # Codex: the "codex" command on the path (npm install -g @openai/codex), or else the copy inside the Codex desktop app,
    # which needs --no-daemon (without it, it only says "install a packaged Codex CLI" and stops). Its threads
    # are rollout files under ~\.codex\sessions, one per thread, whose first lines name the folder it was started in.
    # A thread written in the last 3 minutes counts as running.
    $exe = $null
    $alone = ''
    if (Get-Command codex -ErrorAction SilentlyContinue) { $exe = 'codex' }
    else { try { $loc = (Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation; if ($loc -and (Test-Path -LiteralPath (Join-Path $loc 'app\resources\codex.exe'))) { $env:Path = (Join-Path $loc 'app\resources') + ';' + $env:Path; $exe = 'codex'; $alone = ' --no-daemon' } } catch { } }
    if ($isId) { $file = Get-ChildItem -Path $codexDir -Filter "*$Session.jsonl" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1 }
    if ($file) {
        if ($isId) { $c = Get-CodexCwd (Read-Part $file.FullName 8000 $false); if ($c -and (Test-Path -LiteralPath $c -PathType Container)) { $dir = $c } }
        $tail = Read-Part $file.FullName 400000 $true
        $u = [regex]::Matches($tail, '"type":"token_usage_record".{0,400}?"usage":\{[^}]*\}'); $ctx = 0
        if ($u.Count) { $v = [regex]::Match($u[$u.Count - 1].Value, '"input_tokens":(\d+)'); if ($v.Success) { $ctx = [int64]$v.Groups[1].Value } }
        if ($ctx -lt $LargeTokens -and ((Get-Date) - $file.LastWriteTime).TotalMinutes -ge 3) { $resume = " resume $Session"; $what = 'carried on' }
    }
    if ($exe) { $run = 'codex' + $resume + $alone } else { $run = 'echo Codex is not installed. Install the Codex app from OpenAI, or run:  npm install -g @openai/codex' }
}
elseif ($isId) {
    $file = Get-ChildItem -Path $projects -Filter "$Session.jsonl" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
}
if ($file -and $Tool -eq 'claude') {
    $tail = Read-Part $file.FullName 400000 $true
    $top = Read-Part $file.FullName 200000 $false
    # the folder the chat was started in (it can move about later), from the start of the transcript
    if ($isId) {
        $m = [regex]::Match($top + $tail, '"cwd":"((?:[^"\\]|\\.)*)"')
        if ($m.Success) { $c = $m.Groups[1].Value -replace '\\\\', '\'; if (Test-Path -LiteralPath $c -PathType Container) { $dir = $c } }
    }
    $u = [regex]::Matches($tail, '"usage":\{[^}]*\}'); $ctx = 0
    if ($u.Count) { foreach ($k in 'input_tokens', 'cache_read_input_tokens', 'cache_creation_input_tokens') { $v = [regex]::Match($u[$u.Count - 1].Value, '"' + $k + '":(\d+)'); if ($v.Success) { $ctx += [int64]$v.Groups[1].Value } } }
    if ($ctx -lt $LargeTokens -and -not (Test-Running $Session $file)) { $resume = " --resume $Session"; $what = 'carried on' }
}
if ($Tool -eq 'claude') { $run = 'claude' + $resume }
if ($ask) { $run = 'python "' + (Join-Path $here 'ask.py') + '" ' + $ask }
# A plain console window (conhost), never a terminal tab, so it can be set into the panel.
# The folder is given as the window's starting folder, so no path has to survive being quoted twice.
$cmdLine = $(if ($ask) { '/c' } else { '/k' }) + ' "title ' + $vaultName + ' ' + $Who + ' & ' + $run + '"'
# the vault this window works in, for the next click: the chat's own folder when it was named by its id
$inVault = $VaultIndex
if ($isId) { $i = 0; $roots = @((Split-Path -Parent $wall)); try { $roots += @(Get-Content -LiteralPath (Join-Path $wall 'vaults.json') -Raw | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { [string]$_.path }) } catch { }
    foreach ($r in $roots) { if ($r -and ($dir + '\').StartsWith($r.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { $inVault = $i }; $i++ } }
$dot = '  ' + [char]0x00B7 + '  '; $title.Text = 'LIVE CHAT' + $dot + $Who.ToUpper() + $dot + $what.ToUpper() + $dot + (Split-Path -Leaf $dir).ToUpper()
if ($ask) { $title.Text = 'YOU ASKED ' + $ask.ToUpper() + $dot + (Split-Path -Leaf $dir).ToUpper() }
if ($web) { $title.Text = ([string]$me.name).ToUpper() + $dot + ([uri]$me.url).Host.ToUpper() }
if ($DryRun -and $web) { Write-Output ("heading: " + $title.Text); Write-Output ("page:    " + $me.url); exit 0 }
if ($DryRun) { Write-Output ("heading: " + $title.Text); Write-Output ("folder:  " + $dir); Write-Output ("cmd:     " + $cmdLine); Write-Output ("file:    " + $(if ($file) { $file.FullName } else { '(none)' })); exit 0 }
if ($web) {
    $exe = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $exe) { exit 1 }
    $profileDir = Join-Path $env:LOCALAPPDATA ('VaultWallpaper\' + $Who + '-browser'); New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    # left over from a window that did not end properly: only a browser started on this very profile
    Get-CimInstance Win32_Process -Filter ("Name='" + (Split-Path -Leaf $exe) + "'") -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($profileDir) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    $con = Start-Process -FilePath $exe -PassThru -ArgumentList "--app=$($me.url)", "--user-data-dir=`"$profileDir`"", '--no-first-run', '--no-default-browser-check', '--disable-sync', '--disable-background-mode', '--hide-crash-restore-bubble', "--window-position=$($form.Left),$($form.Top + $head)", "--window-size=$([int]($w / $scale)),$([int](($h - $head) / $scale))"
}
else { $con = Start-Process -FilePath "$env:SystemRoot\System32\conhost.exe" -ArgumentList ("$env:SystemRoot\System32\cmd.exe " + $cmdLine) -WorkingDirectory $dir -WindowStyle Hidden -PassThru }
$script:hwnd = [IntPtr]::Zero
$script:cmdPid = 0
function Set-Inside {
    if ($web) {      # the browser's title bar and edges are pushed just outside the panel, so only the page shows
        if ($script:hwnd -eq [IntPtr]::Zero) { return }
        $a = [CmdForm]::Around($script:hwnd); $max = [int](60 * $scale)
        if ($a -and -not ($a | Where-Object { $_ -lt 0 -or $_ -gt $max })) { $script:around = $a }
        $a = $script:around; [void][CmdForm]::MoveWindow($script:hwnd, -$a[0], -$a[1], $body.Width + $a[0] + $a[2], $body.Height + $a[1] + $a[3], $true); return
    }
    # The console's scroll bar is pushed just past the panel's right edge, so only the text area shows.
    $bar = [CmdForm]::GetSystemMetrics(2)
    if ($script:hwnd -ne [IntPtr]::Zero) { [void][CmdForm]::MoveWindow($script:hwnd, 0, 0, $body.Width + $bar, $body.Height, $true) }
}
$script:around = @(0, 0, 0, 0)
function Find-Console {
    if ($web) {
        $hw = [CmdForm]::FindBrowser([uint32]$con.Id); if ($hw -eq [IntPtr]::Zero) { return }
        [void][CmdForm]::SetWindowLong($hw, -16, (([CmdForm]::GetWindowLong($hw, -16) -band 0x7F30FFFF) -bor 0x40000000))      # no frame, not a popup; a child of the panel
        [void][CmdForm]::SetParent($hw, $body.Handle); $script:hwnd = $hw; Set-Inside; [CmdForm]::FocusChild($hw); return
    }
    if ($script:cmdPid -eq 0) {
        $c = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($con.Id) AND Name='cmd.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $c) { return }
        $script:cmdPid = [uint32]$c.ProcessId
    }
    $hw = [CmdForm]::Style($script:cmdPid, $colours, 'Cascadia Mono', [int16](15 * $scale))
    if ($hw -eq [IntPtr]::Zero) { return }
    $style = [CmdForm]::GetWindowLong($hw, -16)
    $style = ($style -band (-bnot 0x00CF0000)) -bor 0x40000000          # no caption, frame or buttons; a child of the panel
    [void][CmdForm]::SetWindowLong($hw, -16, $style)
    [void][CmdForm]::SetParent($hw, $body.Handle)
    $script:hwnd = $hw
    Set-Inside
    [void][CmdForm]::ShowWindow($hw, 5)
}

# The flag also names the chat in this window (once its transcript is known), so a click on another chat's core can
# tell it is a different one.
$script:chatId = ''
function Set-Flag { $open = 'true'; if ($script:folded) { $open = 'false' }; try { [System.IO.File]::WriteAllText($flag, "window.CMDWIN = window.CMDWIN || {}; window.CMDWIN.$Who = { open: $open, chat: `"$($script:chatId)`", paired: $($script:paired.ToString().ToLower()), vault: $inVault, w: $([int]($script:w / $scale)), h: $([int]($script:h / $scale)), hid: $($script:folded.ToString().ToLower()) };") } catch { } }
$script:folded = [bool]$Quiet      # from the message box: minimized, its answers show in the Handoff panel
if ($Quiet) { $form.SetBounds(-30000, -30000, $form.Width, $form.Height) }
$AwaySeconds = 60; $script:away = Get-Date      # a window left alone this long minimizes itself; its chat runs on
# Folded, it is out of sight: the page's Live chat list says "hidden, click to show" beside its name, and a click there
# brings it back. The console is never
# really hidden (a hidden console came back broken): the window only waits far outside the screen, and on opening the
# console is nudged in size so it redraws everything.
# On the screen already, the window glides to its new place and size in about a fifth of a second ($follow does the steps).
$script:goal = $null
function Set-Place([int]$x, [int]$y, [int]$pw, [int]$ph) {
    $b = $form.Bounds; $script:goal = $null
    if ($b.X -lt -25000 -or -not $form.Visible -or ($b.X -eq $x -and $b.Y -eq $y -and $b.Width -eq $pw -and $b.Height -eq $ph)) { $form.SetBounds($x, $y, $pw, $ph); return }
    $script:goal = @($x, $y, $pw, $ph); $script:goFrom = @($b.X, $b.Y, $b.Width, $b.Height); $script:goClock = [System.Diagnostics.Stopwatch]::StartNew()
}
function Set-Fold([bool]$f, [bool]$quiet) {      # quiet: another window opened or closed, so the keyboard stays where it is
    $script:folded = $f; if ($f) { $script:goal = $null }
    $right = $screen.Right - [int](24 * $scale); $bottom = $screen.Bottom - [int](72 * $scale)
    if (-not $f) { $right -= $script:rightOf }        # the open windows to the right of this one
    if ($f) { $form.SetBounds(-30000, -30000, $w, $h) } else { Set-Place ($right - $w) ($bottom - $h) $w $h }
    Set-Flag
    if (-not $f -and $script:hwnd -ne [IntPtr]::Zero) {
        $bar = [CmdForm]::GetSystemMetrics(2)
        if (-not $web) { [void][CmdForm]::MoveWindow($script:hwnd, 0, 0, $body.Width + $bar - 1, $body.Height - 1, $true) }; Set-Inside
        if (-not $quiet) { [CmdForm]::FocusChild($script:hwnd) }
    }
}
# Alone or paired: the window's width, its heading and the console inside follow whether the other tool's window is open.
$script:paired = $false
function Set-Width([bool]$quiet) {
    $script:w = $(if ($script:paired) { $script:pairW } else { $fullW })
    $title.Width = $w - [int](60 * $scale) - $inset; $fold.Left = $w - [int](52 * $scale); $shut.Left = $w - [int](24 * $scale)
    $rule.Width = $w; $body.Width = $w - 2 * $rim; $body.Height = $h - $head - $gap - $rim; if ($own) { $form.Invalidate() }
    Set-Fold $script:folded $quiet
    if ($script:hwnd -ne [IntPtr]::Zero) { Set-Inside }
}
# Which other windows are open, from their status files, and how much room those to the right of this one take. A window
# started by older code does not say how wide it is: 390 when paired, or else 525. Sets the width and the room, and
# says whether anything changed.
$script:rightOf = 0; $script:layout = ''
function Test-Layout {
    $n = 1; $room = 0; $tabs = 0
    for ($i = 0; $i -lt $order.Count; $i++) {
        if ($i -eq $slot) { continue }
        $s = ''; try { $s = [System.IO.File]::ReadAllText((Join-Path $wall ('window-' + $order[$i] + '.js'))) } catch { }
        if ($s -match 'open:\s*false,' -and $s -notmatch 'hid:') { $tabs = [int](24 * $scale) }      # folded by older code: its tab at the right edge is left free
        if ($s -notmatch 'open:\s*true') { continue }
        $n++
        if ($i -lt $slot) { $ow = $(if ($s -match '\bw:\s*(\d+)') { [int]([int]$Matches[1] * $scale) } elseif ($s -match 'paired:\s*true') { [int](390 * $scale) } else { $fullW }); $room += $ow + $gapW }
    }
    $script:pairW = [Math]::Min([int](390 * $scale), [int](($screen.Width - [int](48 * $scale) - ($n - 1) * $gapW - $tabs) / $n)); $room += $tabs
    # the height the owner dragged on the page (winH in page-data.js, in the page's pixels)
    try { if ([System.IO.File]::ReadAllText((Join-Path $wall 'page-data.js')) -match '"winH":"(\d{3,4})"') { $script:h = [int]([Math]::Max(200, [Math]::Min([int]$Matches[1], $screen.Height / $scale - 300)) * $scale) } } catch { }
    $key = "$n $room $($script:pairW) $($script:h)"; $changed = $key -ne $script:layout
    $script:layout = $key; $script:rightOf = $room; $script:paired = $n -gt 1
    return $changed
}
$fold.add_Click({ Set-Fold (-not $script:folded) })
$shut.add_Click({ $form.Close() })
$body.add_Click({ if ($script:hwnd -ne [IntPtr]::Zero) { [CmdForm]::FocusChild($script:hwnd) } })
# Clicked back into after another window had the focus, the console gets the keyboard again by itself (before, the
# focus landed on the heading, so typing went nowhere until the window was closed and opened again).
$form.add_Activated({ if ($script:hwnd -ne [IntPtr]::Zero) { [CmdForm]::FocusChild($script:hwnd) } })

$script:tries = 0
# Tokens of the chat in this window, in its heading: how full its context is and how much it has written. Read from
# its own transcript (the new one in this folder's project, or the one carried on), a few seconds at a time, from where
# the last read stopped. The figures are what Claude Code logged; nothing else is read from the lines.
$baseText = $title.Text
$projDir = Join-Path $env:USERPROFILE ('.claude\projects\' + ($dir -replace '[^A-Za-z0-9]', '-'))
$script:tFile = $null; $script:tOff = [int64]0; $script:ctxTok = 0; $script:outByMsg = @{}; $script:tTick = 0
$startedAt = Get-Date
if ($resume) { $script:tFile = $file; $script:chatId = $Session }
function Short([int64]$n) { if ($n -ge 1000000) { return ('{0:0.0}M' -f ($n / 1e6)) }; if ($n -ge 1000) { return ('{0:0}k' -f ($n / 1e3)) }; return [string]$n }
function Update-Tokens {
    if (-not $script:tFile) {
        if ($Tool -eq 'codex') { $script:tFile = Get-ChildItem -Path $codexDir -Filter 'rollout-*.jsonl' -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.CreationTime -ge $startedAt.AddSeconds(-5) -and (Get-CodexCwd (Read-Part $_.FullName 8000 $false)) -eq $dir } | Sort-Object CreationTime | Select-Object -First 1 }      # Dots and Codex may start at the same moment: the one in this folder
        else { $script:tFile = Get-ChildItem -LiteralPath $projDir -Filter '*.jsonl' -ErrorAction SilentlyContinue | Where-Object { $_.CreationTime -ge $startedAt.AddSeconds(-5) } | Sort-Object CreationTime | Select-Object -First 1 }
        if (-not $script:tFile) { return }
        $m = [regex]::Match($script:tFile.BaseName, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'); if ($m.Success) { $script:chatId = $m.Value; Set-Flag }
    }
    try {
        $fs = [System.IO.File]::Open($script:tFile.FullName, 'Open', 'Read', 'ReadWrite')
        if ($fs.Length -le $script:tOff) { $fs.Close(); return }
        [void]$fs.Seek($script:tOff, 'Begin'); $n = [int]($fs.Length - $script:tOff); $buf = New-Object byte[] $n; $got = $fs.Read($buf, 0, $n); $fs.Close()
        $last = [Array]::LastIndexOf($buf, [byte]10, $got - 1); if ($last -lt 0) { return }
        $script:tOff += $last + 1
        foreach ($l in [System.Text.Encoding]::UTF8.GetString($buf, 0, $last).Split("`n")) {
            if (-not $l.Contains('"usage"')) { continue }
            if ($Tool -eq 'codex' -and -not $l.Contains('"token_usage_record"')) { continue }     # Codex: one record per reply; its running totals are skipped
            $u = [regex]::Match($l, '"usage":\{[^}]*\}'); if (-not $u.Success) { continue }
            $c = 0; foreach ($k in 'input_tokens', 'cache_read_input_tokens', 'cache_creation_input_tokens') { $v = [regex]::Match($u.Value, '"' + $k + '":(\d+)'); if ($v.Success) { $c += [int64]$v.Groups[1].Value } }
            $script:ctxTok = $c
            $o = [regex]::Match($u.Value, '"output_tokens":(\d+)'); $id = [regex]::Match($l, $(if ($Tool -eq 'codex') { '"response_id":"([^"]+)"' } else { '"id":"(msg_[^"]+)"' }))
            if ($o.Success) { $key = $(if ($id.Success) { $id.Groups[1].Value } else { [string]$script:outByMsg.Count }); $script:outByMsg[$key] = [int64]$o.Groups[1].Value }
        }
        $out = [int64]0; foreach ($v in $script:outByMsg.Values) { $out += $v }
        $title.Text = $baseText + $dot + 'CONTEXT ' + (Short $script:ctxTok) + $dot + 'WRITTEN ' + (Short $out)
    } catch { }
}
$script:back = $false
$timer = New-Object System.Windows.Forms.Timer; $timer.Interval = 300
$timer.add_Tick({
    if ($con.HasExited) { $form.Close(); return }
    if ($script:hwnd -eq [IntPtr]::Zero) { $script:tries++; if ($script:tries -gt 60) { $form.Close(); return }; Find-Console; return }
    $script:tTick++; if (-not $web -and -not $ask -and $script:tTick % 10 -eq 0) { Update-Tokens }
    if ($web) { if (-not [CmdForm]::IsWindow($script:hwnd)) { $form.Close(); return }      # the page closed itself
        # a pixel either way is only rounding
        if ($script:tTick % 3 -eq 0 -and -not $script:folded) { $a = [CmdForm]::Around($script:hwnd); if ($a) { $d = 0; for ($i = 0; $i -lt 4; $i++) { $d = [Math]::Max($d, [Math]::Abs($a[$i] - $script:around[$i])) }; if ($d -gt 2) { Set-Inside } } } }
    if ($script:tTick % 2 -eq 0) { if (Test-Layout) { Set-Width $true } }
    if ($closeEvt.WaitOne(0)) { $form.Close(); return }      # the other tool's window is taking this place
    if ($evt.WaitOne(0)) { Set-Fold $false; [void][CmdForm]::SetForegroundWindow($form.Handle); [CmdForm]::FocusChild($script:hwnd); return }
    # behind every other window as soon as it is not the one in use (the console counts as part of it): once each time,
    # because windows that keep pushing each other to the back swap places all the time, seen as blinking; while it is in
    # use, the keyboard goes to the console whenever it has landed on the heading instead
    $fg = [CmdForm]::GetForegroundWindow(); $mine = ($fg -eq $form.Handle) -or ($fg -eq $script:hwnd) -or ([CmdForm]::GetAncestor($fg, 2) -eq $form.Handle)
    if ($mine) { $script:back = $false }
    if ($mine -or $script:folded -or $form.Bounds.Contains([System.Windows.Forms.Cursor]::Position)) { $script:away = Get-Date }
    elseif (((Get-Date) - $script:away).TotalSeconds -ge $AwaySeconds) { Set-Fold $true $true; return }
    if (-not $mine) { if (-not $script:back) { $script:back = $true; [void][CmdForm]::SetWindowPos($form.Handle, [IntPtr]1, 0, 0, 0, 0, 0x0013) } }
    elseif (-not $script:folded) { $f = [CmdForm]::GetFocus(); if ($f -ne [IntPtr]::Zero -and $f -ne $script:hwnd -and (-not $web -or $f -eq $form.Handle -or $f -eq $body.Handle)) { [CmdForm]::FocusChild($script:hwnd) } }
})
# The height dragged on the page is followed at once, while the mouse still moves: looking only at the file's time costs
# next to nothing. The frame follows every step; the console inside is fitted once the height has been still for a moment,
# because it redraws all its text each time.
$pageFile = Join-Path $wall 'page-data.js'; $script:pageAt = [DateTime]::MinValue; $script:stepAt = Get-Date; $script:refit = $false
$follow = New-Object System.Windows.Forms.Timer; $follow.Interval = 15
$follow.add_Tick({
    if ($script:folded -or $script:hwnd -eq [IntPtr]::Zero) { return }
    if ($script:goal) {
        $u = [Math]::Min(1.0, $script:goClock.ElapsedMilliseconds / 200.0); $e = 1 - [Math]::Pow(1 - $u, 3); $g = $script:goal; $s = $script:goFrom
        # the edges are rounded, not the sizes, so that the right and lower edge stand still when they should
        $x = [int]($s[0] + ($g[0] - $s[0]) * $e); $y = [int]($s[1] + ($g[1] - $s[1]) * $e)
        $r = [int]($s[0] + $s[2] + ($g[0] + $g[2] - $s[0] - $s[2]) * $e); $b = [int]($s[1] + $s[3] + ($g[1] + $g[3] - $s[1] - $s[3]) * $e)
        if ($u -ge 1) { $script:goal = $null }
        $form.SetBounds($x, $y, $r - $x, $b - $y); if ($own) { $form.Invalidate() }; $form.Update()
    }
    $at = [System.IO.File]::GetLastWriteTimeUtc($pageFile)
    if ($at -ne $script:pageAt) {
        try { $fs = [System.IO.File]::Open($pageFile, 'Open', 'Read', 'ReadWrite'); try { $txt = (New-Object System.IO.StreamReader $fs).ReadToEnd() } finally { $fs.Close() } } catch { return }
        if ($txt -notmatch '"winH":"(\d{3,4})"') { return }      # caught half written: the next look has it
        $script:pageAt = $at; $new = [int]([Math]::Max(200, [Math]::Min([int]$Matches[1], $screen.Height / $scale - 300)) * $scale)
        if ($new -eq $script:h) { return }
        $far = [Math]::Abs($new - $script:h) -gt 60 * $scale; $script:h = $new; $script:layout = $script:layout -replace '\d+$', $new
        $left = $form.Left; $wide = $form.Width; if ($script:goal) { $left = $script:goal[0]; $wide = $script:goal[2] }; $top = $screen.Bottom - [int](72 * $scale) - $new
        if ($far) { Set-Place $left $top $wide $new } else { $script:goal = $null; $form.SetBounds($left, $top, $wide, $new) }      # a leap glides, a drag follows exactly
        $body.Height = $new - $head - $gap - $rim; if ($own) { $form.Invalidate() }
        $form.Update(); $script:stepAt = $script:away = Get-Date; $script:refit = $true
    }
    elseif ($script:refit -and ((Get-Date) - $script:stepAt).TotalMilliseconds -ge 120) { $script:refit = $false; Set-Inside; Set-Flag }
})
$form.add_Shown({ $follow.Start(); if (Test-Layout) { Set-Width }; if ($Quiet) { Set-Fold $true $true }; Set-Flag; $timer.Start(); if (-not $Quiet) { [void][CmdForm]::SetForegroundWindow($form.Handle) } })
# A web page's browser is asked to close and given a moment out of sight, so that it keeps its sign-in; only then is the
# host gone. Asked for again meanwhile, the window starts anew once the browser has ended.
$script:again = $false
if ($web) { $form.add_FormClosing({
    $timer.Stop(); $follow.Stop(); $form.Hide(); try { [System.IO.File]::WriteAllText($flag, "window.CMDWIN = window.CMDWIN || {}; window.CMDWIN.$Who = { open: false };") } catch { }
    if ($script:hwnd -ne [IntPtr]::Zero -and -not $con.HasExited) {
        [void][CmdForm]::PostMessage($script:hwnd, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
        for ($i = 0; $i -lt 50 -and -not $con.HasExited; $i++) { [System.Windows.Forms.Application]::DoEvents(); if ($evt.WaitOne(0)) { $script:again = $true }; Start-Sleep -Milliseconds 100 }
    }
}) }
try { [System.Windows.Forms.Application]::Run($form) }
finally {
    try { [System.IO.File]::WriteAllText($flag, "window.CMDWIN = window.CMDWIN || {}; window.CMDWIN.$Who = { open: false };") } catch { }
    if (-not $con.HasExited) { try { & taskkill.exe /PID $con.Id /T /F | Out-Null } catch { } }
    if ($web -and $evt.WaitOne(0)) { $script:again = $true }
    $evt.Close(); $closeEvt.Close()
    if ($script:again) { Start-Process -FilePath "$PSHOME\powershell.exe" -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$($MyInvocation.MyCommand.Path)`"", '-Tool', $Who }
}
