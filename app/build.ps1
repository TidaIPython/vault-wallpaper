# Makes the app: app\dist\VaultWallpaper (the folder) and app\dist\VaultWallpaper.zip (to hand out). Needs the .NET SDK,
# only for building; the finished app needs nothing that Windows 10 and 11 do not already have.
#   powershell -ExecutionPolicy Bypass -File app\build.ps1 [-Install]      -Install also puts it on this PC and starts it
param([switch]$Install)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; $repo = Split-Path -Parent $here
$dist = Join-Path $here 'dist\VaultWallpaper'; $out = Join-Path $here 'bin\out'
& dotnet build (Join-Path $here 'VaultWallpaper.csproj') -c Release -o $out -v quiet --nologo
if ($LASTEXITCODE) { throw 'The app did not build.' }
if (Test-Path -LiteralPath $dist) { Remove-Item -LiteralPath $dist -Recurse -Force }
$engine = Join-Path $dist 'engine'; [void](New-Item -ItemType Directory -Path $engine)
foreach ($f in 'VaultWallpaper.exe', 'VaultWallpaper.exe.config', 'Microsoft.Web.WebView2.Core.dll', 'Microsoft.Web.WebView2.WinForms.dll', 'WebView2Loader.dll', 'ui') { Copy-Item -LiteralPath (Join-Path $out $f) -Destination $dist -Recurse }
# the page, its scripts and the starter vault: only what is in the repo, never what a running wallpaper wrote beside them
foreach ($f in (& git -C $repo ls-files setup.ps1 wallpaper starter-vault)) {
    $f = $f.Trim('"'); $to = Join-Path $engine $f; $dir = Split-Path -Parent $to
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir) }; Copy-Item -LiteralPath (Join-Path $repo $f) -Destination $to
}
Compress-Archive -Path $dist -DestinationPath "$dist.zip" -Force
"Built: $dist ({0:0.0} MB zipped)" -f ((Get-Item "$dist.zip").Length / 1MB)
# not with -Wait: that would wait for the app itself too
if ($Install) { $p = Start-Process -FilePath (Join-Path $dist 'VaultWallpaper.exe') -ArgumentList '--install', '--tray' -PassThru; $p.WaitForExit(); 'Installed and started' }
