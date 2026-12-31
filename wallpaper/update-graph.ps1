# Scans the vault's notes and writes graph-data.js for the wallpaper page (index.html).
# Reads only this vault folder. Sends nothing anywhere. Run every minute by the scheduled task (run-hidden.vbs).
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$vault = Split-Path -Parent $here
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

# Which game script belongs to which Systems note: taken from the Scripts tables in those notes, nothing guessed.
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
if (Test-Path -LiteralPath $vaultsFile) {
    try { $listed = @(Get-Content -LiteralPath $vaultsFile -Raw | ConvertFrom-Json | ForEach-Object { $_ }) } catch { $listed = @() }
    foreach ($v in $listed) {
        $vp = [string]$v.path; if (-not $vp -or -not (Test-Path -LiteralPath $vp)) { continue }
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
        [void]$others.Add(@{ name = [string]$v.name; nodes = @($vNodes); links = @($vLinks); notes = $vTexts })
    }
}
$vjson = (@{ home = $vaultName; list = @($others) } | ConvertTo-Json -Depth 6 -Compress)
[System.IO.File]::WriteAllText($vaultsOut + '.tmp', 'window.VAULTS = ' + $vjson + ';', $utf8)
Move-Item -LiteralPath ($vaultsOut + '.tmp') -Destination $vaultsOut -Force
# New vaults go on Obsidian's list as soon as it is closed.
try { [void](& (Join-Path $here 'register-vaults.ps1')) } catch { }
