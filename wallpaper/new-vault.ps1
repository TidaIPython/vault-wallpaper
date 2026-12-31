# Makes a new Obsidian vault for the wallpaper's +: asks for its name and what it is for, copies the new-vault
# template (an empty vault with short CLAUDE.md and AGENTS.md files for the assistants, a Handoff folder through which
# Claude Code and Codex share the work, and a folder for each), lists it in vaults.json and on Obsidian's own list
# (register-vaults.ps1), and opens it if Obsidian knows it by then. Started by wheel-helper.ps1 when the page asks; it can also be run by hand.
# Writes the new vault's folder, vaults.json and, through vault-lists.ps1, the list of vaults in each vault. Sends nothing anywhere.
param([string]$Name = '', [string]$Purpose = '', [string]$Parent = '', [switch]$NoObsidian)   # all optional; for testing
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$template = Join-Path $here 'new-vault'
$vaultsFile = Join-Path $here 'vaults.json'
if (-not $Parent) { $Parent = [Environment]::GetFolderPath('MyDocuments') }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Ask {
    # A small dark box in the wallpaper's colours: a name, one line on what the vault is for, Create and Cancel.
    $bg = [System.Drawing.Color]::FromArgb(16, 18, 22); $fg = [System.Drawing.Color]::FromArgb(201, 205, 211); $dim = [System.Drawing.Color]::FromArgb(111, 117, 126)
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'New vault'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.StartPosition = 'CenterScreen'
    $f.BackColor = $bg; $f.ForeColor = $fg; $f.Font = New-Object System.Drawing.Font('Segoe UI', 9.5); $f.ClientSize = New-Object System.Drawing.Size(420, 196); $f.TopMost = $true
    function L($t, $y) { $l = New-Object System.Windows.Forms.Label; $l.Text = $t; $l.ForeColor = $dim; $l.SetBounds(18, $y, 380, 18); $f.Controls.Add($l) }
    function T($y) { $b = New-Object System.Windows.Forms.TextBox; $b.SetBounds(18, $y, 384, 24); $b.BackColor = [System.Drawing.Color]::FromArgb(11, 12, 15); $b.ForeColor = $fg; $b.BorderStyle = 'FixedSingle'; $f.Controls.Add($b); return $b }
    L 'Name of the new vault' 14; $n = T 34
    L 'What it is for, in a line (the assistants read this)' 70; $p = T 90
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Create'; $ok.SetBounds(232, 142, 80, 30); $ok.DialogResult = 'OK'; $ok.FlatStyle = 'Flat'; $ok.ForeColor = $fg; $f.Controls.Add($ok)
    $no = New-Object System.Windows.Forms.Button; $no.Text = 'Cancel'; $no.SetBounds(322, 142, 80, 30); $no.DialogResult = 'Cancel'; $no.FlatStyle = 'Flat'; $no.ForeColor = $dim; $f.Controls.Add($no)
    $f.AcceptButton = $ok; $f.CancelButton = $no
    $f.add_Shown({ $f.Activate(); $n.Focus() })
    if ($f.ShowDialog() -ne 'OK') { return $null }
    return @($n.Text.Trim(), $p.Text.Trim())
}
function Say([string]$text) { [void][System.Windows.Forms.MessageBox]::Show($text, 'New vault') }

while ($true) {
    if (-not $Name) { $a = Ask; if (-not $a) { exit 0 }; $Name = $a[0]; $Purpose = $a[1] }
    # a plain folder name, safe on Windows
    if (-not $Name -or $Name -match '[\\/:*?"<>|]' -or $Name -match '^\.|\.$' -or $Name.Length -gt 60) { Say 'Please give a name without \ / : * ? " < > | and not starting or ending with a dot.'; $Name = ''; continue }
    $dest = Join-Path $Parent $Name
    if (Test-Path -LiteralPath $dest) { Say "There is already a folder called `"$Name`" in $Parent. Please pick another name."; $Name = ''; continue }
    break
}
if (-not $Purpose) { $Purpose = 'Not written yet: ask the owner what this vault is for, then write it here.' }

New-Item -ItemType Directory -Path $dest | Out-Null
$date = (Get-Date).ToString('yyyy-MM-dd')
foreach ($f in (Get-ChildItem -LiteralPath $template -Recurse -Force -File)) {
    $rel = $f.FullName.Substring($template.Length + 1); $to = Join-Path $dest $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    $t = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8).Replace('{{VAULT}}', $Name).Replace('{{PURPOSE}}', $Purpose).Replace('{{DATE}}', $date)
    [System.IO.File]::WriteAllText($to, $t, (New-Object System.Text.UTF8Encoding $false))
}
New-Item -ItemType Directory -Force -Path (Join-Path $dest '_outputs') | Out-Null      # its pictures and clips, shown in the Outputs panel

$list = @(); if (Test-Path -LiteralPath $vaultsFile) { try { $list = @(Get-Content -LiteralPath $vaultsFile -Raw | ConvertFrom-Json | ForEach-Object { $_ }) } catch { $list = @() } }
$list += [pscustomobject]@{ name = $Name; path = $dest; made = $date; purpose = $Purpose }
[System.IO.File]::WriteAllText($vaultsFile, (ConvertTo-Json -InputObject @($list) -Depth 3), (New-Object System.Text.UTF8Encoding $false))

# the list of vaults in every vault (Vaults.md), so that chats elsewhere know of this one
try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'vault-lists.ps1') | Out-Null } catch { }
# the graph data now, rather than at the next minute
try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'update-graph.ps1') } catch { }
# Obsidian opens only a vault that is on its list; asked for any other it shows an error. While it is running the list
# cannot be changed, so then nothing is opened and the vault is added after Obsidian is next closed (register-vaults.ps1).
$reg = ''; if (-not $NoObsidian) { try { $reg = "$(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $here 'register-vaults.ps1'))" } catch { } }
if ($reg -match '^(known|added)') { try { Start-Process ('obsidian://open?path=' + [uri]::EscapeDataString($dest)) } catch { } }
"made $dest"
