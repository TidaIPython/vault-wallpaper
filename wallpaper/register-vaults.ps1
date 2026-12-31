# Makes Obsidian know this vault and those in vaults.json. Obsidian opens only vaults on its own list, and shows an
# error for any other. That list can be changed only while Obsidian is closed (it writes its own copy back), so when it
# is running this waits: update-graph.ps1 calls it every minute. Only adds; keeps the old list as obsidian.json.before-wallpaper.
# Prints: known, waiting, added <n>, or none (no Obsidian here).
param([string]$List = (Join-Path $env:APPDATA 'obsidian\obsidian.json'), [switch]$EvenIfRunning)   # both for testing
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; $utf8 = New-Object System.Text.UTF8Encoding $false
if (-not (Test-Path -LiteralPath $List)) { 'none'; exit }
$o = [System.IO.File]::ReadAllText($List, $utf8) | ConvertFrom-Json
if (-not $o) { 'none'; exit }
if (-not $o.vaults) { $o | Add-Member -NotePropertyName vaults -NotePropertyValue ([pscustomobject]@{}) -Force }
$known = @($o.vaults.PSObject.Properties | ForEach-Object { $_.Value.path })
$want = @(Split-Path -Parent $here); $f = Join-Path $here 'vaults.json'
if (Test-Path -LiteralPath $f) { $want += @([System.IO.File]::ReadAllText($f, $utf8) | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.kind -ne 'project' } | ForEach-Object { $_.path }) }
$new = @($want | Where-Object { $_ -and $known -notcontains $_ -and (Test-Path -LiteralPath $_) })
if (-not $new.Count) { 'known'; exit }
if (-not $EvenIfRunning -and (Get-Process Obsidian -ErrorAction SilentlyContinue)) { 'waiting'; exit }
$ts = [long]([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalMilliseconds
foreach ($p in $new) { $o.vaults | Add-Member -NotePropertyName ([guid]::NewGuid().ToString('N').Substring(0, 16)) -NotePropertyValue ([pscustomobject]@{ path = $p; ts = $ts }) }
Copy-Item -LiteralPath $List -Destination ($List + '.before-wallpaper') -Force
[System.IO.File]::WriteAllText($List + '.tmp', (ConvertTo-Json $o -Depth 10 -Compress), $utf8)
Move-Item -LiteralPath ($List + '.tmp') -Destination $List -Force
"added $($new.Count)"
