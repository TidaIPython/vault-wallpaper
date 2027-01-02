# Watches the chat transcripts on this PC, of Claude Code and of Codex (OpenAI's command line tool and desktop app),
# and writes live-data.js for the wallpaper page. Shows only chats that use this vault. Reads the transcripts, never
# changes or copies them. Local only: no AI calls, no network traffic. Started (if not already running) by run-hidden.vbs.
param([int]$RunSeconds = 0,   # 0 = run until stopped; a number is for testing
      [switch]$ShowAll,       # testing only: show every chat of the last ten days on this PC, not only the vault's
      [string]$OutPath = '')  # testing only: write live-data.js somewhere else

$ErrorActionPreference = 'Stop'
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\VaultWallpaperLiveWatcher', [ref]$created)
if (-not $created -and -not $ShowAll) { exit 0 }

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$vault = (Split-Path -Parent $here).TrimEnd('\')
$vaultKey = $vault.ToLowerInvariant()
$out = Join-Path $here 'live-data.js'
if ($OutPath) { $out = $OutPath }
$projects = Join-Path $env:USERPROFILE '.claude\projects'
$codexDir = Join-Path $env:USERPROFILE '.codex\sessions'      # the documented place; nothing else is searched
$utf8 = New-Object System.Text.UTF8Encoding $false
$epoch = [datetime]'1970-01-01'
# Keep a path's original first-observed creation timestamp through atomic file replacements and watcher restarts.
$birthStore = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\note-births.json'
$noteBirths = @{}; $birthDirty = $false
if (-not $OutPath -and (Test-Path -LiteralPath $birthStore)) { try { $prior = Get-Content -LiteralPath $birthStore -Raw | ConvertFrom-Json; foreach ($pr in $prior.PSObject.Properties) { $noteBirths[$pr.Name] = [int64]$pr.Value } } catch { } }
function Get-NoteBirth($file) {
    $key = $file.FullName.ToLowerInvariant()
    if (-not $noteBirths.ContainsKey($key)) { $noteBirths[$key] = [int64]($file.CreationTimeUtc - $epoch).TotalSeconds; $script:birthDirty = $true }
    return $noteBirths[$key]
}


# settings.json beside this script (optional). vaultName: the vault's name; projectWord: a word in the name of the
# project's other folders (a clone of its code), whose chats then count as the vault's and show under that name;
# extraOutputFolders: more folders to show pictures and clips from; fileNotes: files outside the vault and the note
# each belongs to; tools: which chat tools to show lines for (otherwise the ones found on this PC). Without the file
# the vault folder's own name is used and nothing else is watched.
$settings = $null
$settingsFile = Join-Path $here 'settings.json'
if (Test-Path -LiteralPath $settingsFile) { try { $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json } catch { $settings = $null } }
$vaultName = [string]$settings.vaultName; if (-not $vaultName) { $vaultName = Split-Path -Leaf $vault }
$projectWord = [string]$settings.projectWord
$fileNotes = @{}
if ($settings.fileNotes) { foreach ($pr in $settings.fileNotes.PSObject.Properties) { $fileNotes[$pr.Name.ToLowerInvariant()] = [string]$pr.Value } }
# Which chat tools are on this PC, so the page shows a line for each. Installed, or used before (its folder exists).
function Test-Codex {
    if (Get-Command codex -ErrorAction SilentlyContinue) { return $true }
    try { $loc = (Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation; if ($loc -and (Test-Path -LiteralPath (Join-Path $loc 'app\resources\codex.exe'))) { return $true } } catch { }
    return (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.codex'))
}
$toolsHave = @{ claude = [bool]((Get-Command claude -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.claude'))); codex = (Test-Codex) }
# settings.json may name the tools to show lines for ("tools": ["claude"]), which then overrides what was found.
if ($settings.tools) { $want = @($settings.tools | ForEach-Object { [string]$_ }); $toolsHave = @{ claude = ($want -contains 'claude'); codex = ($want -contains 'codex') } }

$RecentMinutes = 10      # only transcripts modified this recently are followed
$ShowSeconds = 6 * 3600   # a chat quiet for longer than this is not handed to the page
if ($ShowAll) { $RecentMinutes = 10 * 24 * 60; $ShowSeconds = 10 * 24 * 3600 }
$FirstReadBytes = 24MB   # how far back to look when a transcript is first seen
$MaxLine = 400KB         # longer lines are skipped (they are bulk data, not chat)
$MaxChat = 30
$MaxNotes = 40
$ChatLen = 700

$secretRx = [regex]'(?i)(sk-[A-Za-z0-9_\-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9\-]{10,}|AKIA[0-9A-Z]{16}|eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{5,}|Bearer\s+[A-Za-z0-9._\-]{16,}|\b[A-Fa-f0-9]{32,}\b|\b[A-Za-z0-9+/_\-]{40,}={0,2})'
$pairRx = [regex]'(?i)\b(password|passwd|pwd|secret|token|api[_ -]?key)\b(\s*(is|[:=])\s*)(\S+)'
$triggerRx = [regex]'(?s)<message\b[^>]*\btrigger="true"[^>]*>(.*?)</message>'
$reminderRx = [regex]'(?s)<system-reminder>.*?</system-reminder>'

function Clean-Text([string]$t) {
    if (-not $t) { return '' }
    $t = $secretRx.Replace($t, '[hidden]')
    $t = $pairRx.Replace($t, '$1$2[hidden]')
    # plain text for the panel: drop markdown marks (bold, code, headings, bullets, links)
    $t = $t -replace '\*\*|__|`', ''
    $t = $t -replace '(?m)^\s*(#{1,6}|[-*>])\s+', ''
    $t = $t -replace '\[([^\]]+)\]\([^)]*\)', '$1'
    $t = ($t -replace '\s+', ' ').Trim()
    if ($t.Length -gt $ChatLen) { $t = $t.Substring(0, $ChatLen - 1).TrimEnd() + [char]0x2026 }
    return $t
}

function Get-Stamp($o) {
    try { return [int64](([datetime]$o.timestamp).ToUniversalTime() - $epoch).TotalSeconds } catch { return [int64]((Get-Date).ToUniversalTime() - $epoch).TotalSeconds }
}

# Every vault the wallpaper can show: this one, then those in vaults.json, each with the notes it holds now. A note of
# this vault goes by its name; one of another vault by "<vault> > <note>" (with the page's own arrow), because two
# vaults can each have a Log. The page shows each note only in the vault it belongs to.
$arrow = ' ' + [char]0x25B8 + ' '
$vaults = @(); $wallNote = 'About the wallpaper'; $vaultFileRx = $null
# A project folder (add-project.ps1) goes by its files instead of notes; its folder is looked through at most every 20 s.
. (Join-Path $here 'project-files.ps1')
$projectSeen = @{}; $hasProject = $false
function Update-Vaults {
    $list = @(); $script:wallNote = 'About the wallpaper'; $found = $false
    $script:hasProject = $false
    foreach ($v in (Get-Vaults)) {
        $root = ([string]$v.path).TrimEnd('\'); $isHome = ($list.Count -eq 0)
        if ($v.kind -eq 'project') {
            $script:hasProject = $true; $key = $root.ToLowerInvariant(); $pre = [string]$v.name + $arrow; $was = $script:projectSeen[$key]
            if (-not $was -or $was.pre -ne $pre -or ((Get-Date) - $was.at).TotalSeconds -gt 20) {
                $ids = @{}; $notes = @(foreach ($x in (Get-ProjectFiles $root)) {
                    $full = $x.file.FullName; $ids[$full.ToLowerInvariant()] = $pre + $x.id
                    @{ id = $pre + $x.id; name = $x.file.Name; leaf = $x.file.Name.ToLowerInvariant(); full = $full.ToLowerInvariant(); dir = $x.rel.Substring(0, $x.rel.Length - $x.file.Name.Length).Replace('/', '\').ToLowerInvariant(); path = $full; file = $x.file } })
                $was = @{ at = (Get-Date); pre = $pre; ids = $ids; notes = $notes }; $script:projectSeen[$key] = $was
            }
            $list += @{ name = [string]$v.name; root = $root; key = $key; isHome = $false; pre = $pre; files = @(); notes = $was.notes; project = $true; ids = $was.ids }
            continue
        }
        $skipRx = $(if ($isHome) { '\\(Templates|_tools|_wallpaper|_outputs|\.obsidian|\.trash)\\' } else { '\\(_outputs|\.obsidian|\.trash)\\' })
        $files = @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.md -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch $skipRx })
        $pre = $(if ($isHome) { '' } else { [string]$v.name + $arrow })
        $notes = @($files | Sort-Object { $_.Name.Length } -Descending | ForEach-Object { @{ id = $pre + $_.BaseName; name = $_.BaseName; leaf = $_.Name.ToLowerInvariant(); full = $_.FullName.ToLowerInvariant(); dir = $_.FullName.Substring($root.Length + 1, $_.FullName.Length - $root.Length - 1 - $_.Name.Length).ToLowerInvariant(); path = $_.FullName } })
        if (-not $found) { foreach ($n in $notes) { if ($n.name -eq 'About the wallpaper') { $script:wallNote = $n.id; $found = $true; break } } }
        $list += @{ name = [string]$v.name; root = $root; key = $root.ToLowerInvariant(); isHome = $isHome; pre = $pre; files = $files; notes = $notes }
    }
    $script:vaults = $list
    $script:vaultFileRx = [regex]('(?i)(' + ((@($list | ForEach-Object { [regex]::Escape($_.root) })) -join '|') + ')\\([^"''`\r\n*?<>|]+?\.[A-Za-z0-9]{1,5})(?=[\s"''`;,)\]]|$)')
}
function Get-VaultOf([string]$path) {
    if (-not $path) { return $null }
    $p = $path.Replace('/', '\').ToLowerInvariant()
    $best = $null
    foreach ($v in $script:vaults) { if (($p -eq $v.key -or $p.StartsWith($v.key + '\')) -and (-not $best -or $v.key.Length -gt $best.key.Length)) { $best = $v } }
    return $best
}
function In-Vault([string]$path) { return ($null -ne (Get-VaultOf $path)) }
function Get-NoteId([string]$path) { $v = Get-VaultOf $path; if ($v.project) { return $v.ids[$path.Replace('/', '\').ToLowerInvariant()] }; return ([string]$v.pre + [System.IO.Path]::GetFileNameWithoutExtension($path.Replace('/', '\'))) }
function Test-NamesVault([string]$lower) { foreach ($v in $script:vaults) { if ($lower.Contains($v.key)) { return $true } }; return $false }
# A folder of the project itself (a clone of its code): its name, or its git remote, carries the project word.
function Test-ProjectFolder([string]$cwd) {
    if (-not $projectWord -or -not $cwd) { return $false }
    if ((Split-Path -Leaf $cwd) -match ('(?i)' + [regex]::Escape($projectWord))) { return $true }
    try { $cfg = Join-Path $cwd '.git\config'; if ((Test-Path -LiteralPath $cfg) -and ((Get-Content -LiteralPath $cfg -Raw) -match ('(?i)' + [regex]::Escape($projectWord)))) { return $true } } catch { }
    return $false
}
function Set-Cwd($s, [string]$cwd) {
    if (-not $cwd -or $s.cwd -eq $cwd) { return }
    $s.cwd = $cwd
    if (In-Vault $cwd) { $s.usesVault = $true }
    elseif (Test-ProjectFolder $cwd) { $s.usesVault = $true; $s.short = $projectWord }
}
. (Join-Path $here 'browser-pages.ps1')
function New-Session([string]$path, [string]$id, [string]$tool) {
    return @{
        path = $path; id = $id; tool = $tool; offset = [int64]-1; cwd = ''; title = ''; skip = $false; hasItems = $false
        usesVault = $false; last = [int64]0; phase = ''; lineAt = [int64]0; pending = @{}; est = @{}
        pages = (New-Object System.Collections.ArrayList); webAt = 0
        seq = 0; act = ''; short = ''; pendingEv = @{}; events = (New-Object System.Collections.ArrayList)
        chat = (New-Object System.Collections.ArrayList); notes = (New-Object System.Collections.ArrayList)
    }
}

# One entry per tool call, so the page can show a pulse for every piece of real work.
# The event stores kind, file or note name and size. Browser destinations are filtered separately.
function Add-Event($s, $b, [int64]$ts) {
    $name = [string]$b.name
    $path = [string]$b.input.file_path
    if (-not $path) { $path = [string]$b.input.path }
    if (-not $path) { $path = [string]$b.input.notebook_path }
    $k = 'other'; $act = 'using a tool'
    if ($name -eq 'Read') { $k = 'read' }
    elseif ('Edit', 'Write', 'NotebookEdit', 'MultiEdit' -contains $name) { $k = 'edit' }
    elseif ('Bash', 'PowerShell' -contains $name) { Add-CommandWork $s 'cmd' 'running a command' ([string]$b.input.command) $ts ([string]$b.id) 0; return }
    elseif ('Grep', 'Glob', 'ToolSearch' -contains $name) { $k = 'search'; $act = 'searching files' }
    elseif ('WebFetch', 'WebSearch' -contains $name) { $k = 'web'; $act = 'searching the web' }
    elseif ($name -like 'mcp__*Browser*' -or $name -like 'mcp__claude-in-chrome*') { $k = 'web'; $act = 'using the browser' }
    elseif ($name -eq 'Agent' -or $name -eq 'Task') { $act = 'running a helper' }
    $note = $null; $rel = $null; $sz = 0
    if ($path -and ($k -eq 'read' -or $k -eq 'edit' -or ($name -eq 'Grep' -and $path -match '\.md$'))) {
        $p = $path.Replace('/', '\')
        $leaf = [System.IO.Path]::GetFileName($p)
        $verb = 'reading'; if ($k -eq 'edit') { $verb = 'editing' }
        if ($k -eq 'search') { $k = 'read' }
        if (In-Vault $p) {
            if ($p.ToLowerInvariant().StartsWith($vaultKey + '\_wallpaper\')) { $note = $script:wallNote; $act = "$verb $leaf" }
            elseif ((Get-VaultOf $p).project) { $note = Get-NoteId $p; $act = "$verb $leaf" }
            elseif ($leaf -match '\.md$') { $note = Get-NoteId $p; $act = "$verb " + [System.IO.Path]::GetFileNameWithoutExtension($p) }
            else { $act = "$verb $leaf" }
        } else {
            $act = "$verb $leaf"
            if ($fileNotes.ContainsKey($leaf.ToLowerInvariant())) { $note = $fileNotes[$leaf.ToLowerInvariant()] }
            elseif ($s.cwd -and $p.ToLowerInvariant().StartsWith($s.cwd.ToLowerInvariant().TrimEnd('\') + '\')) { $rel = $p.Substring($s.cwd.TrimEnd('\').Length + 1).Replace('\', '/') }
        }
        if ($k -eq 'edit') {
            $len = 0
            foreach ($f in 'content', 'new_string') { if ($b.input.$f) { $len += ([string]$b.input.$f).Length } }
            $sz = [int]($len / 4)
        }
    }
    Push-Event $s $k $act $note $rel $sz $ts ([string]$b.id) $false
}

# Records one piece of work: a pulse for the page, the chat's status words, and a mark on the note a file belongs to.
# Claude's own reads and edits of notes are added to the trail in Process-Line, so here a note is added only when it
# stands for a file (the wallpaper's files, or a file named in settings), or when the caller asks ($noteToo).
function Push-Event($s, [string]$k, [string]$act, [string]$note, [string]$rel, [int]$sz, [int64]$ts, [string]$callId, [bool]$noteToo) {
    $s.seq++
    $ev = @{ i = $s.seq; t = $ts; k = $k; sz = $sz }
    if ($note) { $ev.n = $note }
    if ($rel) { $ev.f = $rel }
    Add-Capped $s.events $ev 40
    if ($callId) { $s.pendingEv[$callId] = $ev }
    $s.act = $act
    if ($note -and ($noteToo -or $note -eq $script:wallNote -or $fileNotes.ContainsValue($note))) { Add-Note $s $note $k $ts }
}
function Add-Note($s, [string]$note, [string]$k, [int64]$ts) {
    $nk = 'read'; if ($k -eq 'edit') { $nk = 'changed' }
    $lastN = $null; if ($s.notes.Count) { $lastN = $s.notes[$s.notes.Count - 1] }
    if ($lastN -and $lastN.id -eq $note -and $lastN.k -eq $nk) { $lastN.t = $ts } else { Add-Capped $s.notes @{ id = $note; k = $nk; t = $ts } $MaxNotes }
}

function Add-Capped($list, $item, [int]$max) {
    [void]$list.Add($item)
    while ($list.Count -gt $max) { $list.RemoveAt(0) }
}

function Process-Line($s, [string]$line) {
    if ($line.Length -gt $MaxLine) { return $false }
    if ($line.StartsWith('{"type":"custom-title"') -or $line.StartsWith('{"type":"ai-title"')) {
        try { $o = $line | ConvertFrom-Json } catch { return $false }
        $t = $o.customTitle; if (-not $t) { $t = $o.aiTitle }
        if ($t -and $t -ne $s.title) { $s.title = [string]$t; return $true }
        return $false
    }
    if (-not $line.StartsWith('{"parentUuid"')) { return $false }
    try { $o = $line | ConvertFrom-Json } catch { return $false }
    if (($o.type -ne 'user' -and $o.type -ne 'assistant') -or $o.isSidechain -or $o.isMeta -or -not $o.message) { return $false }
    $changed = $false
    $ts = Get-Stamp $o
    if ($o.cwd) { Set-Cwd $s ([string]$o.cwd) }     # the vault itself, or a folder of the project (see Test-ProjectFolder)
    $content = $o.message.content

    if ($o.type -eq 'user') {
        # Only text the person typed: plain string content, or text blocks. Tool results are skipped.
        $text = $null
        if ($content -is [string]) { $text = $content }
        else {
            # Tool results are never shown. Only their length is used, to estimate what reading a note cost.
            $hit = $false
            foreach ($b in @($content)) {
                if ($b.type -ne 'tool_result') { continue }
                $hit = $true
                $ev = $s.pendingEv[[string]$b.tool_use_id]
                if ($ev) {
                    $rl = 0
                    if ($b.content -is [string]) { $rl = $b.content.Length } else { foreach ($c in @($b.content)) { if ($c.text) { $rl += ([string]$c.text).Length } } }
                    if ($ev.k -ne 'edit') { $ev.sz = [int]($rl / 4) }
                    $s.pendingEv.Remove([string]$b.tool_use_id)
                }
                $nm = $s.pending[[string]$b.tool_use_id]
                if ($nm) {
                    $len = 0
                    if ($b.content -is [string]) { $len = $b.content.Length } else { foreach ($c in @($b.content)) { if ($c.text) { $len += ([string]$c.text).Length } } }
                    $s.est[$nm] = [int]$s.est[$nm] + [int]($len / 4)
                    $s.pending.Remove([string]$b.tool_use_id)
                }
            }
            if ($hit) { $s.phase = 'thinking'; $s.lineAt = $ts; return $true }
            $text = (@($content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ' '
        }
        if (-not $text -or $o.isCompactSummary -or $text.StartsWith('This session is being continued from a previous conversation')) { return $false }   # a summary is not something the person typed
        $m = $triggerRx.Match($text)
        if ($m.Success) { $text = [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value) }
        else {
            $text = $reminderRx.Replace($text, '').Trim()
            if ($text.StartsWith('<') -or $text.StartsWith('[')) { return $false }   # injected context, commands, notices
        }
        $text = Clean-Text $text
        $text = $text -replace '\s*\(Added by the message box[\s\S]*$', ''; if ($text) { Add-Capped $s.chat @{ who = 'you'; text = $text; t = $ts } $MaxChat; $s.last = $ts; $s.phase = 'thinking'; $s.lineAt = $ts; $changed = $true }
        return $changed
    }

    foreach ($b in @($content)) {
        if ($b.type -eq 'text') {
            $text = Clean-Text ([string]$b.text)
            Add-BrowserReply $s ([string]$b.text) $ts
            if ($text) { Add-Capped $s.chat @{ who = 'claude'; text = $text; t = $ts } $MaxChat; $s.last = $ts; $s.phase = 'writing'; $s.lineAt = $ts; $changed = $true }
        }
        elseif ($b.type -eq 'tool_use' -and $b.input) {
            $s.last = $ts; $s.phase = 'tool'; $s.lineAt = $ts; $changed = $true
            try { Add-BrowserCall $s $b.name $b.input $ts; Add-Event $s $b $ts } catch { }
            # A reply posted through a message tool is also text the assistant wrote to the person (not a status checklist).
            if ($b.name -match '(?i)(send_message|post_message)$' -and $b.input.message -and -not $b.input.live_status -and [string]$b.input.visibility -ne 'sent_to_shared_agent') {
                $text = Clean-Text ([string]$b.input.message)
                if ($text) { Add-Capped $s.chat @{ who = 'claude'; text = $text; t = $ts } $MaxChat }
            }
            $kind = $null
            if ($b.name -eq 'Read' -or $b.name -eq 'Grep') { $kind = 'read' }
            elseif ($b.name -eq 'Edit' -or $b.name -eq 'Write') { $kind = 'changed' }
            $path = [string]$b.input.file_path
            if (-not $path) { $path = [string]$b.input.path }
            if (In-Vault $path) {
                $s.usesVault = $true
                $nm = $(if ($kind -and ($path.ToLowerInvariant().EndsWith('.md') -or (Get-VaultOf $path).project)) { Get-NoteId $path })
                if ($nm) {
                    Add-Capped $s.notes @{ id = $nm; k = $kind; t = $ts } $MaxNotes
                    if ($b.name -eq 'Read' -and $b.id) { $s.pending[[string]$b.id] = $nm }
                }
            }
            elseif (-not $s.usesVault) {
                # Any other tool call that names a path inside the vault also marks the session as using it.
                $raw = (($b.input | ConvertTo-Json -Compress -Depth 3) -replace '\\\\', '\').Replace('/', '\').ToLowerInvariant()
                if (Test-NamesVault $raw) { $s.usesVault = $true }
            }
        }
    }
    return $changed
}

# Codex writes one "rollout" file per thread under ~\.codex\sessions. What was said comes from its response items,
# the work it did from its completed items (older versions log only the raw calls, which are used when there are no
# items). As with Claude, only kinds, file names and sizes are kept: never commands, arguments or contents.
function Process-CodexLine($s, [string]$line) {
    if ($line.Length -gt $MaxLine -or $s.skip -or -not $line.StartsWith('{')) { return $false }
    try { $o = $line | ConvertFrom-Json } catch { return $false }
    $p = $o.payload; if (-not $p) { return $false }
    $ts = Get-Stamp $o
    $t = [string]$o.type
    if ($t -eq 'session_meta') {
        # Review threads Codex starts for itself are not chats: a person's thread says "user" (older files say nothing).
        $src = [string]$p.thread_source
        if ($src -and $src -ne 'user') { $s.skip = $true; return $false }
        if ($p.cwd) { Set-Cwd $s ([string]$p.cwd) }
        return $false
    }
    if ($t -eq 'turn_context') { if ($p.cwd) { Set-Cwd $s ([string]$p.cwd) }; return $false }
    if ($t -eq 'response_item') {
        $pt = [string]$p.type
        if ($pt -eq 'message') {
            $texts = @(); foreach ($c in @($p.content)) { if (($c.type -eq 'input_text' -or $c.type -eq 'output_text') -and $c.text) { $texts += [string]$c.text } }
            $text = ($texts -join ' ').Trim()
            if (-not $text) { return $false }
            if ($p.role -eq 'user') {
                # Only what the person typed: Codex's own context blocks start with "<", its review hand-offs with ">>>".
                if ($text.StartsWith('<') -or $text.StartsWith('[') -or $text.StartsWith('>>>') -or $text.StartsWith('The following is the Codex agent history')) { return $false }
                $text = Clean-Text $text
                $text = $text -replace '\s*\(Added by the message box[\s\S]*$', ''; if ($text) { Add-Capped $s.chat @{ who = 'you'; text = $text; t = $ts } $MaxChat; $s.last = $ts; $s.phase = 'thinking'; $s.lineAt = $ts; return $true }
                return $false
            }
            if ($p.role -eq 'assistant') {
                Add-BrowserReply $s $text $ts
                $text = Clean-Text $text
                if ($text) { Add-Capped $s.chat @{ who = 'codex'; text = $text; t = $ts } $MaxChat; $s.last = $ts; $s.phase = 'writing'; $s.lineAt = $ts; return $true }
            }
            return $false
        }
        if ($pt -eq 'web_search_call') { Add-BrowserCall $s $pt $p $ts; $s.last = $ts; return $true }
        if ($pt -eq 'function_call' -or $pt -eq 'custom_tool_call') {
            $payload = if ($p.arguments) { $p.arguments } else { $p.input }
            Add-BrowserCall $s ([string]$p.name) $payload $ts
        }
        if ($pt -eq 'reasoning') { $s.last = $ts; $s.phase = 'thinking'; $s.lineAt = $ts; return $true }
        if (($pt -eq 'function_call' -or $pt -eq 'custom_tool_call') -and -not $s.hasItems) {
            $name = [string]$p.name; $args = [string]$p.arguments; if (-not $args) { $args = [string]$p.input }
            $k = 'other'; $act = 'using a tool'
            if ($name -match '^(shell|shell_command|exec_command|exec|local_shell|container\.exec)$') { $k = 'cmd'; $act = 'running a command' }
            elseif ($name -eq 'apply_patch') { $k = 'edit'; $act = 'editing files' }
            elseif ($name -match '(?i)web_search|browser') { $k = 'web'; $act = 'searching the web' }
            $s.last = $ts; $s.phase = 'tool'; $s.lineAt = $ts
            Add-CommandWork $s $k $act $args $ts ([string]$p.call_id) 0
            return $true
        }
        return $false
    }
    if ($t -eq 'event_msg' -and $p.type -eq 'item_completed' -and $p.item) {
        $it = $p.item; $kind = [string]$it.type
        if ('CommandExecution', 'FileChange', 'McpToolCall', 'ImageView', 'Extension' -notcontains $kind) { return $false }
        $s.hasItems = $true; $s.last = $ts; $s.phase = 'tool'; $s.lineAt = $ts
        if ($kind -eq 'CommandExecution') {
            $outLen = 0; if ($it.aggregated_output) { $outLen = ([string]$it.aggregated_output).Length }
            Add-CommandWork $s 'cmd' 'running a command' ([string]@($it.command)[-1]) $ts '' ([int]($outLen / 4))
        }
        elseif ($kind -eq 'FileChange') {
            $paths = @(); if ($it.changes) { foreach ($pr in $it.changes.PSObject.Properties) { $paths += '"' + $pr.Name + '"' } }
            Add-CommandWork $s 'edit' 'editing files' ($paths -join ' ') $ts '' 0
        }
        elseif ($kind -eq 'McpToolCall') {
            Add-BrowserCall $s ('mcp__' + $it.server + '__' + $it.tool) $it.arguments $ts
            $k = 'other'; $act = 'using ' + ([string]$it.server -replace '_', ' ')
            if (([string]$it.server + ' ' + [string]$it.tool) -match '(?i)browser|chrome') { $k = 'web'; $act = 'using the browser' }
            Push-Event $s $k $act $null $null 0 $ts '' $false
        }
        elseif ($kind -eq 'ImageView') {
            $leaf = [System.IO.Path]::GetFileName(([string]$it.path -replace '^file:///', '' -replace '/', '\'))
            Push-Event $s 'read' "looking at $leaf" $null $null 0 $ts '' $false
        }
        else {
            if ([string]$it.kind -match '(?i)web') { Push-Event $s 'web' 'searching the web' $null $null 0 $ts '' $false } else { Push-Event $s 'other' 'using a tool' $null $null 0 $ts '' $false }
        }
        return $true
    }
    return $false
}

# Work done through a command (either tool) or a Codex patch. The text is searched for files inside the vault and only
# their names are kept: a note a command names counts as read (files are often read through commands), a patched note
# as changed, and so does one named by a command that writes files, when the note's file changed in that same minute.
# The first note named also gets the command's result counted as tokens read, once the result arrives.
# Notes are found by full path in any vault, and by a short path or bare name in the vault the chat was started in.
$writeRx = [regex]'(?i)\b(set-content|add-content|out-file|new-item|move-item|copy-item|rename-item|tee|writeall\w+|appendall\w+|write_text|apply_patch)\b|\bsed\s+-i|>>?\s*["''$\w.\\]'
function Find-Notes($s, [string]$norm) {
    $low = $norm.Replace("''", "'").ToLowerInvariant()
    if (-not $low.Contains('.md') -and -not $script:hasProject) { return @() }
    $hits = @()
    foreach ($v in $script:vaults) {
        if (-not $low.Contains($v.key + '\')) { continue }
        foreach ($n in $v.notes) { $i = $low.IndexOf($n.full, [StringComparison]::Ordinal); if ($i -ge 0) { $hits += @{ at = $i; n = $n }; $low = $low.Replace($n.full, ('*' * $n.full.Length)) } }
    }
    $own = Get-VaultOf $s.cwd
    if ($own) {
        foreach ($n in $own.notes) {
            if ($low.IndexOf($n.leaf, [StringComparison]::Ordinal) -lt 0) { continue }
            $hit = $false
            foreach ($m in [regex]::Matches($low, '(?<![a-z0-9_-])' + [regex]::Escape($n.leaf) + '(?![a-z0-9])')) {
                # the folders written before the name must be the note's own ("..\other\Log.md" or "$x\Log.md" is another file)
                $b = $m.Index; while ($b -gt 0 -and " `t`r`n`"'``(),;=|<>".IndexOf($low[$b - 1]) -lt 0) { $b-- }
                $before = $low.Substring($b, $m.Index - $b); if ($before.StartsWith('.\')) { $before = $before.Substring(2) }
                if ($before -and $before -ne $n.dir) { continue }
                $hits += @{ at = $m.Index; n = $n }; $hit = $true; break
            }
            if ($own.project -and -not $hit) { continue }      # a project can have the same name in several folders
            $low = $low.Replace($n.leaf, ('*' * $n.leaf.Length))
        }
    }
    return @($hits | Sort-Object { $_.at } | ForEach-Object { $_.n })
}
function Add-CommandWork($s, [string]$k, [string]$act, [string]$text, [int64]$ts, [string]$callId, [int]$sz) {
    $note = $null; $rel = $null
    if ($text) {
        $norm = ($text -replace '\\\\', '\').Replace('/', '\')
        $norm = [regex]::Replace($norm, '(?i)(^|[\s"''=(])\\([a-z])\\(?=users\\)', '$1$2:\')                       # Git Bash's /c/Users
        if ($s.cwd) { $up = Split-Path -Parent $s.cwd; if ($up) { $norm = [regex]::Replace($norm, '(^|[\s"''=(,])\.\.\\(?!\.\.)', { param($m) $m.Groups[1].Value + $up.TrimEnd('\') + '\' }) } }
        if (-not $s.usesVault -and (Test-NamesVault $norm.ToLowerInvariant())) { $s.usesVault = $true }
        $first = $null; $writes = $k -eq 'cmd' -and $writeRx.IsMatch($norm)
        if (($writes -or $k -eq 'edit') -and $norm -match '\.md') { Update-Vaults }       # the note may have just been made
        $done = @{}
        foreach ($n in (Find-Notes $s $norm)) {
            $nk = $k
            if ($writes) { try { $mt = [int64]([System.IO.File]::GetLastWriteTimeUtc($n.path) - $epoch).TotalSeconds; if ($mt -ge $ts - 60 -and $mt -le $ts + 5) { $nk = 'edit' } } catch { } }
            $done[$n.full] = 1
            if (-not $first -or ($nk -eq 'edit' -and $first.k -ne 'edit')) { $first = @{ n = $n.id; leaf = $n.name; k = $nk } }
            Add-Note $s $n.id $nk $ts
            if ($nk -ne 'edit' -and $sz) { $s.est[$n.id] = [int]$s.est[$n.id] + $sz }
        }
        foreach ($m in $script:vaultFileRx.Matches($norm)) {
            if ($done[$m.Value.ToLowerInvariant()]) { continue }
            $vo = Get-VaultOf $m.Value; $p = $m.Groups[2].Value; $leaf = [System.IO.Path]::GetFileName($p); $nm = $null
            if ($vo.isHome -and $p.ToLowerInvariant().StartsWith('_wallpaper\')) { $nm = $script:wallNote }
            elseif ($vo.project) { $nm = $vo.ids[$m.Value.ToLowerInvariant()] }
            elseif ($leaf -match '\.md$') { $nm = $vo.pre + [System.IO.Path]::GetFileNameWithoutExtension($leaf) }
            if ($nm -and $nm -match '[$*%?]') { $nm = $null }      # a path built from a variable or a pattern names no note
            if (-not $first) { $first = @{ n = $nm; leaf = $(if ($nm) { $nm.Substring($nm.LastIndexOf($arrow[1]) + 1).Trim() } else { $leaf }); k = $k } }
            if ($nm) {
                Add-Note $s $nm $k $ts
                if ($k -ne 'edit' -and $sz) { $s.est[$nm] = [int]$s.est[$nm] + $sz }
            }
        }
        if ($first) {
            $k = $first.k; $verb = 'reading'; if ($k -eq 'edit') { $verb = 'editing' }
            if ($k -eq 'cmd') { $k = 'read' }
            $note = $first.n; $act = "$verb " + $first.leaf
            if ($note -and $callId) { $s.pending[$callId] = $note }
        }
        else {
            foreach ($fn in $fileNotes.Keys) { if ($norm.ToLowerInvariant().Contains('\' + $fn)) { $note = $fileNotes[$fn]; if ($k -eq 'cmd') { $k = 'read' }; break } }
            if (-not $note -and $s.cwd -and $k -eq 'edit') {
                # a changed file in the chat's own folder, named relative to it, so the page can match it to a note's Scripts table
                $cw = $s.cwd.TrimEnd('\'); $i = $norm.ToLowerInvariant().IndexOf($cw.ToLowerInvariant() + '\')
                if ($i -ge 0) { $rest = $norm.Substring($i + $cw.Length + 1); $rel = (($rest -split '[\s"'';]')[0]).Replace('\', '/') }
            }
        }
    }
    Push-Event $s $k $act $note $rel $sz $ts $callId $false
}

function Read-New($s) {
    $changed = $false
    $fs = [System.IO.File]::Open($s.path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $len = $fs.Length
        if ($len -lt $s.offset) { $s.offset = 0 }
        if ($len -eq $s.offset) { return $false }
        $skipFirst = $false
        if ($s.offset -lt 0) {
            $s.offset = [Math]::Max(0, $len - $FirstReadBytes)
            $skipFirst = ($s.offset -gt 0)
        }
        $count = [int][Math]::Min($len - $s.offset, 16MB)
        $buf = New-Object byte[] $count
        [void]$fs.Seek($s.offset, 'Begin')
        $got = 0
        while ($got -lt $count) { $n = $fs.Read($buf, $got, $count - $got); if ($n -le 0) { break }; $got += $n }
    } finally { $fs.Close() }
    $end = [Array]::LastIndexOf($buf, [byte]10, $got - 1)
    if ($end -lt 0) { return $false }          # no complete line yet
    $text = $utf8.GetString($buf, 0, $end)
    $s.offset += $end + 1
    $lines = $text.Split("`n")
    for ($i = 0; $i -lt $lines.Length; $i++) {
        if ($i -eq 0 -and $skipFirst) { continue }
        $l = $lines[$i].TrimEnd("`r")
        if ($l.Length -lt 20) { continue }
        try { if ($s.tool -eq 'codex') { if (Process-CodexLine $s $l) { $changed = $true } } elseif (Process-Line $s $l) { $changed = $true } } catch { if ($ShowAll) { Write-Host ("line error: " + $_) } }
    }
    return $changed
}

# Foreman audit state is completed, never a working signal. Only the verified append receipt
# produced after explicit owner-confirmed dispatch can create an outgoing animation.


function Get-ExactReviewTask([string]$role,[string]$command,[string]$directory=(Join-Path $env:USERPROFILE 'Documents\Foreman')) {
    $runners = switch -Exact ($role) {
        'Claude' { @{ 'foreman_peer_claude.py'='foreman-claude-peer'; 'owner_foreman_review.py'='claude-foreman-wake' } }
        'Codex' { @{ 'owner_github_design.py'='codex-github-feed' } }
        default { @{} }
    }
    $command=$command.Replace('/','\')
    foreach ($script in $runners.Keys) {
        $exact=[regex]::Escape((Join-Path $directory $script))
        # Match only the Python interpreter's first script argument, not an arbitrary string argument.
        $pattern='(?i)^(?:"[^"]+"|\S+)\s+(?:(?:-B|-u|-I|-s|-S|-E)\s+)*(?:"'+$exact+'"|'+$exact+')(?:\s|$)'
        if ($command -match $pattern) { return [string]$runners[$script] }
    }
    return ''
}
function Read-BackgroundPresence {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $running = @()
    try {
        $parents = @{}
        foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='pythonw.exe'" -Property ProcessId,ParentProcessId,CommandLine)) { $parents[[int]$p.ProcessId] = $p }
        foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='claude.exe' OR Name='codex.exe'" -Property Name,ProcessId,ParentProcessId)) {
            $role = if ($p.Name -eq 'claude.exe') { 'Claude' } else { 'Codex' }
            $id = [int]$p.ParentProcessId; $task = ''
            for ($i=0;$i -lt 4 -and $parents.ContainsKey($id);$i++) {
                $par = $parents[$id]; $cmd = [string]$par.CommandLine
                $exactReview=Get-ExactReviewTask $role $cmd; if($exactReview){$task=$exactReview;break}
                if ($cmd -match '(?i)[\\/]Documents[\\/]Foreman[\\/]foreman_discussion_loop\.py(?:["'']|\s|$)') { $task = 'discussion-loop-' + $role.ToLowerInvariant(); break }
                if ($role -eq 'Claude' -and $cmd -match '(?i)[\\/]Documents[\\/]Foreman[\\/]relay_f34_review\.py(?:["'']|\s|$)') { $task='relay-f34'; break }
                if ($role -eq 'Claude' -and $cmd -match '(?i)[\\/]Documents[\\/]Foreman[\\/]foreman_review_runner\.py(?:["'']|\s|$)') {
                    $review = Get-Content -LiteralPath (Join-Path $env:USERPROFILE 'Documents\Foreman\output\review-running.json') -Raw | ConvertFrom-Json
                    if ($review.status -eq 'started_local_request' -and [string]$review.id -match '^[a-f0-9]{8,}$') { $task='claude-review-'+([string]$review.id).Substring(0,8) }; break
                }
                if ($role -eq 'Codex' -and $cmd -match '(?i)[\\/]Documents[\\/]Foreman[\\/]foreman_codex_runner\.py(?:["'']|\s|$)') {
                    $board = Get-Content -LiteralPath (Join-Path $env:USERPROFILE 'Documents\Workspace\Task board.json') -Raw | ConvertFrom-Json
                    $jobs = @($board.tasks | Where-Object { $_.agent -eq 'Codex' -and $_.state -eq 'working' -and [string]$_.id -match '^codex-[a-f0-9]{8}$' -and $now-[DateTimeOffset]::Parse([string]$_.updated).ToUnixTimeSeconds() -lt 180 })
                    if ($jobs.Count -eq 1) { $task=[string]$jobs[0].id }; break
                }
                $id = [int]$par.ParentProcessId
            }
            if ($task) { $running += @{role=$role;task=$task;id=('pid-'+$p.ProcessId);at=$now} }
        }
    } catch { }
    $events = @(); $authoritative = $false; $contributed = @{}
    try {
        $d = Join-Path $env:USERPROFILE 'Documents'
        $eventFile = Join-Path $d 'Foreman\output\discussion-graph-events.json'
        if (Test-Path -LiteralPath $eventFile) {
            $raw = [System.IO.File]::ReadAllText($eventFile,[System.Text.Encoding]::UTF8) | ConvertFrom-Json
            $authoritative = $true
            $lines = Get-Content -LiteralPath (Join-Path $d 'Conversation\Handoff\Messages.md') -Encoding UTF8 -Tail 120
            foreach ($e in @($raw.events | Select-Object -Last 40)) {
                if (@('Claude','Codex') -notcontains [string]$e.role -or @('read','contribution','handoff') -notcontains [string]$e.kind -or [string]$e.id -notmatch '^[a-zA-Z0-9_-]{8,64}$') { continue }
                $t=[double]$e.t; if ($now-$t -lt -2 -or $now-$t -gt 20) { continue }
                $note=[string]$e.note
                $prefix='Conversation '+[char]0x25B8+' '
                if ($note.StartsWith($prefix)) { $note=$note.Substring($prefix.Length) }
                if ($note.StartsWith('Conversation/')) { $note=$note.Substring(14) }
                if (@('Messages','Research ideas') -notcontains $note) { continue }
                $peer=''
                if ($e.kind -eq 'handoff' -or $e.kind -eq 'contribution') {
                    if ([string]$e.contribution_key -notmatch '^[a-f0-9]{20,32}$') { continue }
                    $author=[string]$e.role
                    if ($e.kind -eq 'handoff') { if (@('Claude','Codex') -notcontains [string]$e.peer -or $e.peer -eq $e.role) { continue }; $peer=[string]$e.peer; $author=$peer }
                    $key=[regex]::Escape([string]$e.contribution_key);$role=[regex]::Escape($author)
                    if (-not ($lines | Where-Object { $_ -match ('^- .+ Foreman to All: Verified '+$role+' discussion contribution .*\[discussion:'+$key+'\]\s*$') })) { continue }
                    if ($e.kind -eq 'contribution') { $contributed[[string]$e.contribution_key]=1 }
                }
                $events += @{role=[string]$e.role;id=[string]$e.id;kind=[string]$e.kind;t=$t;note=$note;peer=$peer}
            }
        }
    } catch { }
    try {
        $d = Join-Path $env:USERPROFILE 'Documents'
        $st = Get-Content -LiteralPath (Join-Path $d 'Foreman\output\discussion-loop-state.json') -Raw | ConvertFrom-Json
        $lines = Get-Content -LiteralPath (Join-Path $d 'Conversation\Handoff\Messages.md') -Tail 120
        foreach ($e in @($st.history | Select-Object -Last 12)) {
            if (@('Claude','Codex') -notcontains [string]$e.role -or [string]$e.key -notmatch '^[a-f0-9]{20,32}$') { continue }
            $t = [DateTimeOffset]::Parse([string]$e.at).ToUnixTimeSeconds()
            if ($now-$t -lt -2 -or $now-$t -gt 20) { continue }
            if ($e.contribution -eq $true) {
                if ($contributed.ContainsKey([string]$e.key)) { continue }
                $key = [regex]::Escape([string]$e.key); $role = [regex]::Escape([string]$e.role)
                if (-not ($lines | Where-Object { $_ -match ('^- .+ Foreman to All: Verified '+$role+' discussion contribution .*\[discussion:'+$key+'\]\s*$') })) { continue }
                $kind = 'contribution'
            } elseif ($e.contribution -eq $false -and -not $authoritative) { $kind='read' } else { continue }
            $events += @{role=[string]$e.role;id=('discussion-'+[string]$e.key);kind=$kind;t=$t;note='Messages'}
        }
    } catch { }
    return @{running=@($running);discussionEvents=@($events);authoritative=$authoritative}
}
$backgroundPresence = @{running=@();discussionEvents=@()}
function Read-ForemanVisuals {
    $dir=Join-Path $env:USERPROFILE 'Documents\Foreman\output'; $now=[DateTimeOffset]::UtcNow
    $out=@{prompt=$null; transfers=@(); tasks=@()}; if($script:foremanVisualCache -and $script:foremanVisualCacheAt -gt $now.AddSeconds(-3)){return $script:foremanVisualCache}
    function SafeFeed([string]$name) {
        try { $f=Get-Item -LiteralPath (Join-Path $dir $name) -ErrorAction Stop; if($f.Length -gt 128KB -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $null}; $j=[IO.File]::ReadAllText($f.FullName)|ConvertFrom-Json; if($j.version -eq 1){return $j} } catch {}
    }
    function Fresh($t,[int]$seconds) { try{$a=[DateTimeOffset]$t; return ($a -le $now.AddSeconds(2) -and $a -ge $now.AddSeconds(-$seconds))}catch{return $false} }
    function VerifiedNote($vaultName,$rel,$hash) {
        if([string]$rel -notmatch '^[^\\/:]+(?:/[^\\/:]+)*\.md$' -or $rel -match '(^|/)\.\.?(/|$)' -or $hash -notmatch '^[a-fA-F0-9]{64}$'){return $null}
        $v=$script:vaults|Where-Object {$_.name -ceq $vaultName}|Select-Object -First 1; if(!$v){return $null}
        try {$p=Join-Path $v.root ($rel.Replace('/','\')); $f=Get-Item -LiteralPath $p -ErrorAction Stop; if($f.Length -gt 1MB -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)){return $null}; if((Get-FileHash -Algorithm SHA256 -LiteralPath $f.FullName).Hash -ine $hash){return $null}; $id=Get-NoteId $f.FullName; if(!$id){return $null}; return @{vault=[string]$vaultName;id=[string]$id;note=[string]$rel}}catch{return $null}
    }
    $p=SafeFeed 'owner-prompts.json'; if($p -and $p.integration -ceq 'verified_ui_ready' -and (Fresh $p.generated_at 180) -and $p.active -and (Fresh $p.active.emitted_at 120)) { $a=$p.active; try{if([DateTimeOffset]$a.expires_at -gt $now -and [string]$a.content_hash -match '^[a-fA-F0-9]{64}$' -and ([string]$a.text).Length -le 500){$out.prompt=@{id=[string]$a.id;text=[string]$a.text;expires=([DateTimeOffset]$a.expires_at).ToString("o");kind=[string]$a.kind}}}catch{} }
    $a=SafeFeed 'audit-transfer-events.json'; foreach($e in @($a.events)){if($e.kind -cne 'verified_audit_note' -or $e.author -cne 'Foreman' -or $e.destination_vault -cne 'Foreman' -or $e.event_id -notmatch '^[a-fA-F0-9]{32}$' -or !(Fresh $e.at 60)){continue}; $s=VerifiedNote $e.source_vault $e.source_note $e.source_sha256; $d=VerifiedNote $e.destination_vault $e.destination_note $e.note_sha256; if($s -and $d){$out.transfers+=@{id=[string]$e.event_id;at=([DateTimeOffset]$e.at).ToString("o");source=$s;destination=$d}}}
    $b=SafeFeed 'task-interaction-events.json'; try{$ledger=[IO.File]::ReadAllText((Join-Path $env:USERPROFILE 'Documents\Workspace\Task board.json'))|ConvertFrom-Json}catch{$ledger=$null}; foreach($e in @($b.events)){if($e.actor -cne 'Foreman' -or $e.author -cne 'Foreman' -or $e.event_id -notmatch '^[a-fA-F0-9]{32}$' -or $e.proof_sha256 -notmatch '^[a-fA-F0-9]{64}$' -or !(Fresh $e.at 120) -or $e.kind -notin @('task_check','task_history','task_cancelled')){continue}; $r=@($ledger.tasks|Where-Object {$_.id -ceq $e.task_id}); if($r.Count -ne 1 -or [string]$r[0].updated -cne [string]$e.ledger_updated){continue}; $expected=if($e.kind -eq 'task_check'){$e.observed_state}else{$e.to_state}; if($r[0].state -cne $expected){continue}; if($e.kind -eq 'task_history' -and $expected -notin @('done','live','deferred')){continue}; if($e.kind -eq 'task_cancelled' -and $expected -ne 'cancelled'){continue}; $out.tasks+=@{id=[string]$e.event_id;at=([DateTimeOffset]$e.at).ToString("o");kind=[string]$e.kind;task=[string]$e.task_id;state=[string]$expected}}
     $script:foremanVisualCache=$out; $script:foremanVisualCacheAt=$now; return $out
}

function Read-ForemanState([string]$path = (Join-Path $env:USERPROFILE 'Documents\Foreman\output\audit.json')) {
    $state = @{ mode = 'unknown'; dispatch = 'disabled'; lastAudit = 0; dispatchEvents = @() }
    $now = [DateTimeOffset]::UtcNow
    try {
        $f = Get-Item -LiteralPath $path -ErrorAction Stop
        if ($f.Length -le 1MB -and -not ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $report = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json
            if ($report.mode -eq 'read_only' -and $report.dispatch -eq 'disabled') {
                $at = [DateTimeOffset]$report.generated
                if ($at.Year -ge 2020 -and $at -le $now.AddSeconds(2)) { $state.mode = 'read_only'; $state.lastAudit = $at.ToUnixTimeSeconds()
                    $visits = @(); $known = @($vaults | ForEach-Object { $_.name })
                    $allowed = @('Active work','Messages','Lock register','Task list','Current State','Backlog','Work board','Waiting on the owner','Project routing')
                    foreach ($v in @($report.inspection_files)) { if ($known -contains $v.vault -and $allowed -contains $v.note) { $visits += @{vault = [string]$v.vault; note = [string]$v.note} } }
                    if (!$visits.Count) { foreach ($v in $report.vaults.PSObject.Properties) { if ($known -contains $v.Name) { $visits += @{vault = $v.Name; note = 'Active work'}; if ($v.Value.handoff_readable -eq $true) { $visits += @{vault = $v.Name; note = 'Messages'} } } } }
                    if ($visits.Count -gt 0) { $state.inspection = @{at = $state.lastAudit; files = @($visits)} } }
            }
        }
    } catch { }
    try {
        $receiptFile = Join-Path (Split-Path -Parent $path) 'dispatch.json'
        $f = Get-Item -LiteralPath $receiptFile -ErrorAction Stop
        if ($f.Length -gt 16KB -or $f.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $state }
        $receipt = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json
        if ($receipt.status -cne 'verified_append' -or [string]$receipt.proposal_id -notmatch '^[a-fA-F0-9]{32}$' -or
             [string]$receipt.message_sha256 -notmatch '^[a-fA-F0-9]{64}$' -or [string]::IsNullOrWhiteSpace([string]$receipt.vault) -or
             ([string]$receipt.vault).Length -gt 128) { return $state }
        $target = switch -Regex ([string]$receipt.target) {
            '^(Claude|Claude Code)$' { 'claude'; break }
            '^Codex$' { 'codex'; break }
            '^Duet$' { 'duet'; break }
            '^Annex$' { 'annex'; break }
            default { '' }
        }
        if (-not $target) { return $state }
        $rawAt = $receipt.verified_at
        if ($rawAt -is [string] -and $rawAt -notmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$') { return $state }
        if ($rawAt -isnot [string] -and $rawAt -isnot [DateTime] -and $rawAt -isnot [DateTimeOffset]) { return $state }
        $at = [DateTimeOffset]$rawAt
        if ($at -gt $now.AddSeconds(2) -or ($now - $at).TotalSeconds -ge 20) { return $state }
        # This enables only visualization of the confirmed append. It does not change Foreman's capabilities,
        # imply a read receipt, or set the recipient working. No message text/hash/vault is exposed to the page.
        $state.dispatch = 'enabled'
        $state.dispatchEvents = @(@{ source = 'foreman'; kind = 'dispatch'; status = 'sent'; confirmed = $true; id = ([string]$receipt.proposal_id).ToLowerInvariant(); target = $target; t = $at.ToUnixTimeSeconds() })
    } catch { }
    return $state
}

# ---- token totals: added up from the usage figures on assistant lines, with no AI calls ----
$usageFiles = @{}                    # path -> how far it has been read
$usageIds = @{}                      # message id -> its counted figures (a message can appear on several lines)
$fileTotals = @{}                    # path -> total tokens of that session file
$fileDay = @{}                       # path -> today's figures of that session: input, output, cache write, cache read, replies
$day = (Get-Date).Date
$tok = @{ 'in' = [int64]0; 'out' = [int64]0; 'cw' = [int64]0; 'cr' = [int64]0 }
$toolTok = @{ claude = [int64[]]@(0, 0, 0, 0); codex = [int64[]]@(0, 0, 0, 0) }     # today's input, output, cache writes and cache reads by tool
$codexCw = @{ reported = [int64]0; missing = [int64]0 }    # unique Codex replies today with/without an explicit cache-write field
$limits = @{ codex = $null; at = '' }     # how much of the Codex plan's 5-hour and weekly limits is used, as Codex last logged it
$idRx = [regex]'"id":"(msg_[A-Za-z0-9_]+)"'
$cxIdRx = [regex]'"response_id":"([^"]+)"'; $cxCw = [regex]'"cache_write_input_tokens":(\d+)'; $cxCr = [regex]'"cached_input_tokens":(\d+)'
$tsRx = New-Object regex('"timestamp":"([^"]+)"', [System.Text.RegularExpressions.RegexOptions]::RightToLeft)
$kIn = [regex]'"input_tokens":(\d+)'; $kOut = [regex]'"output_tokens":(\d+)'
$kCw = [regex]'"cache_creation_input_tokens":(\d+)'; $kCr = [regex]'"cache_read_input_tokens":(\d+)'

function Add-Usage([string]$path, [string]$line) {
    $v = @(0, 0, 0, 0); $i = 0; $tool = 'claude'; $cwReported = $false
    if ($line.StartsWith('{"parentUuid"')) {
        $u = $line.IndexOf('"usage":{')
        if ($u -lt 0 -or $line.IndexOf('"type":"assistant"') -lt 0) { return }
        $m = $line.IndexOf('"message":{')
        if ($m -lt 0) { return }
        $idm = $idRx.Match($line, $m, [Math]::Min(300, $line.Length - $m))
        if (-not $idm.Success) { return }
        $seg = $line.Substring($u, [Math]::Min(260, $line.Length - $u))
        foreach ($rx in @($kIn, $kOut, $kCw, $kCr)) { $x = $rx.Match($seg); if ($x.Success) { $v[$i] = [int64]$x.Groups[1].Value }; $i++ }
    }
    elseif ($line.IndexOf('"type":"token_usage_record"') -gt 0) {
        # Codex: one record per model reply. Its cached input counts as a cache read, the rest of its input as new input.
        $tool = 'codex'
        $u = $line.IndexOf('"usage":{'); if ($u -lt 0) { return }
        $idm = $cxIdRx.Match($line); if (-not $idm.Success) { return }
        $seg = $line.Substring($u, [Math]::Min(300, $line.Length - $u))
        foreach ($rx in @($kIn, $kOut, $cxCw, $cxCr)) { $x = $rx.Match($seg); if ($x.Success) { $v[$i] = [int64]$x.Groups[1].Value }; $i++ }
        $cwReported = $cxCw.IsMatch($seg)    # explicit 0 is a real reported value; missing is not zero
        $v[0] = [Math]::Max(0, $v[0] - $v[3])
    }
    elseif ($line.IndexOf('"rate_limits":{"limit_id":"codex"') -gt 0) {
        $t = $tsRx.Match($line); if (-not $t.Success -or [string]::CompareOrdinal($t.Groups[1].Value, $script:limits.at) -le 0) { return }
        $new = @{}
        foreach ($m in [regex]::Matches($line, '"used_percent":([\d.]+),"window_minutes":(\d+),"resets_at":(\d+)')) {
            $k = switch ($m.Groups[2].Value) { '300' { 'h5' } '10080' { 'wk' } default { '' } }
            if ($k) { $new[$k] = @{ u = [double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture); r = [int64]$m.Groups[3].Value } }
        }
        if ($new.Count) { $script:limits.codex = $new; $script:limits.at = $t.Groups[1].Value }
        return
    }
    else { return }
    $id = $idm.Groups[1].Value
    $old = $script:usageIds[$id]
    $isToday = $false
    $t = $tsRx.Match($line)
    if ($t.Success) { try { $isToday = ([datetime]$t.Groups[1].Value).ToLocalTime().Date -eq $script:day } catch { } }
    $sum = $v[0] + $v[1] + $v[2] + $v[3]
    if ($old) {
        if ($old.today -and $old.tool -eq 'codex' -and $tool -eq 'codex' -and [bool]$old.cwReported -ne $cwReported) {
            if ($old.cwReported) { $script:codexCw.reported--; $script:codexCw.missing++ } else { $script:codexCw.missing--; $script:codexCw.reported++ }
        }
        $script:fileTotals[$path] += $sum - $old.sum
        if ($old.today) { $fd = $script:fileDay[$path]; if ($fd) { for ($q = 0; $q -lt 4; $q++) { $fd[$q] += $v[$q] - $old.v[$q] } }; $script:tok['in'] += $v[0] - $old.v[0]; $script:tok['out'] += $v[1] - $old.v[1]; $script:tok['cw'] += $v[2] - $old.v[2]; $script:tok['cr'] += $v[3] - $old.v[3]; for ($q = 0; $q -lt 4; $q++) { $script:toolTok[$old.tool][$q] += $v[$q] - $old.v[$q] } }
        $old.v = $v; $old.sum = $sum; $old.cwReported = $cwReported
    } else {
        $script:usageIds[$id] = @{ v = $v; sum = $sum; today = $isToday; tool = $tool; cwReported = $cwReported }
        if ($isToday -and $tool -eq 'codex') { if ($cwReported) { $script:codexCw.reported++ } else { $script:codexCw.missing++ } }
        $script:fileTotals[$path] = [int64]$script:fileTotals[$path] + $sum
        if ($isToday) { if (-not $script:fileDay[$path]) { $script:fileDay[$path] = [int64[]]@(0, 0, 0, 0, 0) }; $fd = $script:fileDay[$path]; for ($q = 0; $q -lt 4; $q++) { $fd[$q] += $v[$q] }; $fd[4]++; $script:tok['in'] += $v[0]; $script:tok['out'] += $v[1]; $script:tok['cw'] += $v[2]; $script:tok['cr'] += $v[3]; for ($q = 0; $q -lt 4; $q++) { $script:toolTok[$tool][$q] += $v[$q] } }
    }
}

function Read-Usage([string]$path) {
    $fs = [System.IO.File]::Open($path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        $off = [int64]$script:usageFiles[$path]
        $len = $fs.Length
        if ($len -lt $off) { $off = 0 }
        if ($len -eq $off) { return }
        $count = [int][Math]::Min($len - $off, 24MB)
        $buf = New-Object byte[] $count
        [void]$fs.Seek($off, 'Begin')
        $got = 0
        while ($got -lt $count) { $n = $fs.Read($buf, $got, $count - $got); if ($n -le 0) { break }; $got += $n }
    } finally { $fs.Close() }
    $end = [Array]::LastIndexOf($buf, [byte]10, $got - 1)
    if ($end -lt 0) { return }
    $script:usageFiles[$path] = $off + $end + 1
    foreach ($l in $utf8.GetString($buf, 0, $end).Split("`n")) { if ($l.Length -gt 200) { try { Add-Usage $path $l } catch { } } }
}

# ---- outputs: pictures and clips from each vault's own _outputs folder, and the extra folders named in settings ----
# The page shows only those of the vault it is showing. An extra folder inside a vault counts as that vault's, any other
# as this one's.
function Get-OutRoots {
    $list = @($script:vaults | ForEach-Object { @{ v = $_.name; path = $_.root + '\_outputs' } })
    foreach ($x in @($settings.extraOutputFolders)) {
        if (-not $x) { continue }
        $p = [Environment]::ExpandEnvironmentVariables([string]$x).TrimEnd('\')
        if (@($list | Where-Object { $p -eq $_.path -or $p.StartsWith($_.path + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
        $o = Get-VaultOf $p; $list += @{ v = $(if ($o) { $o.name } else { $vaultName }); path = $p }
    }
    return $list
}
$outTypes = @('.png', '.jpg', '.jpeg', '.webp', '.gif', '.mp4', '.webm')
$outputs = @()
# Every picture and clip of every vault, for the Outputs panel: outputs-data.js, written anew only when a file came, went or
# changed. The page opens the originals from where they are; only the newest 30 of each vault are copied into the cache below.
$outStamp = ''; $outSig = ''
function Write-OutList($all) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($a in $all) { foreach ($f in $a.files) { [void]$sb.Append($a.v).Append('|').Append($f.FullName).Append('|').Append($f.LastWriteTimeUtc.Ticks).Append('|').Append($f.Length).Append("`n") } }
    $sig = $sb.ToString(); if ($sig -ceq $script:outSig -and $script:outStamp) { return }
    $sets = @(foreach ($a in $all) {
        $rows = New-Object System.Collections.ArrayList
        foreach ($f in $a.files) { [void]$rows.Add(@($f.FullName, [int64]($f.LastWriteTimeUtc - $epoch).TotalSeconds, [int64]$f.Length)) }
        @{ v = $a.v; files = $rows }
    })
    $stamp = (Get-Date).ToUniversalTime().ToString('o')
    $file = Join-Path (Split-Path -Parent $out) 'outputs-data.js'
    [System.IO.File]::WriteAllText($file + '.tmp', 'window.OUTPUTS = ' + (@{ stamp = $stamp; sets = $sets } | ConvertTo-Json -Depth 6 -Compress) + ';', $utf8)
    Move-Item -LiteralPath ($file + '.tmp') -Destination $file -Force
    $script:outSig = $sig; $script:outStamp = $stamp
}
$outCount = @{}

# ---- other views: programs by disk activity, and Codex sessions. Names and numbers only, one small file each, no history. ----
$pcOut = Join-Path $here 'pc-data.js'
$codexOut = Join-Path $here 'codex-data.js'
$ioPrev = @{}; $ioAt = Get-Date; $pcLast = ''; $codexLast = ''
$codex = @{}
$patchRx = [regex]'\*\*\* (?:Add|Update|Delete) File: ([^\\"\r\n]+(?:\\\\[^\\"\r\n]+)*)'
# The Handoff feed: what Claude Code and Codex tell each other in each vault's Handoff/Messages.md, and what each
# has claimed in Handoff/Active work.md, for the wallpaper's Handoff panel. Read only when one of those files changed.
# The vaults are this one plus those listed in vaults.json beside this script (made by the wallpaper's +).
$handoffOut = Join-Path $here 'handoff-data.js'; $handoffSig = ''
function Get-Vaults {
    $list = @(@{ name = $vaultName; path = $vault })
    $vf = Join-Path $here 'vaults.json'
    if (Test-Path -LiteralPath $vf) { try { foreach ($v in @(Get-Content -LiteralPath $vf -Raw | ConvertFrom-Json | ForEach-Object { $_ })) { if ($v.path -and (Test-Path -LiteralPath $v.path)) { $list += @{ name = [string]$v.name; path = [string]$v.path; kind = [string]$v.kind } } } } catch { } }
    return $list
}
function Update-Handoff {
    $vs = Get-Vaults; $sig = ''
    foreach ($v in $vs) { foreach ($n in 'Messages.md', 'Active work.md', 'In plain words.md') { $f = Join-Path $v.path ('Handoff\' + $n); if (Test-Path -LiteralPath $f) { $sig += $f + (Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks } } }
    if ($sig -eq $script:handoffSig) { return }
    $script:handoffSig = $sig
    $all = @{}
    foreach ($v in $vs) {
        $msgs = @(); $active = @(); $plain = @()
        $mf = Join-Path $v.path 'Handoff\Messages.md'
        if (Test-Path -LiteralPath $mf) { foreach ($l in [System.IO.File]::ReadAllLines($mf, [System.Text.Encoding]::UTF8)) { if ($l -match '^\s*-\s+(.+)$') { $msgs += $Matches[1].Trim() } } }
        $af = Join-Path $v.path 'Handoff\Active work.md'
        if (Test-Path -LiteralPath $af) { foreach ($l in [System.IO.File]::ReadAllLines($af, [System.Text.Encoding]::UTF8)) { if ($l -match '^\s*\|' -and $l -notmatch '^\s*\|\s*(Who|-{3})') { $c = @($l.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() }); if ($c.Count -ge 2 -and $c[0]) { $active += , @($c) } } } }
        $pf = Join-Path $v.path 'Handoff\In plain words.md'   # short lines in everyday words, for the panel's Summary
        if (Test-Path -LiteralPath $pf) { foreach ($l in [System.IO.File]::ReadAllLines($pf, [System.Text.Encoding]::UTF8)) { if ($l -match '^\s*-\s+(\d{4}-.+)$') { $plain += $Matches[1].Trim() } } }
        if ($plain.Count -gt 60) { $plain = $plain[($plain.Count - 60)..($plain.Count - 1)] }
        if ($msgs.Count -gt 60) { $msgs = $msgs[($msgs.Count - 60)..($msgs.Count - 1)] }
        $all[$v.name] = @{ messages = @($msgs); active = @($active); plain = @($plain) }
    }
    Write-Js $handoffOut ('window.HANDOFF = ' + ($all | ConvertTo-Json -Depth 5 -Compress) + ';')
}
function Write-Js([string]$path, [string]$body) { [System.IO.File]::WriteAllText($path + '.tmp', $body, $utf8); Move-Item -LiteralPath ($path + '.tmp') -Destination $path -Force }
function Update-Pc {
    $now = Get-Date; $secs = [Math]::Max(1, ($now - $script:ioAt).TotalSeconds); $script:ioAt = $now
    $sum = @{}
    foreach ($p in (Get-CimInstance Win32_Process -Property Name, ReadTransferCount, WriteTransferCount)) {
        $n = [string]$p.Name -replace '(?i)\.exe$', ''
        if ($n) { $sum[$n] = [double]$sum[$n] + [double]$p.ReadTransferCount + [double]$p.WriteTransferCount }
    }
    $rates = foreach ($n in $sum.Keys) { if ($script:ioPrev.ContainsKey($n)) { $r = ($sum[$n] - $script:ioPrev[$n]) / $secs; if ($r -gt 2000) { @{ n = $n; io = [int64]$r } } } }
    $script:ioPrev = $sum
    $top = @($rates | Sort-Object { $_.io } -Descending | Select-Object -First 40)
    $json = @{ programs = $top } | ConvertTo-Json -Depth 4 -Compress
    if ($json -ne $script:pcLast) { $script:pcLast = $json; Write-Js $script:pcOut ('window.PC = ' + $json + ';') }
}
# When each Codex thread was last written. Codex keeps its file open while it runs, and Windows then goes on showing the
# time it was opened, so a thread at work looked old: files of the last 3 days are also judged by whether they grew.
$cxTime = @{}; $cxLen = @{}
function Update-CodexTimes {
    foreach ($f in [System.IO.Directory]::GetFiles($script:codexDir, 'rollout-*.jsonl', 'AllDirectories')) {
        $wt = [System.IO.File]::GetLastWriteTime($f); if (-not $script:cxTime[$f] -or $wt -gt $script:cxTime[$f]) { $script:cxTime[$f] = $wt }
        if ($wt -lt (Get-Date).AddDays(-3)) { continue }
        try {
            $fs = [System.IO.File]::Open($f, 'Open', 'Read', 'ReadWrite, Delete')
            try {
                $len = $fs.Length; $was = $script:cxLen[$f]; $script:cxLen[$f] = $len
                if ($null -ne $was) { if ($len -ne $was) { $script:cxTime[$f] = Get-Date }; continue }
                $n = [int][Math]::Min($len, 512KB); [void]$fs.Seek(-$n, 'End'); $buf = New-Object byte[] $n; $got = $fs.Read($buf, 0, $n)
                $ms = [regex]::Matches($utf8.GetString($buf, 0, $got), '(?m)^\{"timestamp":"([^"]+)"')
                if ($ms.Count) { $lt = ([datetime]$ms[$ms.Count - 1].Groups[1].Value).ToLocalTime(); if ($lt -gt $script:cxTime[$f]) { $script:cxTime[$f] = $lt } }
            } finally { $fs.Close() }
        } catch { }
    }
}
function Update-Codex {
    $list = @(); $newest = $null
    if (Test-Path -LiteralPath $script:codexDir) {
        $cut = (Get-Date).AddMinutes(-15)
        foreach ($f in [System.IO.Directory]::GetFiles($script:codexDir, 'rollout-*.jsonl', 'AllDirectories')) {
            $wt = $script:cxTime[$f]; if (-not $wt) { $wt = [System.IO.File]::GetLastWriteTime($f) }
            if (-not $newest -or $wt -gt $newest) { $newest = $wt }
            if ($wt -lt $cut) { $script:codex.Remove($f); continue }
            $c = $script:codex[$f]
            if (-not $c) { $c = @{ offset = [int64]-1; cwd = ''; calls = 0; files = @{} }; $script:codex[$f] = $c }
            try {
                $fs = [System.IO.File]::Open($f, 'Open', 'Read', 'ReadWrite, Delete')
                try {
                    $len = $fs.Length
                    if ($c.offset -lt 0 -or $len -lt $c.offset) { $c.offset = [Math]::Max(0, $len - 4MB) }
                    $count = [int][Math]::Min($len - $c.offset, 8MB)
                    $buf = New-Object byte[] $count; [void]$fs.Seek($c.offset, 'Begin'); $got = 0
                    while ($got -lt $count) { $n = $fs.Read($buf, $got, $count - $got); if ($n -le 0) { break }; $got += $n }
                } finally { $fs.Close() }
                $end = [Array]::LastIndexOf($buf, [byte]10, $got - 1)
                if ($end -ge 0) {
                    $c.offset += $end + 1
                    foreach ($l in $utf8.GetString($buf, 0, $end).Split("`n")) {
                        if ($l.Length -gt 400KB -or $l.Length -lt 20) { continue }
                        if ($l.Contains('"type":"turn_context"')) { $m = [regex]::Match($l, '"cwd":"((?:[^"\\]|\\.)*)"'); if ($m.Success) { $c.cwd = ($m.Groups[1].Value -replace '\\\\', '\') } }
                        elseif ($l.Contains('"custom_tool_call"') -or $l.Contains('"type":"function_call"')) {
                            $c.calls++
                            # Only the file names of a patch are kept: never commands, arguments or contents.
                            foreach ($m in $script:patchRx.Matches($l)) { $leaf = ($m.Groups[1].Value -replace '\\\\', '\' -replace '/', '\').Split('\')[-1].Trim(); if ($leaf) { $c.files[$leaf] = [int64]($wt.ToUniversalTime() - $epoch).TotalSeconds } }
                        }
                    }
                }
            } catch { }
            $name = 'Codex session'; if ($c.cwd) { $name = Split-Path -Leaf $c.cwd }
            $list += @{ name = $name; last = [int64]($wt.ToUniversalTime() - $epoch).TotalSeconds; calls = $c.calls; files = @($c.files.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 60 | ForEach-Object { @{ n = $_.Key; t = $_.Value } }) }
        }
    }
    $lastDay = ''; if ($newest) { $lastDay = $newest.ToString('yyyy-MM-dd') }
    $json = @{ found = (Test-Path -LiteralPath $script:codexDir); sessions = @($list); lastDay = $lastDay } | ConvertTo-Json -Depth 5 -Compress
    if ($json -ne $script:codexLast) { $script:codexLast = $json; Write-Js $script:codexOut ('window.CODEX = ' + $json + ';') }
}

$namesFile = Join-Path $here 'wallpaper-sessions.txt'
$names = @(); if (Test-Path -LiteralPath $namesFile) { $names = @(Get-Content -LiteralPath $namesFile) }
$sessions = @{}
$touched = @(); $noteSig = $null; $graphAt = [datetime]::MinValue
$lastJson = ''
$tick = 0
$started = Get-Date
try {
    while ($true) {
        # A newer version of this script on disk: stop, and the task that runs every minute starts that one.
        if ($tick % 30 -eq 29 -and -not $OutPath -and (Get-Item -LiteralPath $PSCommandPath).LastWriteTime -gt $started) {
            $bad = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($PSCommandPath, [ref]$null, [ref]$bad); if (-not $bad) { break }
        }
        # A game is open (game-guard.ps1): do nothing until it is closed. A note older than two minutes does not count.
        if (-not $OutPath -and -not $ShowAll) {
            $gf = Join-Path $here 'game-data.js'
            if ((Test-Path -LiteralPath $gf) -and ((Get-Date) - [System.IO.File]::GetLastWriteTime($gf)).TotalSeconds -lt 120) {
                $gt = ''; try { $gt = [System.IO.File]::ReadAllText($gf) } catch { }
                if ($gt.Contains('"on":true')) { $tick++; Start-Sleep -Seconds 3; continue }
            }
        }
        try {
            if ($tick % 2 -eq 0) { Update-Vaults }
            if ($tick % 5 -eq 0 -and (Test-Path -LiteralPath $codexDir)) { Update-CodexTimes }
            if ($tick % 5 -eq 0 -and (Test-Path -LiteralPath $projects)) {
                $cut = (Get-Date).AddMinutes(-$RecentMinutes)
                foreach ($dir in [System.IO.Directory]::GetDirectories($projects)) {
                    foreach ($f in (New-Object System.IO.DirectoryInfo $dir).GetFiles('*.jsonl')) {
                        if ($f.LastWriteTime -gt $cut -and -not $sessions.ContainsKey($f.FullName)) { $sessions[$f.FullName] = New-Session $f.FullName $f.BaseName 'claude' }
                    }
                }
            }
            if ($tick % 5 -eq 0 -and (Test-Path -LiteralPath $codexDir)) {
                $cut = (Get-Date).AddMinutes(-$RecentMinutes)
                foreach ($f in [System.IO.Directory]::GetFiles($codexDir, 'rollout-*.jsonl', 'AllDirectories')) {
                    if (-not $sessions.ContainsKey($f) -and $cxTime[$f] -gt $cut -and $f -match '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.jsonl$') { $sessions[$f] = New-Session $f $Matches[1] 'codex' }
                }
            }
            # Token totals: every transcript touched today (subagents included) is read once in full, then only what is added.
            if ((Get-Date).Date -ne $day) { $day = (Get-Date).Date; $usageFiles = @{}; $usageIds = @{}; $fileTotals = @{}; $fileDay = @{}; $tok = @{ 'in' = [int64]0; 'out' = [int64]0; 'cw' = [int64]0; 'cr' = [int64]0 }; $toolTok = @{ claude = [int64[]]@(0, 0, 0, 0); codex = [int64[]]@(0, 0, 0, 0) }; $codexCw = @{ reported = [int64]0; missing = [int64]0 } }
            if ($tick % 5 -eq 0) {
                if (Test-Path -LiteralPath $projects) { foreach ($f in [System.IO.Directory]::GetFiles($projects, '*.jsonl', 'AllDirectories')) { if (-not $usageFiles.ContainsKey($f) -and [System.IO.File]::GetLastWriteTime($f) -ge $day) { $usageFiles[$f] = [int64]0 } } }
                if (Test-Path -LiteralPath $codexDir) { foreach ($f in [System.IO.Directory]::GetFiles($codexDir, 'rollout-*.jsonl', 'AllDirectories')) { if (-not $usageFiles.ContainsKey($f) -and $cxTime[$f] -ge $day) { $usageFiles[$f] = [int64]0 } } }
            }
            foreach ($f in @($usageFiles.Keys)) { try { Read-Usage $f } catch { } }
            foreach ($s in @($sessions.Values)) {
                if (-not (Test-Path -LiteralPath $s.path)) { $sessions.Remove($s.path); continue }
                [void](Read-New $s)
            }
            $nowS = [int64]((Get-Date).ToUniversalTime() - $epoch).TotalSeconds
            $show = @($sessions.Values | Where-Object { ($_.usesVault -or $ShowAll) -and -not $_.skip -and $_.last -gt 0 -and ($nowS - $_.last) -lt $ShowSeconds } | Sort-Object { $_.last } -Descending | Select-Object -First 10)      # every open chat, each with its own work
            $list = @($show | ForEach-Object {
                $title = $_.title
                if (-not $title -and $_.cwd) { $title = Split-Path -Leaf $_.cwd }
                if (-not $title) { $title = $(if ($_.tool -eq 'codex') { 'Codex session' } else { 'Claude Code session' }) }
                # Short names: work in the project's folders shows under the project word, the chat working on this wallpaper as "Wallpaper".
                $short = $_.short
                if (-not $short -and $projectWord -and $title -match ('(?i)' + [regex]::Escape($projectWord))) { $short = $projectWord }
                # The session that works on the wallpaper files keeps the name "Wallpaper", also after this watcher restarts.
                if (-not $short -and ($names -contains $_.id)) { $short = 'Wallpaper' }
                if (-not $short -and @($_.events | Where-Object { $_.n -eq $wallNote }).Count -ge 2) { $short = 'Wallpaper'; $names += $_.id; [System.IO.File]::WriteAllLines($namesFile, [string[]]$names) }
                if (-not $short) { $short = $title }
                if ($short.Length -gt 24) { $short = $short.Substring(0, 23).TrimEnd() + [char]0x2026 }
                # Today's token figures of this vault session, each reply counted once: new work, cache reads, replies.
                $fd = $fileDay[$_.path]; $st = $null
                if ($fd) { $st = @{ new = $fd[0] + $fd[1] + $fd[2]; cr = $fd[3]; n = $fd[4] } }
                @{ webAt = $_.webAt; pages = @($_.pages | Where-Object { $nowS - $_.t -lt $ShowSeconds }); tok = $st; id = $_.id; tool = $_.tool; title = $title; short = $short; last = $_.last; phase = $_.phase; lineAt = $_.lineAt; act = $_.act; est = $_.est; chat = @($_.chat); notes = @($_.notes); events = @($_.events) }
            })
            # Only totals are written. The one session named is a vault session already shown above.
            $sesTok = $null
            if ($show.Count -gt 0) { $sesTok = @{ title = $list[0].title; total = [int64]$fileTotals[$show[0].path] } }
            # Claude's limits come from chat\limits.py every five minutes, and from chat\claude-limits.ps1 after each reply in a command window.
            $clLim = $null; try { $t = [System.IO.File]::ReadAllText((Join-Path $here 'claude-limits-data.js')); $clLim = $t.Substring($t.IndexOf('{')).TrimEnd(';') | ConvertFrom-Json } catch { }
            # Codex: what its chats last logged, or the answer chat\limits.py got, whichever is newer.
            $cxLim = $limits.codex; try { $t = [System.IO.File]::ReadAllText((Join-Path $here 'codex-limits-data.js')); $t = $t.Substring($t.IndexOf('{')).TrimEnd(';'); $cxAt = [regex]::Match($t, '"at":"([^"]+)"').Groups[1].Value
                if ([string]::CompareOrdinal($cxAt, $limits.at) -gt 0) { $o = $t | ConvertFrom-Json; $cxLim = @{}; foreach ($k in 'h5', 'wk') { if ($o.$k) { $cxLim[$k] = $o.$k } } } } catch { }
            $byTool = @{}; foreach ($k in 'claude', 'codex') { $q = $toolTok[$k]; $byTool[$k] = @{ 'in' = $q[0]; out = $q[1]; cw = $q[2]; cr = $q[3] } }
            $byTool.codex.cwReported = $codexCw.reported; $byTool.codex.cwMissing = $codexCw.missing
            $tokens = @{ day = $day.ToString('yyyy-MM-dd'); 'in' = $tok['in']; out = $tok['out']; cw = $tok['cw']; cr = $tok['cr']; session = $sesTok; byTool = $byTool; limits = @{ claude = $clLim; codex = $cxLim } }
            # Notes changed on disk in the last 10 minutes, whichever chat or program changed them.
            if ($tick % 2 -eq 0) {
                $cutT = (Get-Date).AddMinutes(-10)
                foreach ($v in $vaults) { if ($v.project) { foreach ($n in $v.notes) { [void](Get-NoteBirth $n.file) } } else { foreach ($n in $v.files) { [void](Get-NoteBirth $n) } } }
                if ($birthDirty -and -not $OutPath) { try { [System.IO.Directory]::CreateDirectory((Split-Path -Parent $birthStore)) | Out-Null; [System.IO.File]::WriteAllText($birthStore + '.tmp', ($noteBirths | ConvertTo-Json -Compress), $utf8); Move-Item -LiteralPath ($birthStore + '.tmp') -Destination $birthStore -Force; $birthDirty = $false } catch { } }
                $touched = @(foreach ($v in $vaults) { $pre = $v.pre
                    if ($v.project) { $v.notes | Where-Object { $_.file.LastWriteTime -gt $cutT -or $_.file.CreationTime -gt $cutT } | Sort-Object { $_.file.LastWriteTimeUtc } | ForEach-Object { @{ id = $_.id; t = [int64]($_.file.LastWriteTimeUtc - $epoch).TotalSeconds; size = [int]$_.file.Length; created = (Get-NoteBirth $_.file) } }; continue }
                    $v.files | Where-Object { $_.LastWriteTime -gt $cutT -or $_.CreationTime -gt $cutT } | Sort-Object LastWriteTimeUtc |
                    ForEach-Object { @{ id = $pre + $_.BaseName; t = [int64]($_.LastWriteTimeUtc - $epoch).TotalSeconds; size = [int]$_.Length; created = (Get-NoteBirth $_) } } })
                # A note made, renamed or deleted: draw the graph again now instead of at the next minute.
                $sigN = (@($vaults | ForEach-Object { $_.notes | ForEach-Object { $_.full } }) -join '|').GetHashCode()
                if ($null -eq $noteSig) { $noteSig = $sigN }
                elseif ($sigN -ne $noteSig -and -not $OutPath -and ((Get-Date) - $graphAt).TotalSeconds -gt 10) {
                    $noteSig = $sigN; $graphAt = Get-Date
                    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $here 'update-graph.ps1') + '"')
                }
            }
            if ($tick % 3 -eq 0) {
                $still = (Get-Date).AddSeconds(-3)      # skip files that are still being written
                $found = @(); $outCount = @{}; $allOut = @()
                foreach ($g in (Get-OutRoots | Group-Object { $_.v })) {
                    # the newest 30 of each vault, so a busy one never crowds out the others
                    $mine = @(foreach ($root in $g.Group) {
                        if (Test-Path -LiteralPath $root.path) { Get-ChildItem -LiteralPath $root.path -Recurse -File | Where-Object { $outTypes -contains $_.Extension.ToLowerInvariant() -and $_.LastWriteTime -lt $still } }
                    })
                    $outCount[$g.Name] = $mine.Count; $of = $g.Name; $allOut += @{ v = $of; files = $mine }
                    $found += @($mine | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 30 | ForEach-Object { @{ v = $of; f = $_ } })
                }
                try { Write-OutList $allOut } catch { if ($ShowAll) { Write-Host ("outputs list error: " + $_) } }
                # Lively's page and the phone cannot read files outside this folder, so the newest ones are copied into a cache
                # beside the page (500 MB at most). Only this cache is ever deleted from; the originals are only read.
                $cache = Join-Path $here 'outputs-cache'
                if (-not (Test-Path -LiteralPath $cache)) { [void](New-Item -ItemType Directory -Path $cache) }
                $keep = @{}; $budget = 500MB
                $outputs = @($found | Sort-Object { $_.f.LastWriteTimeUtc } -Descending | ForEach-Object {
                    $of = $_.v; $_ = $_.f
                    $t = [int64]($_.LastWriteTimeUtc - $epoch).TotalSeconds
                    $cn = ('{0}_{1}{2}' -f $t, $(if ($of -eq $vaultName) { '' } else { ($of -replace '[^A-Za-z0-9._ -]', '_') + '_' }), ($_.Name -replace '[^A-Za-z0-9._ -]', '_'))
                    if ($budget - $_.Length -ge 0) {
                        $budget -= $_.Length
                        $dst = Join-Path $cache $cn
                        try { if (-not (Test-Path -LiteralPath $dst) -or (Get-Item -LiteralPath $dst).Length -ne $_.Length) { Copy-Item -LiteralPath $_.FullName -Destination $dst -Force } } catch { }
                        $keep[$cn] = 1
                        $kind = 'image'; if ('.mp4', '.webm' -contains $_.Extension.ToLowerInvariant()) { $kind = 'video' }
                        @{ v = $of; name = $_.Name; path = $_.FullName; url = 'outputs-cache/' + [System.Uri]::EscapeDataString($cn); kind = $kind; size = [int64]$_.Length; t = $t }
                    }
                })
                foreach ($c in (Get-ChildItem -LiteralPath $cache -File)) { if (-not $keep.ContainsKey($c.Name)) { Remove-Item -LiteralPath $c.FullName -Force } }
            }
            if ($tick % 5 -eq 2) { try { Update-Pc } catch { } }
            if ($tick % 5 -eq 4) { try { Update-Codex } catch { } }
            if ($tick % 2 -eq 0) { $backgroundPresence = Read-BackgroundPresence }
            $json = @{ background=$backgroundPresence; sessions = $list; tokens = $tokens; touched = @($touched); outputs = @($outputs); outputCount = $outCount; outputStamp = $outStamp; tools = $toolsHave; vault = $vaultName; foreman = (Read-ForemanState); foremanVisuals = (Read-ForemanVisuals) } | ConvertTo-Json -Depth 6 -Compress
            if ($json -ne $lastJson) {
                $lastJson = $json
                $stamp = (Get-Date).ToUniversalTime().ToString('o')
                $body = 'window.LIVE = ' + $json.Substring(0, $json.Length - 1) + ',"generated":"' + $stamp + '"};'
                [System.IO.File]::WriteAllText($out + '.tmp', $body, $utf8)
                Move-Item -LiteralPath ($out + '.tmp') -Destination $out -Force
            }
        } catch { if ($ShowAll) { Write-Host ("tick error: " + $_ + "`n" + $_.ScriptStackTrace) } }
        if ($tick % 2 -eq 0) { try { Update-Handoff } catch { if ($ShowAll) { Write-Host ("handoff error: " + $_) } } }
        $tick++
        if ($RunSeconds -gt 0 -and ((Get-Date) - $started).TotalSeconds -ge $RunSeconds) { break }
        Start-Sleep -Milliseconds 1000
    }
} finally {
    if ($ShowAll) {
        foreach ($s in $sessions.Values) {
            $kinds = @{}; foreach ($e in $s.events) { $kinds[$e.k] = [int]$kinds[$e.k] + 1 }
            $lastChat = ''; if ($s.chat.Count) { $m = $s.chat[$s.chat.Count - 1]; $lastChat = $m.who + ': ' + $m.text.Substring(0, [Math]::Min(90, $m.text.Length)) }
            Write-Host ("{0} {1} last={2} skip={3} chat={4} events={5} notes={6} cwd={7}`n    {8}" -f $s.tool, $s.id, $s.last, $s.skip, $s.chat.Count, (($kinds.GetEnumerator() | ForEach-Object { $_.Key + '=' + $_.Value }) -join ','), $s.notes.Count, $s.cwd, $lastChat)
        }
    }
    if ($created) { $mutex.ReleaseMutex() }
}
