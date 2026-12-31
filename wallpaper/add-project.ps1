# Shows any project folder on the wallpaper: its files as dots, in a cloud of its own, picked in the vault menu like a vault.
# "Manual" under "Add project" on the wallpaper opens the small box below. An assistant (or you) can also run:
#   add-project.ps1 -Path "C:\path\to\project" -Name "Name to show" -Purpose "What it is, in a line"
#   add-project.ps1 -Remove "Name to show"        stops showing it; the project itself is left alone
# Writes only the wallpaper's own list, vaults.json, with "kind": "project". Nothing in the project's folder is written or
# changed, it is not put on Obsidian's list, and vault-sync.py never sends it anywhere.
param([string]$Path = '', [string]$Name = '', [string]$Purpose = '', [string]$Remove = '', [string]$List = '', [switch]$NoDraw)   # List, NoDraw: for testing
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; $utf8 = New-Object System.Text.UTF8Encoding $false
if (-not $List) { $List = Join-Path $here 'vaults.json' }
$box = -not $Path -and -not $Remove
function Get-List {      # a list that cannot be read is never overwritten
    if (-not (Test-Path -LiteralPath $List)) { return @() }
    return @([System.IO.File]::ReadAllText($List, $utf8) | ConvertFrom-Json | ForEach-Object { $_ })
}
function Save-List($l) { [System.IO.File]::WriteAllText($List + '.tmp', (ConvertTo-Json -InputObject @($l) -Depth 4), $utf8); Move-Item -LiteralPath ($List + '.tmp') -Destination $List -Force }
function Update-Drawing { if (-not $NoDraw) { try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'update-graph.ps1') | Out-Null } catch { } } }
function Test-Project([string]$p, [string]$n) {      # what is wrong with it, or nothing
    if (-not $p -or -not [System.IO.Path]::IsPathRooted($p) -or -not (Test-Path -LiteralPath $p -PathType Container)) { return 'That folder was not found. Please choose the project''s folder.' }
    $f = [System.IO.Path]::GetFullPath($p).TrimEnd('\')
    $wide = @($env:USERPROFILE, $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('Desktop'), (Join-Path $env:USERPROFILE 'Downloads')) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($f -match '^[A-Za-z]:$' -or $wide -contains $f) { return 'That folder holds much more than one project. Please choose the project''s own folder.' }
    if (-not $n -or $n.Length -gt 60 -or $n -match '[\\/:*?"<>|]') { return 'Please give a name without \ / : * ? " < > |' }
    $homeVault = Split-Path -Parent $here; $shown = @([pscustomobject]@{ name = (Split-Path -Leaf $homeVault); path = $homeVault }) + @(Get-List)
    foreach ($v in $shown) {
        if ($v.name -eq $n) { return "`"$n`" is already on the wallpaper. Please give another name." }
        if (([string]$v.path).TrimEnd('\') -eq $f) { return "That folder is already on the wallpaper, as `"$($v.name)`"." }
    }
    return ''
}
if ($Remove) {
    $l = @(Get-List); $out = @($l | Where-Object { $_.name -eq $Remove -and $_.kind -eq 'project' }); if (-not $out.Count) { "no project called $Remove"; exit 1 }
    Save-List @($l | Where-Object { -not ($_.name -eq $Remove -and $_.kind -eq 'project') }); Update-Drawing; "no longer shown: $Remove"; exit 0
}
if ($box) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bg = [System.Drawing.Color]::FromArgb(16, 18, 22); $fg = [System.Drawing.Color]::FromArgb(201, 205, 211); $dim = [System.Drawing.Color]::FromArgb(139, 145, 154); $bad = [System.Drawing.Color]::FromArgb(232, 194, 106)
    $f = New-Object System.Windows.Forms.Form; $f.Text = 'Add a project'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.StartPosition = 'CenterScreen'
    $f.BackColor = $bg; $f.ForeColor = $fg; $f.Font = New-Object System.Drawing.Font('Segoe UI', 9.5); $f.ClientSize = New-Object System.Drawing.Size(460, 282); $f.TopMost = $true
    function L($t, $y) { $l = New-Object System.Windows.Forms.Label; $l.Text = $t; $l.ForeColor = $dim; $l.SetBounds(18, $y, 424, 18); $f.Controls.Add($l); return $l }
    function T($y, $w) { $b = New-Object System.Windows.Forms.TextBox; $b.SetBounds(18, $y, $w, 24); $b.BackColor = [System.Drawing.Color]::FromArgb(11, 12, 15); $b.ForeColor = $fg; $b.BorderStyle = 'FixedSingle'; $f.Controls.Add($b); return $b }
    function B($t, $x, $y, $w) { $b = New-Object System.Windows.Forms.Button; $b.Text = $t; $b.SetBounds($x, $y, $w, 28); $b.FlatStyle = 'Flat'; $b.ForeColor = $fg; $f.Controls.Add($b); return $b }
    [void](L 'The project''s folder' 14); $tp = T 34 328; $pick = B 'Browse' 354 32 88
    [void](L 'Name to show' 70); $tn = T 90 424
    [void](L 'What it is, in a line (optional)' 126); $tw = T 146 424
    $say = L 'Nothing in the folder is changed. Its files show as dots.' 184; $say.Height = 38
    $ok = B 'Add' 266 236 84; $no = B 'Cancel' 358 236 84; $no.DialogResult = 'Cancel'; $f.AcceptButton = $ok; $f.CancelButton = $no
    $pick.add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'Choose the project''s folder'; $d.ShowNewFolderButton = $false; if ($d.ShowDialog($f) -eq 'OK') { $tp.Text = $d.SelectedPath; if (-not $tn.Text.Trim()) { $tn.Text = Split-Path -Leaf $d.SelectedPath } } })
    $ok.add_Click({ $p = $tp.Text.Trim().Trim('"'); if (-not $tn.Text.Trim() -and $p) { $tn.Text = Split-Path -Leaf $p }; $w = Test-Project $p $tn.Text.Trim(); if ($w) { $say.ForeColor = $bad; $say.Text = $w } else { $f.DialogResult = 'OK' } })
    $f.add_Shown({ $f.Activate(); [void]$pick.Focus() })
    if ($f.ShowDialog() -ne 'OK') { exit 0 }
    $Path = $tp.Text.Trim().Trim('"'); $Name = $tn.Text.Trim(); $Purpose = $tw.Text.Trim()
}
if (-not $Name -and $Path) { $Name = Split-Path -Leaf $Path.TrimEnd('\') }
$wrong = Test-Project $Path $Name; if ($wrong) { $wrong; exit 1 }
$full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
Save-List (@(Get-List) + [pscustomobject]@{ name = $Name; path = $full; made = (Get-Date).ToString('yyyy-MM-dd'); purpose = $Purpose; kind = 'project' })
Update-Drawing
. (Join-Path $here 'project-files.ps1')
"shown as $Name, $((Get-ProjectFiles $full).Count) files"
