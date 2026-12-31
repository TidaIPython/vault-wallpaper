# Which files of a project folder the wallpaper shows (add-project.ps1), and the name each has there. Used by update-graph.ps1
# and watch-live.ps1, so both give a file the same name. Only looks: nothing in the project is ever changed.
# Top folders first, at most $Max files: code, notes and settings in text form. Left out: hidden files and folders, built or
# downloaded folders, big files, and files whose name says they hold keys or passwords.
$projectTypes = @{}; '.md .txt .lua .luau .js .mjs .cjs .ts .tsx .jsx .vue .svelte .py .ipynb .cs .c .h .cc .cpp .hpp .java .kt .go .rs .rb .php .swift .dart .r .jl .gd .scala .ex .html .css .scss .less .json .yml .yaml .toml .xml .sql .sh .ps1 .bat .vbs .ino .tex .csv .rst'.Split(' ') | ForEach-Object { $projectTypes[$_] = 1 }
$projectSkip = '^(\..*|_outputs|node_modules|bower_components|dist|build|out|bin|obj|target|vendor|venv|env|__pycache__|site-packages|coverage|packages|Library|Temp|Logs|DerivedData|outputs-cache)$'
$projectSecret = '(?i)(^\.|secret|credential|password|passwd|private.?key|api.?key|service.?account|token|\.lock$|-lock\.|\.min\.)'
function Get-ProjectFiles([string]$root, [int]$max = 300) {
    $root = $root.TrimEnd('\'); $had = @{}; $found = New-Object System.Collections.ArrayList; $seen = 0
    $q = New-Object System.Collections.Queue; $q.Enqueue((New-Object System.IO.DirectoryInfo $root))
    while ($q.Count -and $found.Count -lt $max -and $seen -lt 3000) {
        $d = $q.Dequeue(); $seen++
        try { $files = @($d.GetFiles() | Sort-Object Name); $dirs = @($d.GetDirectories() | Sort-Object Name) } catch { continue }
        foreach ($f in $files) {
            if (-not $projectTypes.ContainsKey($f.Extension.ToLowerInvariant()) -or $f.Name -match $projectSecret -or $f.Length -gt 1MB) { continue }
            $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/'); $id = $f.Name; if ($had.ContainsKey($id)) { $id = $rel }; $had[$id] = 1
            [void]$found.Add(@{ id = $id; rel = $rel; file = $f }); if ($found.Count -ge $max) { break }
        }
        foreach ($s in $dirs) { if ($s.Name -notmatch $projectSkip -and -not ($s.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { $q.Enqueue($s) } }
    }
    return , $found
}
