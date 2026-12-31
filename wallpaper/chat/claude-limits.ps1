# Keeps how much of the Claude plan's 5-hour and weekly limits is used, for the wallpaper's token panel. Claude Code runs
# this as its "status line" command after each reply (statusLine in ~\.claude\settings.json) and hands it a small JSON
# text. Only the two percentages and their reset times are kept, in claude-limits-data.js beside the page; nothing else
# is stored, nothing is sent, and it prints nothing, so no status line shows.
try {
    $in = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), [System.Text.Encoding]::UTF8)
    $o = $in.ReadToEnd() | ConvertFrom-Json
    $file = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'claude-limits-data.js'
    $old = $null; try { $t = [System.IO.File]::ReadAllText($file); $old = $t.Substring($t.IndexOf('{')).TrimEnd(';') | ConvertFrom-Json } catch { }
    $new = @{}
    foreach ($p in @(@('h5', 'five_hour'), @('wk', 'seven_day'))) {
        $k = $p[0]; $w = $o.rate_limits.($p[1]); $was = $old.$k
        if ($w -and $null -ne $w.used_percentage -and $w.resets_at) {
            $u = [Math]::Round([double]$w.used_percentage, 1); $r = [int64]$w.resets_at
            # several chats can be open, and an idle one still knows an older figure: within one window use only goes up
            if ($was -and $was.r -gt $r + 120) { $u = $was.u; $r = $was.r } elseif ($was -and [Math]::Abs($was.r - $r) -le 120 -and $was.u -gt $u) { $u = $was.u }
            $new[$k] = @{ u = $u; r = $r }
        } elseif ($was) { $new[$k] = @{ u = $was.u; r = $was.r } }
    }
    if ($o.rate_limits -and $new.Count) { [System.IO.File]::WriteAllText($file, 'window.CLAUDELIMITS = ' + ($new | ConvertTo-Json -Compress) + ';') }
} catch { }
exit 0
