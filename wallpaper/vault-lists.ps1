# Writes the note "Vaults.md" into every vault: which vaults there are, where, and what each is for, so a chat that is
# given a task belonging to another vault can open that one. The list is vaults.json plus this vault (its purpose:
# "vaultPurpose" in settings.json). Also lets Claude Code open the other vaults without asking for each file:
# permissions.additionalDirectories in each vault's .claude\settings.json; everything else in that file is kept.
# Run by new-vault.ps1 for each new vault; run it by hand after changing a purpose in vaults.json. Sends nothing.
param([switch]$DryRun)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding $false
$homeVault = Split-Path -Parent $here
$settings = $null; try { $settings = [System.IO.File]::ReadAllText((Join-Path $here 'settings.json')) | ConvertFrom-Json } catch { }
$homeName = [string]$settings.vaultName; if (-not $homeName) { $homeName = Split-Path -Leaf $homeVault }
$all = @([pscustomobject]@{ name = $homeName; path = $homeVault; purpose = [string]$settings.vaultPurpose })
try { $all += @([System.IO.File]::ReadAllText((Join-Path $here 'vaults.json')) | ConvertFrom-Json | ForEach-Object { $_ }) } catch { }
$all = @($all | Where-Object { $_.path -and $_.kind -ne 'project' -and (Test-Path -LiteralPath $_.path -PathType Container) })
foreach ($v in $all) {
    $q = New-Object System.Collections.Generic.List[string]
    $q.AddRange([string[]]@('---', 'type: index', '---', '# Vaults', '',
        'Every vault of the owner that assistants work in. This note is the same in all of them and is written by `_wallpaper/vault-lists.ps1`: do not edit it here.', '',
        '| Vault | What belongs there | Folder |', '| --- | --- | --- |'))
    foreach ($o in $all) {
        $what = ([string]$o.purpose).Replace('|', '/'); if (-not $what) { $what = 'Not written yet: see its CLAUDE.md' }
        $q.Add('| ' + $(if ($o.path -eq $v.path) { '**' + $o.name + '** (you are here)' } else { '[' + $o.name + '](obsidian://open?vault=' + [uri]::EscapeDataString((Split-Path -Leaf $o.path)) + ')' }) + ' | ' + $what + ' | `' + $o.path + '` |')
    }
    $q.AddRange([string[]]@('', '## When a task belongs to another vault', '',
        'Whoever you are and wherever your chat began: when the owner gives you a task that belongs to another vault in this list, open that vault and do the work there. The owner does not have to say so.', '',
        '1. Say in one line which vault you are opening.',
        '2. Read its `CLAUDE.md` and its `Handoff/Active work.md`, and follow its rules, not those of the vault you came from.',
        '3. Claim your work in **its** `Handoff/Active work.md`, signed with your own name, and leave messages in **its** `Handoff/Messages.md`.',
        '4. Write the notes, the session note and the outputs there. Remove your claim when you are done.', '',
        'A task that touches two vaults: put each fact in the vault it belongs to and link to it from the other. Only looking something up elsewhere needs no claim. When it is not clear where a task belongs, ask the owner.'))
    $text = [string]::Join("`n", $q) + "`n"; $note = Join-Path $v.path 'Vaults.md'
    if ($DryRun) { if ($v.path -eq $all[0].path) { $text }; continue }
    if (-not (Test-Path -LiteralPath $note) -or [System.IO.File]::ReadAllText($note) -ne $text) { [System.IO.File]::WriteAllText($note, $text, $utf8) }
    # Claude Code may read and write in the other vaults too
    $sf = Join-Path $v.path '.claude\settings.json'; $s = $null
    if (Test-Path -LiteralPath $sf) { try { $s = [System.IO.File]::ReadAllText($sf) | ConvertFrom-Json } catch { Write-Output "left alone, not readable: $sf"; continue } }
    if (-not $s) { $s = New-Object psobject }
    if (-not $s.permissions) { $s | Add-Member -Force permissions (New-Object psobject) }
    $have = @($s.permissions.additionalDirectories | Where-Object { $_ }); $want = @($all | Where-Object { $_.path -ne $v.path } | ForEach-Object { $_.path })
    $new = @($want | Where-Object { $have -notcontains $_ })
    if ($new.Count) {
        $s.permissions | Add-Member -Force additionalDirectories @($have + $new)
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sf) | Out-Null
        [System.IO.File]::WriteAllText($sf, (ConvertTo-Json -InputObject $s -Depth 20), $utf8)
    }
    "wrote $($v.name)"
}
