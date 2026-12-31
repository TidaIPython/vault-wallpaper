# Takes the wallpaper off this PC: the scheduled task, the hidden scripts, and Lively's library entry.
# Your vault and notes are not touched. The _wallpaper folder inside the vault stays unless you pass -Files.
# Run:  powershell -ExecutionPolicy Bypass -File remove.ps1 -Vault "C:\Users\you\Documents\My Vault" [-Files]
param([string]$Vault = '', [switch]$Files)
$ErrorActionPreference = 'Continue'
if (-not $Vault) { $Vault = Read-Host 'Vault folder' }
$Vault = [System.IO.Path]::GetFullPath($Vault.Trim('"', ' ').TrimEnd('\'))
$name = Split-Path -Leaf $Vault
$dst = Join-Path $Vault '_wallpaper'
& schtasks.exe /Delete /F /TN "$name wallpaper" 2>$null | Out-Null
Write-Host "Scheduled task '$name wallpaper' removed (if it existed)"
# the hidden scripts of this vault's wallpaper only: found by the script path in their command line
$mine = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.ToLowerInvariant().Contains($dst.ToLowerInvariant()) }
foreach ($p in $mine) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
Write-Host ("Stopped {0} script(s)" -f @($mine).Count)
$lib = Join-Path $env:LOCALAPPDATA 'Lively Wallpaper\Library\wallpapers'
if (Test-Path -LiteralPath $lib) {
    foreach ($d in Get-ChildItem -LiteralPath $lib -Directory) {
        $j = Join-Path $d.FullName 'LivelyInfo.json'
        if ((Test-Path -LiteralPath $j) -and ((Get-Content -LiteralPath $j -Raw) -like ('*' + ($dst -replace '\\', '\\\\') + '*'))) { Remove-Item -LiteralPath $d.FullName -Recurse -Force; Write-Host "Removed Lively library entry $($d.Name)" }
    }
}
if ($Files -and (Test-Path -LiteralPath $dst)) { Remove-Item -LiteralPath $dst -Recurse -Force; Write-Host "Removed $dst" }
Write-Host 'Pick another wallpaper in Lively if it is still showing this one.'
