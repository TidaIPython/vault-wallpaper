# Scans the vault's notes and writes graph-data.js for the wallpaper page (index.html).
# Reads only this vault folder. Sends nothing anywhere. Run every minute by the scheduled task (run-hidden.vbs).
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$vault = Split-Path -Parent $here
# Keep the game watcher running (it exits at once if it already is), and do nothing more while a game is open.
$guard = Join-Path $here 'game-guard.ps1'
if (Test-Path -LiteralPath $guard) { try { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $guard + '"') } catch { } }
$gf = Join-Path $here 'game-data.js'
if ((Test-Path -LiteralPath $gf) -and ((Get-Date) - (Get-Item -LiteralPath $gf).LastWriteTime).TotalSeconds -lt 120) {
    $gt = ''; try { $gt = [System.IO.File]::ReadAllText($gf) } catch { }
    if ($gt.Contains('"on":true')) { exit 0 }
}
# How much of the 5-hour and weekly limits is used: asked every five minutes, without using tokens (chat\limits.py).
$lc = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\limits-asked.txt'
if (-not (Test-Path -LiteralPath $lc) -or ((Get-Date) - (Get-Item -LiteralPath $lc).LastWriteTime).TotalSeconds -gt 285) {
    try { [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $lc)); [System.IO.File]::WriteAllText($lc, ''); Start-Process python -WindowStyle Hidden -ArgumentList ('-B "' + (Join-Path $here 'chat\limits.py') + '"') } catch { }
}
# Pictures and clips made outside the vault go into its _outputs folder, for the folders named in settings.json (collect-outputs.py).
$cc = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\outputs-collected.txt'
if (-not (Test-Path -LiteralPath $cc) -or ((Get-Date) - (Get-Item -LiteralPath $cc).LastWriteTime).TotalSeconds -gt 585) {
    try { [System.IO.File]::WriteAllText($cc, ''); Start-Process python -WindowStyle Hidden -ArgumentList ('-B "' + (Join-Path $here 'collect-outputs.py') + '"') } catch { }
}
# A new line in Handoff/Messages.md that names another assistant wakes that one, a few times a day (chat\ask.py --wake).
$mf = Join-Path $vault 'Handoff\Messages.md'; $wf = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\ask\wake.json'
if ((Test-Path -LiteralPath $mf) -and -not (Test-Path -LiteralPath (Join-Path $here 'wake-off.txt')) -and (-not (Test-Path -LiteralPath $wf) -or (Get-Item -LiteralPath $mf).LastWriteTime -gt (Get-Item -LiteralPath $wf).LastWriteTime)) {
    try { Start-Process python -WindowStyle Hidden -ArgumentList ('"' + (Join-Path $here 'chat\ask.py') + '" --wake') } catch { }
}
# The vault's name, from settings.json beside this script when there is one, otherwise the folder's name.
$settings = $null
$settingsFile = Join-Path $here 'settings.json'
if (Test-Path -LiteralPath $settingsFile) { try { $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json } catch { $settings = $null } }
$vaultName = [string]$settings.vaultName; if (-not $vaultName) { $vaultName = Split-Path -Leaf $vault }
$out = Join-Path $here 'graph-data.js'
$utf8 = New-Object System.Text.UTF8Encoding $false
$epoch = [datetime]'1970-01-01'

$files = Get-ChildItem -LiteralPath $vault -Recurse -Filter *.md -File |
    Where-Object { $_.FullName -notmatch '\\(Templates|_tools|_wallpaper|_outputs|\.obsidian|\.trash)\\' } |
    Sort-Object FullName

$index = @{}
$nodes = New-Object System.Collections.ArrayList
$texts = New-Object System.Collections.ArrayList
foreach ($f in $files) {
    $id = $f.BaseName
    if ($index.ContainsKey($id)) { continue }
    $rel = $f.FullName.Substring($vault.Length + 1)
    $parts = $rel -split '\\'
    $group = 'top'
    if ($parts.Length -gt 1) { $group = $parts[0] }
    $index[$id] = $nodes.Count
    [void]$nodes.Add(@{ id = $id; g = $group; m = [int64](($f.LastWriteTimeUtc - $epoch).TotalSeconds); s = [int]$f.Length })
    [void]$texts.Add([System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8))
}

$rx = [regex]'\[\[([^\]\|#]+)'
function Get-Targets([string]$text) {
    $seen = @{}
    $list = New-Object System.Collections.ArrayList
    foreach ($m in $rx.Matches($text)) {
        $t = $m.Groups[1].Value.Trim()
        if ($index.ContainsKey($t) -and -not $seen.ContainsKey($t)) { $seen[$t] = 1; [void]$list.Add($t) }
    }
    return ,$list
}

$links = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt $nodes.Count; $i++) {
    foreach ($t in (Get-Targets $texts[$i])) {
        $j = $index[$t]
        if ($j -ne $i) { [void]$links.Add(@($i, $j)) }
    }
}

# Text of each note, for the window that opens when a dot is clicked. Rewritten only when a note changed.
$notesOut = Join-Path $here 'notes-data.js'
$newest = ($files | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
if (-not (Test-Path -LiteralPath $notesOut) -or $newest -gt (Get-Item -LiteralPath $notesOut).LastWriteTimeUtc) {
    $map = @{}
    for ($i = 0; $i -lt $nodes.Count; $i++) {
        $t = [string]$texts[$i]
        if ($t.Length -gt 20000) { $t = $t.Substring(0, 20000) + "`n[cut here; open the note in Obsidian for the rest]" }
        $map[$nodes[$i].id] = $t
    }
    [System.IO.File]::WriteAllText($notesOut + '.tmp', 'window.NOTES = ' + ($map | ConvertTo-Json -Compress) + ';', $utf8)
    Move-Item -LiteralPath ($notesOut + '.tmp') -Destination $notesOut -Force
}

$session = $null
$latest = $files | Where-Object { $_.Directory.Name -eq 'Sessions' -and $_.BaseName -match '^\d{4}-\d{2}-\d{2}' } |
    Sort-Object BaseName -Descending | Select-Object -First 1
if ($latest) {
    $text = [System.IO.File]::ReadAllText($latest.FullName, [System.Text.Encoding]::UTF8)
    $r = $text.IndexOf('## Read')
    $c = $text.IndexOf('## Changed')
    $readText = ''
    $changedText = ''
    if ($r -ge 0 -and $c -gt $r) { $readText = $text.Substring($r, $c - $r); $changedText = $text.Substring($c) }
    elseif ($r -ge 0) { $readText = $text.Substring($r) }
    elseif ($c -ge 0) { $changedText = $text.Substring($c) }
    $session = @{
        name    = $latest.BaseName
        read    = @((Get-Targets $readText))
        changed = @((Get-Targets $changedText))
    }
}

# Which code file belongs to which Systems note: taken from the Scripts tables in those notes, nothing guessed.
$epoch = [datetime]'1970-01-01'
$scripts = @{}
$rowRx = [regex]'(?m)^\|\s*`([^`|]+\.luau?)`\s*\|'
for ($i = 0; $i -lt $nodes.Count; $i++) {
    if ($nodes[$i].g -ne 'Systems') { continue }
    foreach ($m in $rowRx.Matches([string]$texts[$i])) { $scripts[$m.Groups[1].Value.Trim().Replace('\', '/').ToLowerInvariant()] = $nodes[$i].id }
}

# Session notes written in the last 20 minutes (by file time): this is how chats that run in the cloud show up.
$recent = New-Object System.Collections.ArrayList
$cut = (Get-Date).ToUniversalTime().AddMinutes(-20)
foreach ($f in ($files | Where-Object { $_.Directory.Name -eq 'Sessions' -and $_.BaseName -match '^\d{4}-\d{2}-\d{2}' -and $_.LastWriteTimeUtc -gt $cut } | Sort-Object LastWriteTimeUtc)) {
    $text = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
    $r = $text.IndexOf('## Read'); $c = $text.IndexOf('## Changed')
    $readText = ''; $changedText = ''
    if ($r -ge 0 -and $c -gt $r) { $readText = $text.Substring($r, $c - $r); $changedText = $text.Substring($c) }
    elseif ($r -ge 0) { $readText = $text.Substring($r) }
    elseif ($c -ge 0) { $changedText = $text.Substring($c) }
    [void]$recent.Add(@{ name = $f.BaseName; t = [int64](($f.LastWriteTimeUtc - $epoch).TotalSeconds); read = @((Get-Targets $readText)); changed = @((Get-Targets $changedText)) })
}

$data = @{
    name      = $vaultName
    recent    = @($recent)
    scripts   = $scripts
    generated = (Get-Date).ToUniversalTime().ToString('s') + 'Z'
    nodes     = @($nodes)
    links     = @($links)
    session   = $session
}
$json = $data | ConvertTo-Json -Depth 6 -Compress
[System.IO.File]::WriteAllText($out + '.tmp', 'window.GRAPH = ' + $json + ';', $utf8)
Move-Item -LiteralPath ($out + '.tmp') -Destination $out -Force

# The other vaults the wallpaper can show (made by its +, listed in vaults.json beside this script): each one's notes,
# links and note texts, for its own view and for "show all". The same scan as above, without the chat trail extras.
$vaultsFile = Join-Path $here 'vaults.json'; $vaultsOut = Join-Path $here 'vaults-data.js'
$others = New-Object System.Collections.ArrayList
# A project folder (add-project.ps1): its files, a dot for each folder that holds some, and one for the project. Lines go from
# folder to file, and between files that name each other. Made again only when a file changed; kept in %LOCALAPPDATA%.
. (Join-Path $here 'project-files.ps1')
$projectRx = [regex]('(?i)[\w-]+(?:\.[\w-]+)*(?:' + ((@($projectTypes.Keys | Sort-Object Length -Descending) | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')\b')
$importRx = [regex]'(?m)\b(?:import|from|require|include|use|mod|using)\b([^\r\n]{1,160})'; $wordRx = [regex]'[\w-]{3,}'
$hideRx = [regex]'(?i)((?:password|passwd|secret|token|api[_-]?key|private[_-]?key)["'']?\s*[:=]\s*["'']?)([^\s"'',;]{6,})'
function Get-ProjectJson($v) {
    $root = ([string]$v.path).TrimEnd('\'); $name = [string]$v.name; $found = Get-ProjectFiles $root
    $sig = "2|$name|" + (@($found | ForEach-Object { $_.rel + $_.file.LastWriteTimeUtc.Ticks + '.' + $_.file.Length }) -join '|')
    $md5 = [System.Security.Cryptography.MD5]::Create(); $hash = { param($s) [BitConverter]::ToString($md5.ComputeHash($utf8.GetBytes($s))).Replace('-', '') }
    $dir = Join-Path $env:LOCALAPPDATA 'VaultWallpaper\projects'; $keep = Join-Path $dir ((& $hash $root.ToLowerInvariant()) + '.json'); $sig = & $hash $sig
    if (Test-Path -LiteralPath $keep) { $old = [System.IO.File]::ReadAllText($keep, $utf8); if ($old.StartsWith($sig)) { return $old.Substring($sig.Length) } }
    $pn = New-Object System.Collections.ArrayList; $pl = New-Object System.Collections.ArrayList; $pt = @{}; $at = @{}; $inside = @{}; $byName = @{}; $byWord = @{}
    [void]$pn.Add(@{ id = $name; g = 'top'; m = 0; s = 6000 }); $at[''] = 0; $inside[''] = New-Object System.Collections.ArrayList
    foreach ($x in $found) {
        $parts = $x.rel.Split('/'); $group = $(if ($parts.Length -gt 1) { $parts[0] } else { 'top' }); $up = ''
        for ($i = 0; $i -lt $parts.Length - 1; $i++) {
            $d = $up + $parts[$i] + '/'
            if (-not $at.ContainsKey($d)) { $at[$d] = $pn.Count; [void]$pn.Add(@{ id = $d; g = $group; m = 0; s = 3000 }); [void]$pl.Add(@($at[$up], $at[$d])); $inside[$d] = New-Object System.Collections.ArrayList; [void]$inside[$up].Add($d) }
            $up = $d
        }
        $n = $pn.Count; $x.n = $n; [void]$inside[$up].Add($x.id); [void]$pl.Add(@($at[$up], $n))
        [void]$pn.Add(@{ id = $x.id; g = $group; m = [int64](($x.file.LastWriteTimeUtc - $epoch).TotalSeconds); s = [int]$x.file.Length })
        $k = $x.file.Name.ToLowerInvariant(); if (-not $byName.ContainsKey($k)) { $byName[$k] = $n }
        $w = [System.IO.Path]::GetFileNameWithoutExtension($k); if (-not $byWord.ContainsKey($w)) { $byWord[$w] = $n }
    }
    foreach ($x in $found) {
        try { $t = [System.IO.File]::ReadAllText($x.file.FullName, [System.Text.Encoding]::UTF8) } catch { continue }
        if ($t.Length -gt 60000) { $t = $t.Substring(0, 60000) }
        $to = @{}
        foreach ($m in $projectRx.Matches($t)) { $j = $byName[$m.Value.ToLowerInvariant()]; if ($null -ne $j) { $to[$j] = 1 } }
        foreach ($m in $rx.Matches($t)) { $j = $byWord[$m.Groups[1].Value.Trim().ToLowerInvariant()]; if ($null -ne $j) { $to[$j] = 1 } }
        if ($x.file.Extension -notmatch '^\.(md|txt|json|csv|html|css)$') { foreach ($m in $importRx.Matches($t)) { foreach ($q in $wordRx.Matches($m.Groups[1].Value)) { $j = $byWord[$q.Value.ToLowerInvariant()]; if ($null -ne $j) { $to[$j] = 1 } } } }
        foreach ($j in @($to.Keys | Where-Object { $_ -ne $x.n } | Select-Object -First 12)) { [void]$pl.Add(@($x.n, $j)) }
        $t = $hideRx.Replace($t, '$1[hidden]')
        $pt[$x.id] = $(if ($t.Length -gt 6000) { $t.Substring(0, 6000) + "`n[cut here; open the file for the rest]" } else { $t })
    }
    foreach ($d in $inside.Keys) { $pt[$(if ($d) { $d } else { $name })] = (@($(if (-not $d -and $v.purpose) { [string]$v.purpose; '' }); @($inside[$d] | ForEach-Object { "- [[$_]]" })) -join "`n") }
    $made = @{ name = $name; kind = 'project'; nodes = @($pn); links = @($pl); notes = $pt } | ConvertTo-Json -Depth 6 -Compress
    [void][System.IO.Directory]::CreateDirectory($dir); [System.IO.File]::WriteAllText($keep, $sig + $made, $utf8)
    return $made
}
if (Test-Path -LiteralPath $vaultsFile) {
    try { $listed = @(Get-Content -LiteralPath $vaultsFile -Raw | ConvertFrom-Json | ForEach-Object { $_ }) } catch { $listed = @() }
    foreach ($v in $listed) {
        $vp = [string]$v.path; if (-not $vp -or -not (Test-Path -LiteralPath $vp)) { continue }
        if ($v.kind -eq 'project') { try { [void]$others.Add([string](Get-ProjectJson $v)) } catch { }; continue }
        $vf = Get-ChildItem -LiteralPath $vp -Recurse -Filter *.md -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '\\(_outputs|\.obsidian|\.trash)\\' } | Sort-Object FullName | Select-Object -First 3000
        $vIndex = @{}; $vNodes = New-Object System.Collections.ArrayList; $vTexts = @{}; $vRaw = New-Object System.Collections.ArrayList
        foreach ($f in $vf) {
            $id = $f.BaseName; if ($vIndex.ContainsKey($id)) { continue }
            $parts = $f.FullName.Substring($vp.TrimEnd('\').Length + 1) -split '\\'; $group = 'top'; if ($parts.Length -gt 1) { $group = $parts[0] }
            $vIndex[$id] = $vNodes.Count
            [void]$vNodes.Add(@{ id = $id; g = $group; m = [int64](($f.LastWriteTimeUtc - $epoch).TotalSeconds); s = [int]$f.Length })
            $t = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8); [void]$vRaw.Add($t)
            if ($t.Length -gt 20000) { $t = $t.Substring(0, 20000) + "`n[cut here; open the note in Obsidian for the rest]" }
            $vTexts[$id] = $t
        }
        $vLinks = New-Object System.Collections.ArrayList
        for ($i = 0; $i -lt $vNodes.Count; $i++) {
            $seen = @{}
            foreach ($m in $rx.Matches([string]$vRaw[$i])) { $tg = $m.Groups[1].Value.Trim(); if ($vIndex.ContainsKey($tg) -and -not $seen.ContainsKey($tg)) { $seen[$tg] = 1; $j = $vIndex[$tg]; if ($j -ne $i) { [void]$vLinks.Add(@($i, $j)) } } }
        }
        [void]$others.Add((@{ name = [string]$v.name; nodes = @($vNodes); links = @($vLinks); notes = $vTexts } | ConvertTo-Json -Depth 5 -Compress))
    }
}
$vjson = '{"home":' + (ConvertTo-Json -InputObject ([string]$vaultName)) + ',"list":[' + (@($others) -join ',') + ']}'
[System.IO.File]::WriteAllText($vaultsOut + '.tmp', 'window.VAULTS = ' + $vjson + ';', $utf8)
Move-Item -LiteralPath ($vaultsOut + '.tmp') -Destination $vaultsOut -Force
# New vaults go on Obsidian's list as soon as it is closed.
try { [void](& (Join-Path $here 'register-vaults.ps1')) } catch { }
