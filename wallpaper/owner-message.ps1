# The wallpaper's speech bubble under the Handoff panel, for one message to every assistant. Lively passes no keys on to the
# wallpaper, so the page asks wheel-helper.ps1, which starts this: a text field without a frame, laid exactly inside the
# bubble the page draws, so that it looks like typing in the bubble itself. Enter sends; Esc or a click
# elsewhere puts it away and keeps the words as a draft. The message goes as one line, "- <time> Owner to All: ...", to the end of Handoff/Messages.md
# in every vault (this one and those in vaults.json), where the assistants read it. message-data.js tells the page whether
# the field is there.
# An @ names who it is for: "@claude ...", "@codex ...", "@dots ...", several of them, or @all, which is
# also what no @ means. Each of these three then gets it as a chat in a command window of its own (chat\ask.py, opened by
# chat\cmd-host.ps1), in the vault the wallpaper shows. "@claude /new ..." starts that chat afresh, "@claude /stop" ends its
# work. Duet and Annex work online: for them the line in the note is all this PC can do. Only what is typed here opens a
# chat as the owner, never a line in a note, because every assistant can write there (a line can only wake, with limits and
# marked as not the owner's: ask.py --wake). A message to one of them goes to this vault's note only.
# An answer to a question goes to the chat of the assistant that signed it, whichever of its chats wrote the line (owner,
# 2026-12-31: answers must reach the AI); ask.py sorts out the rest. Duet and Annex find the line in the note.
# The tab picked in the Handoff panel (handTab in page-data.js) says who gets it: an assistant's own tab
# sends to that one, every other tab to everybody. A message to everybody names one lead, who does any work it asks for, so
# that they do not all do it: the one named with an @, else Claude, or Codex if Claude is out of usage, then Dots. The
# line in the notes ends with "[lead: Claude]" for the assistants this script cannot open.
# A picture can be pasted into the field. It stands in the words as "[picture 1]", with a small view of it
# above them; taking the mark out, or a click on the view, takes the picture out. On sending it becomes one file in
# _outputs\Pasted pictures of the vault the message belongs to (a project's: in the app's own folder on this PC), and the message carries only where that file is, so that every
# assistant looks at the same one.
param([int]$X = 4000, [int]$Y = 4000, [int]$W = 900, [int]$H = 140, [int]$Light = 0,   # the inside of the bubble, in ten-thousandths of the screen
      [string]$Q = '',   # the mark of a "needs you" line: what is typed is the answer to it, and goes only to who asked
      [switch]$Project,  # "Add project", Message: the field starts with the request, and the owner adds which one
      [string]$Tab = '',  # the tab that was open when the box was clicked; "chat" and the like: to everybody
      [string]$Text = '', [string[]]$To = @())   # for testing: write this without a field; other folders
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path

# "Explain" at an idea of the Suggestions panel: Foreman answers in the panel itself, on this PC only (foreman_reply.py).
if ($Tab -match '^fx') {
    if ($Tab -cmatch '^fx[a-p]{10}$' -and !$Text -and !$Q -and !$Project -and !$To.Count) {
        $box = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\ask'; [void][System.IO.Directory]::CreateDirectory($box); $jobFile = Join-Path $box 'foreman.json'
        [System.IO.File]::WriteAllText($jobFile, (@{ id = [guid]::NewGuid().ToString('N'); private = $true; explain = $true; text = 'Explain this idea.'; about = $Tab } | ConvertTo-Json -Compress), (New-Object System.Text.UTF8Encoding $false))
        $chatPython = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\pythonw.exe'
        if (!(Test-Path -LiteralPath $chatPython)) { $chatPython = (Get-Command pythonw.exe -CommandType Application).Source }
        Start-Process -FilePath $chatPython -WindowStyle Hidden -ArgumentList "-I -B ""$(Join-Path $here 'foreman_reply.py')"" ""$jobFile"""
    }
    exit
}
$utf8 = New-Object System.Text.UTF8Encoding $false

function Get-Files([switch]$Every) {
    $dirs = @($To)
    if (-not $dirs.Count) {
        $dirs = @(Split-Path -Parent $here); $vf = Join-Path $here 'vaults.json'
        if (Test-Path -LiteralPath $vf) { try { $dirs += @(Get-Content -LiteralPath $vf -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $Every -or $_.kind -ne 'project' } | ForEach-Object { [string]$_.path }) } catch { } }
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
# The page names a question only by its time and a number made from its letters; the words come from the note itself.
function Get-Mark([string]$when, [string]$s) { $h = [int64]0; foreach ($c in ($s -creplace '[^A-Za-z0-9]', '').ToCharArray()) { $h = ($h * 31 + [int]$c) % 1000000007 }; return ($when -replace '\D', '') + 'h' + $h }
$script:asks = $null
if ($Q -and $Tab -ne 'foreman' -and $Tab -ne 'channel') {
    $in = @()
    foreach ($m in (Get-Files -Every)) {
        $p = Join-Path (Split-Path -Parent $m) 'In plain words.md'; if (-not (Test-Path -LiteralPath $p)) { continue }
        foreach ($l in [System.IO.File]::ReadAllLines($p, $utf8)) {
            $hit = [regex]::Match($l, '^- (\d{4}-\d\d-\d\d \d\d:\d\d) ([^:,]{1,40}), needs you: ?(.+?)\s*$', 'IgnoreCase')
            if ($hit.Success -and (Get-Mark $hit.Groups[1].Value ($hit.Groups[2].Value + $hit.Groups[3].Value)) -eq $Q) { $in += $m; $script:asks = @($hit.Groups[2].Value.Trim(), $hit.Groups[3].Value, $l, $p) }
        }
    }
    if (-not $script:asks) { exit 1 }      # answered or taken back meanwhile
    $common = @(Get-Files); $script:askFiles = @($(if (@($in | Where-Object { $common -contains $_ }).Count) { $common[0] })) + $in | Where-Object { $_ } | Select-Object -Unique      # this vault's note and the one the question stands in; a project's only there
}
# ---- who it is for
# Foreman alone: what is
# typed goes to foreman_reply.py on this PC and nowhere else. -Q is then no question but what was clicked: a kind and a number.
$private = $Tab -eq 'foreman'; $script:about = ''; if ($private) { $script:about = $Q; $Q = ''; $script:asks = $null }
$askRoot = $(if ($env:VAULT_ASK_DIR) { $env:VAULT_ASK_DIR } else { Join-Path $env:LOCALAPPDATA 'VaultWallpaper\ask' })
$people = @{ claude = 'Claude'; codex = 'Codex'; chatgpt = 'Codex'; dots = 'Dots'; duet = 'Duet'; annex = 'Annex'; all = 'All'; everyone = 'All' }
$chats = 'Claude', 'Codex', 'Dots'
function Split-Message([string]$t) {      # -> to: names, text, bad: a name nobody has
    $to = @(); $bad = ''; $rest = $t
    while ($rest -match '^@([A-Za-z]+)[,:]?(\s+(and|&)(?=\s+@))?(\s+|$)') { $n = $Matches[1].ToLower(); $rest = $rest.Substring($Matches[0].Length); if ($people[$n]) { $to += $people[$n] } else { $bad = $n; break } }
    if (-not $bad) { foreach ($m in [regex]::Matches($rest, '(?<!\S)@([A-Za-z]+)\b')) { $n = $people[$m.Groups[1].Value.ToLower()]; if ($n) { $to += $n } } }
    $named = @($to | Where-Object { $_ -ne 'All' } | Select-Object -Unique); $to = @('All')
    if ($script:only) {
        $to = @($script:only); if ($t -match '^@' -and $named.Count) { $to = $named }
        # "everyone get to work", typed in one assistant's tab, is for everybody all the same; that one leads
        elseif ($t -match "^\W*((hey|hi|yo|ok|okay)\W+)?(everyone|everybody)\b|\b(you guys|all of you|you all|y'?all|all (the |you )?ais?)\b") { $to = @('All'); $named = @($script:only) }
    }
    return @{ to = $to; named = $named; text = $rest.Trim(); bad = $bad }
}
# The vault the page shows: its number in vaults.json (0 = this one) and its folder; all: every vault with its name and the
# words that point to it ("words" in settings.json for this vault, in vaults.json for the others)
function Get-Shown {
    $n = 0; try { if ((Get-Content -LiteralPath (Join-Path $here 'page-data.js') -Raw) -match '"vault":"(\d+)"') { $n = [int]$Matches[1] } } catch { }
    $v = @(Split-Path -Parent $here); try { $v += @(Get-Content -LiteralPath (Join-Path $here 'vaults.json') -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object { [string]$_.path }) } catch { }
    if ($n -ge $v.Count) { $n = 0 }
    $all = @(@{ n = 0; path = $v[0]; name = (Split-Path -Leaf $v[0]); kind = ''; words = @() }); try { $all[0].words = @((Get-Content -LiteralPath (Join-Path $here 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).words) } catch { }
    try { foreach ($x in @(Get-Content -LiteralPath (Join-Path $here 'vaults.json') -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ })) { $all += @{ n = $all.Count; path = [string]$x.path; name = [string]$x.name; kind = [string]$x.kind; words = @($x.words) } } } catch { }
    $dots = @($v | Where-Object { (Split-Path -Leaf $_) -eq 'Dots' })[0]
    return @{ n = $n; path = $v[$n]; dots = $dots; all = $all }
}
# Which vault a message belongs to, so that the chat works there and not in whichever vault happens to be shown:
# 1. "#name" in it (the start of a vault's name is enough; it is taken out); 2. the vault whose name or words stand in it
# most often; 3. the vault of the message before, for 6 hours, unless another one is shown since; 4. the vault shown.
function Get-Route([string]$t, [switch]$Keep) {
    $at = Get-Shown; $rf = Join-Path $askRoot 'route.json'; $hit = $null; $sure = $true
    foreach ($m in [regex]::Matches($t, '(?<!\S)#([A-Za-z][\w-]*)')) {
        $w = $m.Groups[1].Value.ToLower(); $hit = @($at.all | Where-Object { ($_.name -replace '\s', '').ToLower().StartsWith($w) } | Sort-Object { $_.name.Length })[0]
        if ($hit) { $t = ($t.Remove($m.Index, $m.Length) -replace '\s+', ' ').Trim(); break }
    }
    if (-not $hit -and $script:channel) {      # Foreman's own folder has no notes of the kind: work on it belongs to the wallpaper
        $hit = $script:channel; if ($hit.name -eq 'Foreman' -and -not (Test-Path -LiteralPath (Join-Path $hit.path 'Handoff\Messages.md'))) { $w = @($at.all | Where-Object { $_.name -eq 'Wallpaper' })[0]; if ($w) { $hit = $w } }
    }
    $last = $null; try { $last = [System.IO.File]::ReadAllText($rf, $utf8) | ConvertFrom-Json } catch { }
    $was = $(if ($last -and $last.shown -eq $at.n -and ([DateTime]::UtcNow - [DateTime]::new([long]$last.at)).TotalHours -lt 6) { @($at.all | Where-Object { $_.path -eq $last.path })[0] })
    if (-not $hit) {
        $n = @($at.all | ForEach-Object { $v = $_; $c = 0; foreach ($w in (@($v.name) + @($v.words) | Where-Object { $_ } | Select-Object -Unique)) { $c += [regex]::Matches($t, '(?<!\w)' + [regex]::Escape($w) + '(?:s|es)?(?!\w)', 'IgnoreCase').Count }; @{ v = $v; c = $c } })
        $top = ($n | ForEach-Object { $_.c } | Measure-Object -Maximum).Maximum
        if ($top -gt 0) { $best = @($n | Where-Object { $_.c -eq $top } | ForEach-Object { $_.v }); $hit = $(if ($was -and @($best | Where-Object { $_.path -eq $was.path }).Count) { $was } else { $best[0] }) }
    }
    if (-not $hit) { $sure = $false; $hit = $(if ($was) { $was } else { $at.all[$at.n] }) }
    if (-not $Keep) { try { [void][System.IO.Directory]::CreateDirectory($askRoot); [System.IO.File]::WriteAllText($rf, (@{ path = $hit.path; shown = $at.n; at = [DateTime]::UtcNow.Ticks } | ConvertTo-Json -Compress), $utf8) } catch { } }
    return @{ n = $hit.n; path = $hit.path; name = $hit.name; kind = $hit.kind; sure = $sure; text = $t; dots = $at.dots }
}
# Who is out of usage (usage-data.js). Dots runs on Codex, so it shares Codex's limit.
function Test-Out([string]$name) {
    try { $u = [System.IO.File]::ReadAllText((Join-Path $here 'usage-data.js'), $utf8) } catch { return $false }
    return $u -match ('"name":\s*"' + $(if ($name -eq 'Claude') { 'Claude( Code)?' } elseif ($name -eq 'Dots') { '(Codex|Dots)' } else { $name }) + '"')
}
function Get-Group($named) {      # who gets a message to everybody, the lead first
    $can = @($chats | Where-Object { -not (Test-Out $_) }); if (-not $can.Count) { $can = @($chats) }
    # Claude first, Codex as needed: $chats stands in that order, so the first who is not out of usage leads,
    # and ask.py hands the message to the next one if the lead cannot finish. A name in the message still goes before that.
    $lead = @(@($named | Where-Object { $can -contains $_ }) + $can)[0]
    return @(@($lead) + @($can | Where-Object { $_ -ne $lead }))
}
# A channel of the Suggestions panel: the small chat, but always about that vault or project. -Q names it.
$script:channel = $null
if ($Tab -eq 'channel') {
    $script:channel = @((Get-Shown).all | Where-Object { (Get-Mark '000000000003' $_.name) -eq $Q })[0]; if (-not $script:channel) { exit 1 }
    $script:about = $Q; $Q = ''; $Tab = 'quick'
}
$script:only = $null; if ($Tab -eq 'quick') { $script:only = 'All' } elseif ($Tab) { $script:only = $people[$Tab.ToLower()] } else { try { if ((Get-Content -LiteralPath (Join-Path $here 'page-data.js') -Raw) -match '"handTab":"([a-z]+)"') { $script:only = $people[$Matches[1]] } } catch { } }
function Open-Ask([string]$name, [hashtable]$item) {      # into that chat's inbox, and its window to the front
    $id = $name.ToLower(); $in = Join-Path $askRoot "$id\in"; [void][System.IO.Directory]::CreateDirectory($in); $at = $script:route; if (-not $at) { $at = Get-Shown }
    $item.dir = $(if ($id -eq 'dots' -and $at.dots -and -not $at.sure) { $at.dots } else { $at.path })
    $f = Join-Path $in ('{0:D20}' -f [DateTime]::UtcNow.Ticks)
    [System.IO.File]::WriteAllText("$f.tmp", ($item | ConvertTo-Json -Compress), $utf8); [System.IO.File]::Move("$f.tmp", "$f.json")
    if ($env:VAULT_ASK_DIR) { return }      # testing: no window
    Start-Process -FilePath "$PSHOME\powershell.exe" -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$(Join-Path $here 'chat\cmd-host.ps1')`"", '-Tool', "ask$id", '-Quiet', '-VaultIndex', $at.n
}
# The small chat above the controls goes to Foreman first, who passes it on unchanged: to the ones it
# speaks to, to everybody, or to the one who leads. Fixed rules, no model: a name that is only mentioned is nobody's order.
function Get-Passed([string]$t) {      # -> to: names ('Foreman': he answers himself), lead: the leading chat gets it as well
    $n = '(?:@?(?:claude|codex|chatgpt|dots|duet|annex|everyone|everybody|all of them|them all|all of you|you all|y''?all|all (?:the )?ai''?s))'; $ns = "(?:both )?$n(?:(?:\s*,\s*(?:and |& )?|\s+(?:and|&|or|plus)\s+)$n)*"
    $hey = '(?:(?:hey|hi|yo|ok|okay|so|and|then|also|now|please|pls)\W+)*'
    $s = $t.Trim(); $mine = $false
    $f = [regex]::Match($s, "^${hey}foreman\s*(?:[,:!.-]+\s*|(?=(?:can|could|will|would|do|did|does|are|is|what|who|why|how|when|where|please|tell|ask)\b))", 'IgnoreCase')
    if ($f.Success) { $mine = $true; $s = $s.Substring($f.Length) }
    $ask = '(?:(?:can|could|will|would) you\s+|i (?:want|need) you to\s+|go\s+)?(?:please\s+)?'
    $order = "(?:tell|ask|have|get|let|ping|message|notify|remind)\s+(?<who>$ns)\b(?!\s+(?:be|have|show|appear|glow)\b)"
    $do = '(?:(?:can|could|will|would|should) you|should|work|play|call|please|pls|you|fix|make|add|check|look|test|review|finish|stop|continue|start|go|do|take|help|change|move|remove|read|write|build|try|keep|get|what|how|why|when|where|who|are you|did you|do you|is (?:it|this|that|the))\b'
    $who = @(); $first = $false; $o = 'IgnoreCase'
    foreach ($p in "^$hey$ask$order", "^$hey(?<who>$ns)\s*[,:](?!\s*(?:(?:and|&|or|plus)\s+)?$n\b)", "^$hey(?<who>$ns)\s+$do") { $m = [regex]::Match($s, $p, $o); if ($m.Success) { $who += $m.Groups['who'].Value; $first = $true } }
    foreach ($p in "(?<=[.!?;]\s+|\band )(?:then |also )?$ask$order", "(?:^$hey|(?<=[.!?;]\s+))$ask(?:send|pass|give|forward|relay|hand)\s+(?:this|it|that)\s+(?:on |over |along )?to\s+(?<who>$ns)\b", "(?<!\b$n\s*),\s*(?<who>$n(?:\s+(?:and|&|or|plus)\s+$n)*)\W*$") { foreach ($m in [regex]::Matches($s, $p, $o)) { $who += $m.Groups['who'].Value; if ($p -match 'relay' -or $p.StartsWith('(?<!')) { $first = $true } } }
    if ([regex]::IsMatch($s, "\b(?:you guys|all of you|you all|y'?all)\b", $o)) { $who += 'everyone'; $first = $true }
    $to = @(); foreach ($w in $who) { if ($w -match 'every|\ball\b|y.?all') { $to += 'All' }; foreach ($m in [regex]::Matches($w, 'claude|codex|chatgpt|dots|duet|annex', $o)) { $to += $people[$m.Value.ToLower()] } }
    $to = @($to | Where-Object { $_ } | Select-Object -Unique)
    if ($to -contains 'All') { return @{ to = @('All'); lead = $false } }
    if ($to.Count) { return @{ to = $to; lead = -not $first } }
    $small = '^\W*(?:(?:ok(?:ay)?|k|thanks?(?: (?:you|u))?|thx|ty|nice|cool|great|good (?:job|work)|perfect|awesome|lol|hi|hey|hello|yo|foreman|so much)\W*)+$'
    $state = "^$hey(?:who(?:'?s| is| are)?|what(?:'?s| is| are)?)\s+(?:(?:claude|codex|dots|duet|annex|everyone|everybody|anyone|they|the ai'?s)\s+)?(?:(?:is|are)\s+)?(?:working|doing|busy|going on|happening)\b"
    if ($t -match $small -or $s -match $state -or ($mine -and $s -match "^\W*(?:who|what|why|how|when|where|is|are|did|does|do|was|were)\b")) { return @{ to = @('Foreman'); lead = $false } }
    return @{ to = @(); lead = $true }
}
function Start-Foreman([hashtable]$job) {
    $f = Join-Path $askRoot 'foreman.json'; [void][System.IO.Directory]::CreateDirectory($askRoot); if (!$job.id -or $job.id -cnotmatch '^[a-f0-9]{32}$') { $job.id = [guid]::NewGuid().ToString('N') }
    [System.IO.File]::WriteAllText($f, ($job | ConvertTo-Json -Compress), $utf8)
    if ($env:VAULT_ASK_DIR) { return }      # testing: no answer
    $py = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\pythonw.exe'; if (!(Test-Path -LiteralPath $py)) { $py = (Get-Command pythonw.exe -CommandType Application).Source }
    Start-Process -FilePath $py -WindowStyle Hidden -ArgumentList "-I -B ""$(Join-Path $here 'foreman_reply.py')"" ""$f"""
}
if (-not (Get-Shown).dots) { $chats = 'Claude', 'Codex'; $people.Remove('dots') }      # no such vault here
$script:warn = ''
# ---- pasted pictures: number -> @{ bytes; ext; file }
$script:pics = @{}; $picMark = '\[picture (\d+)\]'
function Save-Pictures([string]$text, [string]$vault) {      # the marks become the places of the files; $null: one could not be written
    $dir = Join-Path $vault '_outputs\Pasted pictures'
    # Nothing is written into a project's own folder: it may be a public repository. Its pictures stay on this PC, outside the vaults too.
    $home2 = @((Get-Shown).all | Where-Object { $_.path -eq $vault -and $_.kind -eq 'project' })[0]
    if ($home2) { $dir = Join-Path $env:LOCALAPPDATA ('VaultWallpaper\pictures\' + ($home2.name -replace '[^\w -]', '')) }
    foreach ($m in @([regex]::Matches($text, $picMark))) {
        $p = $script:pics[[int]$m.Groups[1].Value]; if (-not $p) { continue }
        if (-not $p.file -or -not $p.file.StartsWith($dir + '\')) {
            try {
                [void][System.IO.Directory]::CreateDirectory($dir)
                $name = (Get-Date).ToString('yyyy-MM-dd HHmmss', [Globalization.CultureInfo]::InvariantCulture) + ' picture ' + $m.Groups[1].Value; $file = Join-Path $dir ($name + $p.ext)
                for ($i = 2; Test-Path -LiteralPath $file; $i++) { $file = Join-Path $dir "$name ($i)$($p.ext)" }
                [System.IO.File]::WriteAllBytes($file, $p.bytes); $p.file = $file
            } catch { $script:warn = 'The picture could not be saved, so nothing was sent'; return $null }
        }
        $text = $text.Replace($m.Value, '[picture: ' + $p.file.Replace('\', '/') + ']')
    }
    return $text
}
# Only the actual Foreman private GUI submit enters the native owner intent bridge.
# -Text and VAULT_ASK_DIR are deliberately not authority. No generic route fallback.
function Invoke-PrivateOwnerIntent([string]$raw, [string]$ident) {
    $project = $null
    try {
        $shown = Get-Shown; $name = $shown.all[$shown.n].name
        $project = @{'Wallpaper'='wallpaper'}[$name]
    } catch { }
    $path = Join-Path $env:USERPROFILE 'Documents\Foreman\foreman_private_route.py'
    $py = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
    if (!(Test-Path -LiteralPath $path) -or !(Test-Path -LiteralPath $py)) { return @{ reply = 'Private task routing is unavailable; nothing else was sent.'; status = 'blocked' } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $py; $psi.Arguments = ('"' + $path + '" --native-typed'); $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = New-Object System.Diagnostics.Process; $p.StartInfo = $psi
    try {
        [void]$p.Start()
        $data = $utf8.GetBytes((@{id=$ident;text=$raw;private=$true;about=$script:about;project=$project}|ConvertTo-Json -Compress))
        $p.StandardInput.BaseStream.Write($data,0,$data.Length); $p.StandardInput.Close()
        if (!$p.WaitForExit(20000)) { try {$p.Kill()} catch {}; return @{reply='Private task delivery is uncertain; I will not send it twice.';status='uncertain'} }
        $answer = $p.StandardOutput.ReadToEnd() | ConvertFrom-Json
        if (!$answer -or !$answer.status) { return @{reply='Private routing could not be verified; no retry was made.';status='blocked'} }
        return $answer
    } catch {
        return @{reply='Private routing could not be verified; no retry was made.';status='blocked'}
    } finally { $p.Dispose() }
}
function Send([string]$t) {
    $rawPrivate = $t
    $t = ($t -replace '\s+', ' ').Trim(); if (-not $t) { return $null }
    $script:flight = ''; $script:warn = ''; $m = $null; $script:sent = $script:only; $script:route = $null
    if ($private) {
        try {
            $job = @{ text = $rawPrivate; private = $true; about = $script:about }
            if (!$Text -and !$env:VAULT_ASK_DIR -and $script:about -notmatch '^fx|^0{11}5h') {
                $job.id = [guid]::NewGuid().ToString('N')
                $intent = Invoke-PrivateOwnerIntent $rawPrivate $job.id
                if ($intent.reply) { $job.private_intent_reply = [string]$intent.reply; $job.private_intent_status = [string]$intent.status }
            }
            Start-Foreman $job
        } catch { $script:warn = 'Foreman could not be reached. Enter tries again'; return $null }
        return @(1, 1)
    }
    $passed = $null
    if (-not $script:asks) {
        $m = Split-Message $t
        if ($Tab -eq 'quick' -and $m.named.Count -and $m.to -contains 'All' -and $t -notmatch '@(all|everyone)\b') { $m.to = @($m.named) }      # an @ further on in the words
        if ($Tab -eq 'quick' -and -not $m.bad -and -not $m.named.Count -and $t -notmatch '^\W*@' -and $m.text -notmatch '^/') {
            $passed = Get-Passed $m.text
            if ($passed.to -contains 'Foreman') { try { Start-Foreman @{ text = $m.text; self = $true } } catch { $script:warn = 'Foreman could not be reached. Enter tries again'; return $null }; return @(1, 1) }
            if ($passed.to -notcontains 'All') { $all = @(Get-Group @()); $m.to = @($(if ($passed.lead) { $all[0] }) + $passed.to | Where-Object { $_ } | Select-Object -Unique); $m.named = @($passed.to) }
        }
        if ($m.bad) { $script:warn = "Nobody is called @$($m.bad). Try @claude, @codex, @dots, @duet, @annex or @all"; return $null }
        $script:sent = $(if ($m.to -contains 'All') { '' } else { $m.to -join ', ' })
        if (-not $m.text) { $script:warn = 'Write the message after the name'; return $null }
        $command = $m.text -match '^/(stop|new)$'; if (-not $command) { $script:route = Get-Route $m.text; $m.text = $script:route.text; if (-not $m.text) { $script:warn = 'Write the message after the name'; return $null }; $script:sent = $(if ($script:sent) { $script:sent } else { 'everyone' }) + ', in ' + $script:route.name }
        $who = $(if ($m.to -contains 'All') { $chats } else { @($m.to | Where-Object { $chats -contains $_ }) })
        if ($command) { if ($m.named.Count) { $who = @($m.named | Where-Object { $chats -contains $_ }) }; foreach ($w in $who) { Open-Ask $w @{ text = $m.text; kind = 'message' } }; return @(1, 1) }      # a command, not a message
        $m.text = Save-Pictures $m.text $script:route.path; if ($script:warn) { return $null }
        $say = $m.text -replace '^/new\s+', ''; if ($script:channel) { $say += " [channel: $($script:channel.name)]" }; $group = @()
        if ($m.to -contains 'All') { $group = @(Get-Group $m.named); $who = $group; $say += " [lead: $($group[0])]" }
    }
    if ($script:asks) { $t = Save-Pictures $t (Split-Path -Parent (Split-Path -Parent $script:asks[3])); if ($script:warn) { return $null } }
    $line = '- ' + (Get-Date).ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture) + $(if ($script:asks) { ' Owner to ' + $script:asks[0] + ': Answer to "' + $script:asks[1] + '": ' + $t } else { ' Owner to ' + ($m.to -join ', ') + ': ' + $say })
    # A project that stands alone and has no such note: no line anywhere, the words go to the chats only (Foreman's and the shared workspace are no such projects)
    $alone = -not $script:asks -and $script:route -and $script:route.kind -eq 'project' -and 'Foreman', 'Workspace' -notcontains $script:route.name -and -not (Test-Path -LiteralPath (Join-Path $script:route.path 'Handoff\Messages.md'))
    if ($alone -and -not @($who).Count) { $script:warn = 'This project has no notes yet, so only Claude, Codex and Dots can be reached here'; return $null }
    $own = $(if ($script:route -and $script:route.kind -eq 'project') { Join-Path $script:route.path 'Handoff\Messages.md' })      # a project's messages stay in the project
    $files = $(if ($alone) { @() } elseif ($script:asks) { @($script:askFiles) } elseif ($own -and (Test-Path -LiteralPath $own)) { @($own) } elseif ($m.to -contains 'All') { @(Get-Files) } else { @(@(Get-Files)[0]) }); $ok = 0; foreach ($f in $files) { if (Add-Line $f $line) { $ok++ } }; if ($alone) { $ok = 1 }
    if ($script:asks) { $w = $script:asks[0] -replace '\s*\(.*$', '' -replace ' Code$', ''; if ($chats -contains $w) { $home1 = Split-Path -Parent (Split-Path -Parent $script:asks[3]); $script:route = @((Get-Shown).all | Where-Object { $_.path -eq $home1 })[0]; Open-Ask $w @{ text = $t; kind = 'answer'; q = $script:asks[1]; from = $script:asks[0]; ask = $script:asks[2]; file = $script:asks[3]; line = $line.Substring(2) } } }
    else { foreach ($w in $who) { $it = @{ text = $m.text; kind = 'message'; line = $line.Substring(2) }; if ($group.Count) { $it.group = @($group | ForEach-Object { $_.ToLower() }); $it.lead = $group[0].ToLower() } elseif ($passed -and $passed.lead -and $w -eq $all[0]) { $it.group = @($all | ForEach-Object { $_.ToLower() }); $it.lead = $all[0].ToLower(); $it.via = 'foreman' }; Open-Ask $w $it } }
    # Foreman says in a small box at his icon who has it now (foreman_reply.py, on this PC only).
    if ($m -and ($m.to -contains 'All' -or $Tab -eq 'quick') -and $ok -gt 0 -and !$To.Count) {
        try {
            Start-Foreman @{ text = $m.text; lead = $(if ($group.Count) { $group[0] } else { $m.to -join ' and ' }); to = $(if ($group.Count) { 'everyone' } else { $m.to -join ', ' }) }
        } catch { }      # the message itself has gone out
    }
    # Only the assigned names leave the field. Never include message content.
    if ($Tab -eq 'quick' -and $ok -gt 0 -and !$script:asks) {
        $targets = if ($group.Count) { $group[0] } else { $m.to }
        $script:flight = ([guid]::NewGuid().ToString('N')) + ':' + ($targets -join ',')
    }
    return @($ok, $(if ($alone) { 1 } else { $files.Count }))
}
if ($Text) { $r = Send $Text; if ($script:warn) { $script:warn; exit 1 }; "written to $($r[0]) of $($r[1])$(if ($script:route) { ', in ' + $script:route.name })"; exit 0 }

$mutex = New-Object System.Threading.Mutex($false, 'Local\VaultWallpaperMessage')
# The field that is open closes on the click that asked for this one; it is waited for.
try { if (-not $mutex.WaitOne(1500)) { exit 0 } } catch [System.Threading.AbandonedMutexException] { }
# ---- what was typed and not sent, for each place the field opens at; only on this PC
$draftDir = Join-Path $askRoot 'drafts'; $draftFile = Join-Path $draftDir ((("$Tab $Q $($script:about) $(if ($Project) { 'project' })").Trim() -replace '\W+', '-') + '.json'); $script:drafted = ''
function Get-Words { if ($again.Enabled) { $script:kept } elseif ($script:busy) { '' } else { $t.Text } }      # a notice may stand in the field
function Save-Draft {
    try {
        $x = [string](Get-Words); if ($x.Trim() -eq $start.Trim()) { $x = '' }
        if ($x -ceq $script:drafted) { return }
        if ($x.Trim()) {
            [void][System.IO.Directory]::CreateDirectory($draftDir); $p = @()
            foreach ($n in @([regex]::Matches($x, $picMark) | ForEach-Object { [int]$_.Groups[1].Value } | Select-Object -Unique)) {
                $one = $script:pics[$n]; if (-not $one) { continue }
                if (-not $one.hold) { $one.hold = Join-Path $draftDir ([guid]::NewGuid().ToString('N') + $one.ext); [System.IO.File]::WriteAllBytes($one.hold, $one.bytes) }
                $p += @{ n = $n; ext = $one.ext; hold = $one.hold }
            }
            [System.IO.File]::WriteAllText($draftFile, (@{ text = $x; pics = $p } | ConvertTo-Json -Compress -Depth 4), $utf8)
            $named = @($p | ForEach-Object { $_.hold }); foreach ($one in $script:pics.Values) { if ($one.hold -and $named -notcontains $one.hold) { [System.IO.File]::Delete($one.hold); $one.hold = '' } }      # taken out of the words: not kept
        } else {
            if (Test-Path -LiteralPath $draftFile) { [System.IO.File]::Delete($draftFile) }
            foreach ($one in $script:pics.Values) { if ($one.hold) { [System.IO.File]::Delete($one.hold); $one.hold = '' } }
        }
        $script:drafted = $x
    } catch { }
}
function Get-Draft {
    try { $d = [System.IO.File]::ReadAllText($draftFile, $utf8) | ConvertFrom-Json } catch { return '' }
    foreach ($p in @($d.pics)) { if ($p -and $p.hold) { try { $script:pics[[int]$p.n] = @{ bytes = [System.IO.File]::ReadAllBytes($p.hold); ext = [string]$p.ext; file = ''; hold = [string]$p.hold } } catch { } } }
    return [string]$d.text
}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms @'
using System; using System.Runtime.InteropServices;
// A text field that asks first whether what is pasted (Ctrl+V, Shift+Insert, the menu) is a picture.
public class PasteBox : System.Windows.Forms.TextBox {
  public Func<bool> Picture;
  protected override void WndProc(ref System.Windows.Forms.Message m) {
    if (m.Msg == 0x302 && !ReadOnly && Picture != null && Picture()) return;
    base.WndProc(ref m);
  }
}
public static class Front {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int k);
  [StructLayout(LayoutKind.Sequential)] public struct Spot { public int X, Y; }
  [DllImport("user32.dll")] static extern bool GetCursorPos(out Spot p);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Spot p);
  [DllImport("user32.dll", EntryPoint = "GetWindowThreadProcessId")] static extern uint Owner(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  // Only what is held right now counts: "pressed since the last look" is used up by any other program that asks.
  static bool Any(params int[] keys) { foreach (int k in keys) if ((GetAsyncKeyState(k) & 0x8000) != 0) return true; return false; }
  public static bool Down() { return Any(1, 2, 4); }
  public static bool Keys() { return Any(0x12, 0x5B, 0x5C); }
  public static Spot Where() { Spot p; GetCursorPos(out p); return p; }
  // Whether the mouse is on this field, or on its own menu
  public static bool Mine() { uint pid; Owner(WindowFromPoint(Where()), out pid); return pid == (uint)System.Diagnostics.Process.GetCurrentProcess().Id; }
  // Whether the desktop is in front, or this field still is: the mouse then pulled the graph and nothing of another program
  public static bool Desk() {
    uint pid; IntPtr h = GetForegroundWindow(); Owner(h, out pid); if (pid == (uint)System.Diagnostics.Process.GetCurrentProcess().Id) return true;
    var s = new System.Text.StringBuilder(64); GetClassName(h, s, 64); return s.ToString() == "Progman" || s.ToString() == "WorkerW";
  }
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l);
  // The box was asked for by a click on the desktop, not by this program, so Windows would leave the keyboard where it was.
  public static void Take(IntPtr h) {
    uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
    bool a = other != 0 && other != me && AttachThreadInput(me, other, true);
    SetForegroundWindow(h); if (a) AttachThreadInput(me, other, false);
  }
}
'@
[void][Front]::SetProcessDPIAware()
$flag = Join-Path $here 'message-data.js'
function Set-Flag([int]$on) { try { [System.IO.File]::WriteAllText($flag, "window.SAYROW = $(([double]$row / $k).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)); window.SAYING = $on; window.SAYAT = $([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()); window.QUICK_SENT = '$script:flight';", $utf8) } catch { } }
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $k = $g.DpiX / 96; $g.Dispose()
# the page's own colours, so nothing of the field shows but its words
$bg = [System.Drawing.Color]::FromArgb(11, 12, 15); $fg = [System.Drawing.Color]::FromArgb(201, 205, 211); $ok = [System.Drawing.Color]::FromArgb(111, 211, 176); $bad = [System.Drawing.Color]::FromArgb(232, 194, 106)
if ($Light) { $bg = [System.Drawing.Color]::FromArgb(244, 243, 240); $fg = [System.Drawing.Color]::FromArgb(50, 52, 56); $ok = [System.Drawing.Color]::FromArgb(20, 110, 80); $bad = [System.Drawing.Color]::FromArgb(140, 95, 10) }
$f = New-Object System.Windows.Forms.Form
$f.Text = $(if ($private) { 'Foreman' } else { 'Message all the AIs' }); $f.FormBorderStyle = 'None'; $f.AutoScaleMode = 'None'; $f.BackColor = $bg; $f.TopMost = $true; $f.ShowInTaskbar = $false; $f.KeyPreview = $true; $f.StartPosition = 'Manual'
$f.MinimumSize = New-Object System.Drawing.Size(1, 1)
$f.Bounds = New-Object System.Drawing.Rectangle([int]($scr.Left + $scr.Width * $X / 10000), [int]($scr.Top + $scr.Height * $Y / 10000), [int]($scr.Width * $W / 10000), [int]($scr.Height * $H / 10000))
$t = New-Object PasteBox
$t.Multiline = $true; $t.WordWrap = $true; $t.AcceptsReturn = $false
$t.BorderStyle = 'None'; $t.BackColor = $bg; $t.ForeColor = $fg; $t.MaxLength = 1500; $t.Font = New-Object System.Drawing.Font('Segoe UI', [single](13 * $k), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$start = $(if ($Project) { 'Show this project on the wallpaper: ' } else { '' }); $t.Text = $(if (($was = Get-Draft)) { $was } else { $start }); $script:drafted = $was
# The field grows with the words, a line at a time: upwards, as it lies at the foot of the panel; an answer downwards. The
# page reads the number of lines from message-data.js and gives the bubble the same height (sayGrow in index.html).
# The height of a line is the font's own. The field needs a little more than its lines ($room): exactly as high as they are,
# it showed one line fewer, and the words scrolled up out of sight.
$row = [Math]::Max([int](18 * $k), $t.Font.Height); $room = [int](4 * $k); $base = $f.Bounds; $script:rows = 0
$f.Controls.Add($t); $t.SetBounds(0, [int](($base.Height - $row) / 2), $base.Width, $row + $room)
# The small views lie in a strip above the words, as high as three lines; the page only hears of more lines.
$strip = New-Object System.Windows.Forms.Panel; $strip.BackColor = $bg; $strip.Visible = $false; $f.Controls.Add($strip)
$tip = New-Object System.Windows.Forms.ToolTip; $script:shown = ''; $script:picRows = 0
function Set-Strip {
    $ids = @([regex]::Matches($t.Text, $picMark) | ForEach-Object { [int]$_.Groups[1].Value } | Where-Object { $script:pics[$_] } | Select-Object -Unique)
    if (($ids -join ',') -eq $script:shown) { return }
    $script:shown = $ids -join ','; $script:picRows = $(if ($ids.Count) { 3 } else { 0 }); $script:rows = [Math]::Min($script:rows, -1)
    foreach ($c in @($strip.Controls)) { $strip.Controls.Remove($c); if ($c.Image) { $c.Image.Dispose() }; $c.Dispose() }
    $x = 0; $hi = 3 * $row - [int](6 * $k)
    foreach ($i in $ids) {
        $b = New-Object System.Windows.Forms.PictureBox; $b.SizeMode = 'Zoom'; $b.Cursor = 'Hand'; $b.Tag = $i; $wide = $hi
        try { $ms = New-Object System.IO.MemoryStream(, $script:pics[$i].bytes); $im = [System.Drawing.Image]::FromStream($ms)
            $wide = [int][Math]::Max($hi / 2, [Math]::Min($hi * 2, $hi * $im.Width / $im.Height)); $b.Image = New-Object System.Drawing.Bitmap($im, (New-Object System.Drawing.Size($wide, [int][Math]::Max(1, $wide * $im.Height / $im.Width)))); $im.Dispose(); $ms.Dispose()
        } catch { $b.BorderStyle = 'FixedSingle' }      # a kind Windows cannot draw (webp): an empty frame, the file goes along all the same
        $b.SetBounds($x, 0, $wide, $hi); $x += $wide + [int](6 * $k); $strip.Controls.Add($b); $tip.SetToolTip($b, "Picture $i. Click to take it out")
        $b.add_Click({ param($s, $e) if ($script:busy) { return }; $t.Text = ($t.Text.Replace("[picture $($s.Tag)]", '') -replace '  +', ' ').TrimStart(); $t.SelectionStart = $t.TextLength; [void]$t.Focus() })
    }
    # Too many for the width: all of them get narrower, so that each can still be seen and taken out
    $wide = $x - [int](6 * $k)
    if ($ids.Count -and $wide -gt $base.Width) { $gap = [Math]::Min([int](6 * $k), [int][Math]::Floor($base.Width / $ids.Count / 4)); $part = ($base.Width - $gap * ($ids.Count - 1)) / ($wide - [int](6 * $k) * ($ids.Count - 1)); $x = 0; foreach ($b in @($strip.Controls)) { $one = [Math]::Max(1, [int][Math]::Floor($b.Width * $part)); $b.SetBounds($x, 0, $one, $hi); $x += $one + $gap } }
    $strip.Visible = [bool]$ids.Count
}
$picKinds = '.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'; $picMax = 20MB
# Pictures on the clipboard go into the field; $false: there are none, so it is pasted as words. Copied cells and the like
# carry both, and there the words are meant.
function Add-Pictures {
    if ($script:busy) { return $true }
    $got = @(); $big = $false
    try {
        $d = [System.Windows.Forms.Clipboard]::GetDataObject(); if (-not $d) { return $false }
        if ($d.GetDataPresent('FileDrop')) {
            foreach ($p in @($d.GetData('FileDrop'))) {
                $ext = [System.IO.Path]::GetExtension($p).ToLower(); if ($picKinds -notcontains $ext) { continue }
                if ((Get-Item -LiteralPath $p).Length -gt $picMax) { $big = $true; continue }
                $got += @{ bytes = [System.IO.File]::ReadAllBytes($p); ext = $ext; file = '' }
            }
        } elseif (-not $d.GetDataPresent('UnicodeText')) {
            $raw = $null; if ($d.GetDataPresent('PNG')) { $raw = $d.GetData('PNG') }      # as it was, see-through parts too
            if ($raw -is [System.IO.MemoryStream]) { $got += @{ bytes = $raw.ToArray(); ext = '.png'; file = '' } }
            elseif ([System.Windows.Forms.Clipboard]::ContainsImage()) {
                $im = [System.Windows.Forms.Clipboard]::GetImage(); $ms = New-Object System.IO.MemoryStream
                $im.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $got += @{ bytes = $ms.ToArray(); ext = '.png'; file = '' }; $im.Dispose(); $ms.Dispose()
            }
        }
    } catch { $got = @() }
    if (-not $got.Count) { if ($big) { $script:kept = $t.Text; $script:busy = $true; $t.ReadOnly = $true; $t.BackColor = $bg; $t.ForeColor = $bad; $t.Text = 'That picture is too large (over 20 MB)'; $again.Start(); return $true }; return $false }
    foreach ($g in $got) {
        $n = 1 + [int](@($script:pics.Keys) + @([regex]::Matches($t.Text, $picMark) | ForEach-Object { [int]$_.Groups[1].Value }) | Measure-Object -Maximum).Maximum; $script:pics[$n] = $g;      # never a number that is in use
        $at = $t.SelectionStart
        $t.SelectedText = $(if ($at -gt 0 -and $t.Text[$at - 1] -ne ' ') { ' ' }) + "[picture $n] "
    }
    return $true
}
$t.Picture = [Func[bool]]{ [bool](@(Add-Pictures)[-1]) }
function Set-Rows {
    $n = $script:picRows + [Math]::Max(1, [Math]::Min(8 - $script:picRows, $t.GetLineFromCharIndex($t.TextLength) + 1)); if ($n -eq $script:rows) { return }
    $first = $script:rows -eq 0; $script:rows = $n; $more = ($n - 1) * $row
    $f.SetBounds($base.Left, $(if ($Q -and $Tab -ne 'answer') { $base.Top } else { $base.Top - $more }), $base.Width, $base.Height + $more); $up = [int](($base.Height - $row) / 2)
    $strip.SetBounds(0, $up, $base.Width, $script:picRows * $row); $t.SetBounds(0, $up + $script:picRows * $row, $base.Width, $row * ($n - $script:picRows) + $room)
    if (-not $first) { Set-Flag $n }
}
# While all the lines fit, the first one stays in sight. The field scrolls by itself after a change, so it is looked at then.
function Set-Top { if ([int][Front]::SendMessage($t.Handle, 0xBA, [IntPtr]::Zero, [IntPtr]::Zero) -le 8 - $script:picRows -and [int][Front]::SendMessage($t.Handle, 0xCE, [IntPtr]::Zero, [IntPtr]::Zero) -gt 0) { [void][Front]::SendMessage($t.Handle, 0xB6, [IntPtr]::Zero, [IntPtr](-20)) } }
$t.add_TextChanged({ Set-Strip; Set-Rows; Set-Top; if ($t.IsHandleCreated) { [void]$t.BeginInvoke([Action]{ Set-Top }) } })
$timer = New-Object System.Windows.Forms.Timer; $timer.Interval = 900; $timer.add_Tick({ $timer.Stop(); $f.Close() })
$script:busy = $false; $script:kept = ''
$again = New-Object System.Windows.Forms.Timer; $again.Interval = 3000; $again.add_Tick({ $again.Stop(); $t.ReadOnly = $false; $t.BackColor = $bg; $t.ForeColor = $fg; $t.Text = $script:kept; $t.SelectionStart = $t.Text.Length; $script:busy = $false })
function Tell([string]$s, $col, [int]$ms) { $script:busy = $true; $script:kept = ''; $t.ReadOnly = $true; $t.BackColor = $bg; $t.ForeColor = $col; $t.Text = $s; $t.SelectionLength = 0; $timer.Interval = $ms; $timer.Start() }
$f.add_KeyDown({ param($s, $e)
    if ($e.KeyCode -eq 'Escape') { $e.SuppressKeyPress = $true; $f.Close() }
    elseif ($e.KeyCode -eq 'Return') {
        $e.SuppressKeyPress = $true; if ($script:busy) { return }
        if (-not $t.Text.Trim() -or $t.Text.Trim() -eq $start.Trim()) { $f.Close(); return }
        $r = Send $t.Text
        if ($script:warn) { $script:kept = $t.Text; $script:busy = $true; $t.ReadOnly = $true; $t.BackColor = $bg; $t.ForeColor = $bad; $t.Text = $script:warn; $again.Start(); return }      # the words come back in a moment
        if ($r[1] -gt 0 -and $r[0] -eq $r[1]) { if ($private) { $t.Text = ''; Save-Draft; $script:pics = @{}; return }; if ($script:flight -or $Tab -eq 'quick') { $t.Text = ''; $f.Close(); return }; Tell $(if ($script:sent) { "Sent to $($script:sent)" } else { 'Sent to everyone' }) $ok 1600 }
        elseif ($r[0] -gt 0) { Tell "Sent, but missed $($r[1] - $r[0]) of $($r[1]) vaults" $bad 4000 }
        else { $t.ForeColor = $bad }      # not written: the words stay, Enter tries again
    }
})
# One field at a time, and nothing typed is lost: a click anywhere else puts the field away and keeps its
# words as a draft of its own, which is there again the next time that one is opened. Pulling the graph round is no click: the
# field stays. A chat window that starts by itself and takes the keyboard is not the owner leaving, so it is taken back.
$script:grabs = 0; $script:down = $null
function Leave { if (-not $script:busy -or $again.Enabled) { $f.Close() } }
$watch = New-Object System.Windows.Forms.Timer; $watch.Interval = 20; $watch.add_Tick({
    $on = [Front]::Down(); $c = [Front]::Where()
    if ($on -and -not $script:held) { $script:down = $(if ([Front]::Mine()) { $null } else { $c }) }
    elseif (-not $on -and $script:held -and $script:down) {
        $far = [Math]::Abs($c.X - $script:down.X) + [Math]::Abs($c.Y - $script:down.Y); $script:down = $null
        if ($far -gt 8 * $k -and [Front]::Desk()) { [Front]::Take($f.Handle); $f.Activate(); [void]$t.Focus() } else { Leave }
    }
    $script:held = $on
})
$f.add_Deactivate({
    if ([Front]::Down() -or $script:down) { return }      # a mouse button: $watch sees what it was
    if ([Front]::Keys()) { Leave; return }
    if ($script:grabs -lt 5) { $script:grabs++; [void]$f.BeginInvoke([Action]{ [Front]::Take($f.Handle); $f.Activate(); [void]$t.Focus() }) }
})
$f.add_FormClosing({ Save-Draft })
$alive = New-Object System.Windows.Forms.Timer; $alive.Interval = 3000; $alive.add_Tick({ Set-Flag ([Math]::Max(1, $script:rows)); Save-Draft })      # the page takes an old sign for a field that is gone
$f.add_Shown({ [Front]::Take($f.Handle); $f.Activate(); [void]$t.Focus(); $t.SelectionStart = $t.Text.Length; Set-Rows; Set-Strip; Set-Rows; Set-Flag $script:rows; $script:held = [Front]::Down(); $watch.Start(); $alive.Start() })
try { [void]$f.ShowDialog() } finally { $watch.Stop(); $alive.Stop(); Set-Flag 0; $mutex.ReleaseMutex() }
