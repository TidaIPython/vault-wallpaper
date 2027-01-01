# Sets up the vault wallpaper on this PC. Run by a person, or by an AI assistant following SETUP-FOR-AI.md.
#   1. Which folder is (or will be) the vault. A folder without notes gets a starter vault.
#   2. Which AI the person uses (Claude Code, Codex, or both): the wallpaper shows a chat line for each.
#   3. Which project should be visible: the folder where its code lives. Chats there count as the vault's and show
#      under the project's name. Optionally, two small files are put there that send the AI to the vault's instructions.
#   4. Which folder the project's pictures and clips land in, if there is one, besides <vault>\_outputs.
#   5. Puts the page and scripts in <vault>\_wallpaper, writes settings.json, makes the scheduled task that keeps the
#      graph current every minute, starts it, and registers the page with Lively Wallpaper.
# Anything not given as a parameter is asked for. Run it again any time to update; notes are never touched.
#
# By hand:  right-click this file > "Run with PowerShell", or
#           powershell -ExecutionPolicy Bypass -File setup.ps1
# Without questions (every answer given):
#           powershell -ExecutionPolicy Bypass -File setup.ps1 -Vault "C:\Users\me\Documents\My Vault" -Tool both `
#               -ProjectFolder "C:\Users\me\code\my-project" -OutputsFolder "C:\Users\me\Downloads\my-project" -LinkProject -Yes
param(
    [string]$Vault = '',          # the vault folder (made if missing)
    [string]$Tool = '',           # claude, codex, or both
    [string]$ProjectFolder = '',  # where the project's code lives; 'none' for no project
    [string]$ProjectWord = '',    # the word that marks the project's folders; defaults to the project folder's name
    [string]$OutputsFolder = '',  # where the project's pictures and clips land; 'none' for no extra folder
    [switch]$LinkProject,         # put CLAUDE.md and AGENTS.md in the project folder that point to the vault
    [switch]$Yes,                 # ask nothing; take the parameters and the defaults
    [switch]$NoTask, [switch]$NoLively
)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
function Say([string]$t) { Write-Host $t }
function Ok([string]$t) { Write-Host ("  + " + $t) -ForegroundColor Green }
function Warn([string]$t) { Write-Host ("  ! " + $t) -ForegroundColor Yellow }
function Ask([string]$q, [string]$default) { if ($Yes) { return $default }; $a = Read-Host $q; if ($a) { return $a.Trim() } else { return $default } }
$utf8 = New-Object System.Text.UTF8Encoding $false
Say ''
Say 'Vault wallpaper setup'
Say '====================='

# ---- 1. the vault folder ----
if (-not $Vault) { $Vault = Ask "Vault folder: an Obsidian vault you have, or a new folder to make one in [Documents\My Vault]" (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Vault') }
$Vault = [System.IO.Path]::GetFullPath($Vault.Trim('"', ' ').TrimEnd('\'))
$name = Split-Path -Leaf $Vault
$today = (Get-Date).ToString('yyyy-MM-dd')
$hasNotes = (Test-Path -LiteralPath $Vault) -and ((Get-ChildItem -LiteralPath $Vault -Filter *.md -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\(_wallpaper|\.obsidian|\.trash)\\' } | Select-Object -First 1) -ne $null)
Say ''
Say "Vault: $Vault"

# ---- 2. which AI ----
if (-not $Tool) {
    $a = Ask 'Which AI do you use? 1 = Claude Code, 2 = Codex (ChatGPT), 3 = both [3]' '3'
    $Tool = switch -Regex ($a) { '^1|claude' { 'claude' } '^2|codex|chat' { 'codex' } default { 'both' } }
}
$Tool = $Tool.ToLowerInvariant(); if ($Tool -notin 'claude', 'codex', 'both') { $Tool = 'both' }
$tools = @(if ($Tool -eq 'both') { 'claude'; 'codex' } else { $Tool })

# ---- 3. which project ----
if (-not $ProjectFolder) { $ProjectFolder = Ask 'Project to show: the folder where its code lives (blank for none)' 'none' }
$ProjectFolder = $ProjectFolder.Trim('"', ' ')
if ($ProjectFolder -and $ProjectFolder -ne 'none') {
    $ProjectFolder = [System.IO.Path]::GetFullPath($ProjectFolder.TrimEnd('\'))
    if (-not (Test-Path -LiteralPath $ProjectFolder)) { Warn "There is no folder $ProjectFolder; it is still written to the settings." }
    if (-not $ProjectWord) { $ProjectWord = Split-Path -Leaf $ProjectFolder }
    if (-not $LinkProject -and -not $Yes) { $LinkProject = ((Ask "Put CLAUDE.md and AGENTS.md in $ProjectFolder that send the AI to the vault's instructions? y/N" 'n') -match '^y') }
} else { $ProjectFolder = ''; if (-not $ProjectWord) { $ProjectWord = '' } }

# ---- 4. the outputs folder ----
if (-not $OutputsFolder) { $OutputsFolder = Ask "Folder where the project's pictures and clips land, besides $name\_outputs (blank for none)" 'none' }
$OutputsFolder = $OutputsFolder.Trim('"', ' ')
if ($OutputsFolder -eq 'none') { $OutputsFolder = '' }
if ($OutputsFolder -and -not $OutputsFolder.Contains('%')) { $OutputsFolder = [System.IO.Path]::GetFullPath($OutputsFolder.TrimEnd('\')) }
if ($OutputsFolder -and -not (Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($OutputsFolder)))) { Warn "There is no folder $OutputsFolder yet; the wallpaper will show it once it exists." }

# ---- 5. a starter vault when the folder has no notes ----
Say ''
$starter = Join-Path $here 'starter-vault'
function Copy-Note([string]$src, [string]$dst) {
    $t = [System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8)
    $t = $t.Replace('{{VAULT}}', $name).Replace('{{DATE}}', $today)
    $d = Split-Path -Parent $dst; if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d) }
    [System.IO.File]::WriteAllText($dst, $t, $utf8)
}
if (-not $hasNotes) {
    Say 'No notes there yet, so a starter vault goes in: Home, Current State, Owner Rules, Backlog, Log, templates and playbooks.'
    foreach ($f in (Get-ChildItem -LiteralPath $starter -Recurse -File)) { Copy-Note $f.FullName (Join-Path $Vault ($f.FullName.Substring($starter.Length + 1))) }
    Ok "Starter vault made. Open the folder in Obsidian with 'Open folder as vault'."
} else {
    Say 'The folder already has notes, so they are left as they are.'
    foreach ($rel in 'CLAUDE.md', 'AGENTS.md', 'Templates\Session.md', 'Sessions\About Sessions.md', 'About the wallpaper.md') {
        $dst = Join-Path $Vault $rel
        if (-not (Test-Path -LiteralPath $dst)) { Copy-Note (Join-Path $starter $rel) $dst; Ok "Added $rel (it was missing; the wallpaper's chat trail depends on it)" }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Vault '_outputs'))) { [void](New-Item -ItemType Directory -Path (Join-Path $Vault '_outputs')); Ok 'Added the _outputs folder' }
}
# the project's own folder: two short files that send either AI to the vault's instructions
if ($LinkProject -and $ProjectFolder -and (Test-Path -LiteralPath $ProjectFolder)) {
    $pointer = "# Instructions for AI assistants`n`nThe memory for this project is the vault at ``$Vault``. Read ``CLAUDE.md`` there first and follow it, every session: it says what is true now, what the owner asked for, and asks you to leave a session note.`n"
    foreach ($fn in 'CLAUDE.md', 'AGENTS.md') {
        $p = Join-Path $ProjectFolder $fn
        if (Test-Path -LiteralPath $p) { Warn "$fn is already in the project folder. Add this line to it yourself:  Read ``$Vault\CLAUDE.md`` first and follow it." }
        else { [System.IO.File]::WriteAllText($p, $pointer, $utf8); Ok "Put $fn in the project folder, pointing to the vault" }
    }
}

# ---- 6. the wallpaper's files and settings ----
$src = Join-Path $here 'wallpaper'
$dst = Join-Path $Vault '_wallpaper'
foreach ($d in $dst, (Join-Path $dst 'chat')) { if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d) } }
foreach ($f in (Get-ChildItem -LiteralPath $src -Recurse -File)) {
    $rel = $f.FullName.Substring($src.Length + 1)
    if ($rel -eq 'settings.example.json') { continue }
    $sub = Split-Path -Parent (Join-Path $dst $rel); if (-not (Test-Path -LiteralPath $sub)) { [void](New-Item -ItemType Directory -Path $sub -Force) }
    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $dst $rel) -Force
}
$settingsFile = Join-Path $dst 'settings.json'
$settings = $null
if (Test-Path -LiteralPath $settingsFile) { try { $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json } catch { } }
$s = [ordered]@{
    vaultName          = $name
    projectWord        = $ProjectWord
    projectFolder      = $ProjectFolder
    extraOutputFolders = @(if ($OutputsFolder) { $OutputsFolder })
    fileNotes          = if ($settings -and $settings.fileNotes) { $settings.fileNotes } else { @{} }
    tools              = [string[]]$tools
}
[System.IO.File]::WriteAllText($settingsFile, ($s | ConvertTo-Json), $utf8)
Ok "Wallpaper files in $dst; settings.json written (AI: $Tool; project: $(if ($ProjectWord) { $ProjectWord } else { 'none' }); outputs: $(if ($OutputsFolder) { $OutputsFolder } else { 'none' }))"
Say 'Scanning the notes once...'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dst 'update-graph.ps1')
Ok 'graph-data.js written'

# ---- 7. are the chosen tools here ----
Say ''
Say 'Chat tools:'
$hasClaude = [bool](Get-Command claude -ErrorAction SilentlyContinue)
$hasCodex = [bool](Get-Command codex -ErrorAction SilentlyContinue)
if (-not $hasCodex) { try { $loc = (Get-AppxPackage -Name OpenAI.Codex -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation; if ($loc -and (Test-Path -LiteralPath (Join-Path $loc 'app\resources\codex.exe'))) { $hasCodex = $true } } catch { } }
if ($tools -contains 'claude') { if ($hasClaude) { Ok 'Claude Code found (claude)' } else { Warn 'Claude Code not found. To get it:  npm install -g @anthropic-ai/claude-code   (needs Node.js)' } }
if ($tools -contains 'codex') { if ($hasCodex) { Ok 'Codex found (the Codex app or the codex command)' } else { Warn 'Codex not found. To get it: install the Codex app from OpenAI, or  npm install -g @openai/codex' } }

# ---- 8. the scheduled task that keeps it current ----
$taskName = "$name wallpaper"
if (-not $NoTask) {
    Say ''
    $vbs = Join-Path $dst 'run-hidden.vbs'
    & schtasks.exe /Create /F /TN $taskName /SC MINUTE /MO 1 /TR ('wscript.exe "' + $vbs + '"') | Out-Null
    if ($LASTEXITCODE -eq 0) { Ok "Scheduled task '$taskName' runs every minute (Task Scheduler)" } else { Warn "Could not make the scheduled task. Make one yourself that runs every minute:  wscript.exe `"$vbs`"" }
    Start-Process -FilePath 'wscript.exe' -ArgumentList ('"' + $vbs + '"') -WindowStyle Hidden
    Ok 'Watcher and wheel helper started'
}

# ---- 9. Lively Wallpaper ----
if (-not $NoLively) {
    Say ''
    $lib = Join-Path $env:LOCALAPPDATA 'Lively Wallpaper\Library\wallpapers'
    $lively = @('C:\Program Files\Lively Wallpaper\Lively.exe', (Join-Path $env:LOCALAPPDATA 'Programs\Lively Wallpaper\Lively.exe')) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (Test-Path -LiteralPath $lib) {
        $slug = ($name.ToLowerInvariant() -replace '[^a-z0-9]', '').PadRight(8, 'v').Substring(0, 8)
        $entry = Join-Path $lib ($slug + '.vlt')
        if (-not (Test-Path -LiteralPath $entry)) { [void](New-Item -ItemType Directory -Path $entry) }
        $info = [ordered]@{ AppVersion = '2.2.1.0'; Title = "$name graph"; Thumbnail = $null; Preview = $null; Desc = "Live graph of the $name vault and its AI chats"; Author = ''; License = ''; Contact = ''; Type = 1; Arguments = '--system-information'; FileName = (Join-Path $dst 'index.html'); IsAbsolutePath = $true }
        [System.IO.File]::WriteAllText((Join-Path $entry 'LivelyInfo.json'), ($info | ConvertTo-Json), $utf8)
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
Say "Done. Start $(if ($Tool -eq 'both') { 'Claude Code or Codex' } elseif ($Tool -eq 'codex') { 'Codex' } else { 'Claude Code' }) in the vault folder$(if ($ProjectFolder) { " or in $ProjectFolder" }),"
Say 'or click the chat line at the bottom right of the wallpaper, and watch the graph: the chat is a bright core, wired to every note it reads.'
Say ''
