# The wallpaper's "Message all the AIs": a small box in which the owner types one message for every assistant. Lively
# passes no keys on to the wallpaper, so the page asks wheel-helper.ps1, which starts this, and the box opens over the line
# that was clicked. The message goes as one line, "- <time> Owner to All: ...", to the end of Handoff/Messages.md in every
# vault (this one and those in vaults.json), where the assistants read it. It writes nothing else and sends nothing anywhere.
param([int]$X = -1, [int]$Y = -1, [int]$W = 0,      # where the clicked line is, in thousandths of the screen
      [string]$Text = '', [string[]]$To = @(), [string]$Shot = '')   # for testing: no box; other folders; a picture of the box
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding $false

function Get-Files {
    $dirs = @($To)
    if (-not $dirs.Count) {
        $dirs = @(Split-Path -Parent $here); $vf = Join-Path $here 'vaults.json'
        if (Test-Path -LiteralPath $vf) { try { $dirs += @(Get-Content -LiteralPath $vf -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { [string]$_.path }) } catch { } }
    }
    @($dirs | Where-Object { $_ } | ForEach-Object { Join-Path $_ 'Handoff\Messages.md' } | Where-Object { Test-Path -LiteralPath $_ })
}
# One line at the end of the note. Others write there too, so a file that is busy is tried again for a while.
function Add-Line([string]$path, [string]$line) {
    for ($i = 0; $i -lt 20; $i++) {
        try {
            $fs = New-Object System.IO.FileStream($path, 'Open', 'ReadWrite', 'Read')
            try {
                $nl = ''; if ($fs.Length) { [void]$fs.Seek(-1, 'End'); if ($fs.ReadByte() -ne 10) { $nl = "`n" } }
                [void]$fs.Seek(0, 'End'); $b = $utf8.GetBytes($nl + $line + "`n"); $fs.Write($b, 0, $b.Length)
            } finally { $fs.Dispose() }
            return $true
        } catch { Start-Sleep -Milliseconds 100 }
    }
    return $false
}
function Send([string]$t) {
    $t = ($t -replace '\s+', ' ').Trim(); if (-not $t) { return $null }
    $line = '- ' + (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) + ' Owner to All: ' + $t
    $files = @(Get-Files); $ok = 0; foreach ($f in $files) { if (Add-Line $f $line) { $ok++ } }
    return @($ok, $files.Count)
}
if ($Text) { $r = Send $Text; "written to $($r[0]) of $($r[1])"; exit 0 }

$created = $false; $mutex = New-Object System.Threading.Mutex($true, 'Local\VaultWallpaperMessage', [ref]$created)
if (-not $created -and -not $Shot) { exit 0 }      # the box is already open
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Front {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  // The box was asked for by a click on the desktop, not by this program, so Windows would leave the keyboard where it was.
  public static void Take(IntPtr h) {
    uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
    bool a = other != 0 && other != me && AttachThreadInput(me, other, true);
    SetForegroundWindow(h); if (a) AttachThreadInput(me, other, false);
  }
}
'@
[void][Front]::SetProcessDPIAware()
$g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $k = $g.DpiX / 96; $g.Dispose()
function P([double]$v) { [int][Math]::Round($v * $k) }
$bg = [System.Drawing.Color]::FromArgb(16, 18, 22); $in = [System.Drawing.Color]::FromArgb(11, 12, 15); $fg = [System.Drawing.Color]::FromArgb(213, 216, 221); $dim = [System.Drawing.Color]::FromArgb(125, 131, 140)
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$wide = P 440; if ($W -gt 0) { $wide = [Math]::Max((P 360), [int]($scr.Width * $W / 1000)) }
$f = New-Object System.Windows.Forms.Form
$f.Text = 'Message all the AIs'; $f.FormBorderStyle = 'None'; $f.AutoScaleMode = 'None'; $f.BackColor = $bg; $f.ForeColor = $fg; $f.TopMost = $true; $f.ShowInTaskbar = $false; $f.KeyPreview = $true
$f.Font = New-Object System.Drawing.Font('Segoe UI', 10); $f.ClientSize = New-Object System.Drawing.Size($wide, (P 132)); $f.StartPosition = 'Manual'
$left = $scr.Left + ($scr.Width - $wide) / 2; $top = $scr.Top + $scr.Height / 3
if ($X -ge 0 -and $Y -ge 0) { $left = $scr.Left + $scr.Width * $X / 1000; $top = $scr.Top + $scr.Height * $Y / 1000 }
$f.Location = New-Object System.Drawing.Point([int][Math]::Max($scr.Left, [Math]::Min($left, $scr.Right - $wide)), [int][Math]::Max($scr.Top, [Math]::Min($top, $scr.Bottom - $f.Height)))
$f.add_Paint({ param($s, $e) $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(58, 61, 69)); $e.Graphics.DrawRectangle($pen, 0, 0, $f.ClientSize.Width - 1, $f.ClientSize.Height - 1); $pen.Dispose() })
$t = New-Object System.Windows.Forms.TextBox
$t.Multiline = $true; $t.BorderStyle = 'None'; $t.BackColor = $in; $t.ForeColor = $fg; $t.MaxLength = 1500; $t.SetBounds((P 12), (P 12), ($wide - (P 24)), (P 72)); $f.Controls.Add($t)
$l = New-Object System.Windows.Forms.Label; $l.Text = 'Goes to every AI. Enter sends, Esc closes.'; $l.ForeColor = $dim; $l.Font = New-Object System.Drawing.Font('Segoe UI', 8.5); $l.TextAlign = 'MiddleLeft'; $l.SetBounds((P 10), (P 94), ($wide - (P 200)), (P 28)); $f.Controls.Add($l)
function B([string]$s, [int]$right, $col) { $b = New-Object System.Windows.Forms.Button; $b.Text = $s; $b.FlatStyle = 'Flat'; $b.ForeColor = $col; $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(58, 61, 69); $b.SetBounds(($wide - (P $right)), (P 94), (P 80), (P 28)); $f.Controls.Add($b); return $b }
$send = B 'Send' 180 $fg; $no = B 'Close' 92 $dim
$timer = New-Object System.Windows.Forms.Timer; $timer.Interval = 1400; $timer.add_Tick({ $timer.Stop(); $f.Close() })
$go = {
    if (-not $t.Text.Trim() -or -not $t.Enabled) { return }
    $r = Send $t.Text
    if ($r[1] -gt 0 -and $r[0] -eq $r[1]) { $t.Enabled = $false; $send.Enabled = $false; $l.ForeColor = [System.Drawing.Color]::FromArgb(111, 211, 176); $l.Text = 'Sent.'; $timer.Start() }
    elseif ($r[0] -gt 0) { $t.Enabled = $false; $send.Enabled = $false; $l.ForeColor = [System.Drawing.Color]::FromArgb(232, 194, 106); $l.Text = "Sent, but $($r[1] - $r[0]) of $($r[1]) vaults were busy." }
    else { $l.ForeColor = [System.Drawing.Color]::FromArgb(232, 194, 106); $l.Text = 'Not sent: the notes could not be written.' }
}
$send.add_Click($go); $no.add_Click({ $f.Close() })
$f.add_KeyDown({ param($s, $e)
    if ($e.KeyCode -eq 'Escape') { $e.SuppressKeyPress = $true; $f.Close() }
    elseif ($e.KeyCode -eq 'Return' -and -not $e.Shift -and -not $no.Focused) { $e.SuppressKeyPress = $true; & $go }
})
if ($Shot) { $f.CreateControl(); $t.Text = 'Test text'; $bmp = New-Object System.Drawing.Bitmap($f.Width, $f.Height); $f.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $f.Width, $f.Height))); $bmp.Save($Shot); "$($f.Bounds)"; exit 0 }
$f.add_Shown({ [Front]::Take($f.Handle); $f.Activate(); [void]$t.Focus() })
try { [void]$f.ShowDialog() } finally { $mutex.ReleaseMutex() }
