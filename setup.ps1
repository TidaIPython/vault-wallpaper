# Sets up the vault wallpaper on this PC.
#   1. Asks which folder is (or will be) your vault. A folder without notes gets a starter vault.
#   2. Puts the wallpaper's page and scripts in <vault>\_wallpaper (your settings.json there is kept).
#   3. Says which chat tools it found: Claude Code, Codex, both, or neither (and how to get them).
#   4. Makes a scheduled task that keeps the graph current, every minute, and starts it.
#   5. Registers the page with Lively Wallpaper, when Lively is installed.
# Run it again any time to update the wallpaper's files; nothing in your notes is touched.
#
# Run:  right-click this file > "Run with PowerShell", or in a PowerShell window:
#       powershell -ExecutionPolicy Bypass -File setup.ps1 [-Vault "C:\Users\you\Documents\My Vault"]
param([string]$Vault = '', [switch]$NoTask, [switch]$NoLively)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
function Say([string]$t) { Write-Host $t }
function Ok([string]$t) { Write-Host ("  + " + $t) -ForegroundColor Green }
function Warn([string]$t) { Write-Host ("  ! " + $t) -ForegroundColor Yellow }
Say ''
Say 'Vault wallpaper setup'
Say '====================='

# ---- 1. the vault folder ----
if (-not $Vault) {
    $default = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Vault'
    $answer = Read-Host "Vault folder: an Obsidian vault you have, or a new folder to make one in [$default]"
    $Vault = if ($answer) { $answer } else { $default }
}
$Vault = [System.IO.Path]::GetFullPath($Vault.Trim('"', ' ').TrimEnd('\'))
$name = Split-Path -Leaf $Vault
$today = (Get-Date).ToString('yyyy-MM-dd')
$hasNotes = (Test-Path -LiteralPath $Vault) -and ((Get-ChildItem -LiteralPath $Vault -Filter *.md -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(_wallpaper|\.obsidian|\.trash)\\' } | Select-Object -First 1) -ne $null)
Say ''
Say "Vault: $Vault"

# ---- 2. a starter vault when the folder has no notes ----
$starter = Join-Path $here 'starter-vault'
function Copy-Note([string]$src, [string]$dst) {
    $t = [System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8)
    $t = $t.Replace('{{VAULT}}', $name).Replace('{{DATE}}', $today)
    $d = Split-Path -Parent $dst; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d) }
    [System.IO.File]::WriteAllText($dst, $t, (New-Object System.Text.UTF8Encoding $false))
}
if (-not $hasNotes) {
    Say 'No notes there yet, so a starter vault goes in: Home, Current State, Owner Rules, Backlog, Log, templates and playbooks.'
    foreach ($f in (Get-ChildItem -LiteralPath $starter -Recurse -File)) {
        $rel = $f.FullName.Substring($starter.Length + 1)
        Copy-Note $f.FullName (Join-Path $Vault $rel)
    }
    Ok "Starter vault made. Open the folder in Obsidian with 'Open folder as vault'."
} else {
    Say 'The folder already has notes, so they are left as they are.'
    # The two files that make an assistant leave a trail, and the template its session notes come from.
    foreach ($rel in 'CLAUDE.md', 'AGENTS.md', 'Templates\Session.md', 'Sessions\About Sessions.md', 'About the wallpaper.md') {
        $dst = Join-Path $Vault $rel
        if (-not (Test-Path -LiteralPath $dst)) { Copy-Note (Join-Path $starter $rel) $dst; Ok "Added $rel (it was missing; the wallpaper's chat trail depends on it)" }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Vault '_outputs'))) { [void](New-Item -ItemType Directory -Path (Join-Path $Vault '_outputs')); Ok 'Added the _outputs folder (pictures and clips put there show on the wallpaper)' }
}

# ---- 3. the wallpaper's files ----
$src = Join-Path $here 'wallpaper'
$dst = Join-Path $Vault '_wallpaper'
if (-not (Test-Path -LiteralPath $dst)) { [void](New-Item -ItemType Directory -Path $dst) }
if (-not (Test-Path -LiteralPath (Join-Path $dst 'chat'))) { [void](New-Item -ItemType Directory -Path (Join-Path $dst 'chat')) }
foreach ($f in (Get-ChildItem -LiteralPath $src -Recurse -File)) {
    $rel = $f.FullName.Substring($src.Length + 1)
    if ($rel -eq 'settings.example.json') { continue }
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $dst $rel) -Force
}
$settings = Join-Path $dst 'settings.json'
if (-not (Test-Path -LiteralPath $settings)) {
    $json = @{ vaultName = $name; projectWord = ''; extraOutputFolders = @(); fileNotes = @{} } | ConvertTo-Json
    [System.IO.File]::WriteAllText($settings, $json, (New-Object System.Text.UTF8Encoding $false))
    Ok "Wallpaper files copied to $dst, with a new settings.json"
} else { Ok "Wallpaper files updated in $dst (your settings.json kept)" }
# the page needs its data files before Lively first shows it
Say 'Scanning the notes once...'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dst 'update-graph.ps1')
Ok 'graph-data.js written'

# ---- 4. which chat tools are here ----
Say ''
Say 'Chat tools:'
$claude = [bool](Get-Command claude -ErrorAction SilentlyContinue)
$codex = [bool](Get-Command codex -ErrorAction SilentlyContinue)
if (-not $codex) { try { $loc = (Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation; if ($loc -and (Test-Path -LiteralPath (Join-Path $loc 'app\resources\codex.exe'))) { $codex = $true } } catch { } }
if ($claude) { Ok 'Claude Code found (claude)' } else { Warn 'Claude Code not found. To get it:  npm install -g @anthropic-ai/claude-code   (needs Node.js)' }
if ($codex) { Ok 'Codex found (OpenAI; the Codex app or the codex command)' } else { Warn 'Codex not found. To get it: install the Codex app from OpenAI, or  npm install -g @openai/codex' }
if (-not $claude -and -not $codex) { Warn 'Without either, the graph still shows your notes and session notes, but no live chats.' }

# ---- 5. the scheduled task that keeps it current ----
$taskName = "$name wallpaper"
if (-not $NoTask) {
    Say ''
    $vbs = Join-Path $dst 'run-hidden.vbs'
    & schtasks.exe /Create /F /TN $taskName /SC MINUTE /MO 1 /TR ('wscript.exe "' + $vbs + '"') | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok "Scheduled task '$taskName' runs every minute (Task Scheduler)" } else { Warn "Could not make the scheduled task. Make one yourself that runs every minute:  wscript.exe `"$vbs`"" }
    Start-Process -FilePath 'wscript.exe' -ArgumentList ('"' + $vbs + '"') -WindowStyle Hidden
    Ok 'Watcher and wheel helper started'
}

# ---- 6. Lively Wallpaper ----
if (-not $NoLively) {
    Say ''
    $lib = Join-Path $env:LOCALAPPDATA 'Lively Wallpaper\Library\wallpapers'
    $lively = @('C:\Program Files\Lively Wallpaper\Lively.exe', (Join-Path $env:LOCALAPPDATA 'Programs\Lively Wallpaper\Lively.exe')) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (Test-Path -LiteralPath $lib) {
        $slug = ($name.ToLowerInvariant() -replace '[^a-z0-9]', '').PadRight(8, 'v').Substring(0, 8)
        $entry = Join-Path $lib ($slug + '.vlt')
        if (-not (Test-Path -LiteralPath $entry)) { [void](New-Item -ItemType Directory -Path $entry) }
        $info = [ordered]@{ AppVersion = '2.2.1.0'; Title = "$name graph"; Thumbnail = $null; Preview = $null; Desc = "Live graph of the $name vault and its AI chats"; Author = ''; License = ''; Contact = ''; Type = 1; Arguments = '--system-information'; FileName = (Join-Path $dst 'index.html'); IsAbsolutePath = $true }
        [System.IO.File]::WriteAllText((Join-Path $entry 'LivelyInfo.json'), ($info | ConvertTo-Json), (New-Object System.Text.UTF8Encoding $false))
        Ok "Added '$name graph' to Lively's library"
        if ($lively) { try { Start-Process -FilePath $lively -ArgumentList ('setwp --file "' + (Join-Path $dst 'index.html') + '"') -WindowStyle Hidden; Ok 'Asked Lively to show it' } catch { } }
        Say "  If the desktop did not change: open Lively, find '$name graph' in the library and click it."
        Say '  In Lively settings > Wallpaper > Input, allow the wallpaper to receive the mouse, so you can hover, drag and click.'
    } else {
        Warn 'Lively Wallpaper was not found. Install it (free, from the Microsoft Store or rocksdanister.github.io/lively),'
        Warn "then add $dst\index.html as a wallpaper, or run this setup again."
    }
}

Say ''
Say 'Done. Start Claude Code or Codex in the vault folder (or click the "claude" or "codex" line on the wallpaper, bottom right)'
Say 'and watch the graph: the chat is a bright core, wired to every note it reads.'
Say ''
