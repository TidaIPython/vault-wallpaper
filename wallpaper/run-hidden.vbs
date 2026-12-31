' Runs update-graph.ps1 without showing a window, and starts the live watcher (watch-live.ps1) if it is not
' already running. Started every minute by the scheduled task the setup made (named after the vault).
Set fso = CreateObject("Scripting.FileSystemObject")
here = fso.GetParentFolderName(WScript.ScriptFullName)
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & here & "\update-graph.ps1""", 0, False
' The watcher exits at once if another copy is already running, so starting it every minute is safe.
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & here & "\watch-live.ps1""", 0, False
' Optional: a private GitHub copy of the vaults for an online assistant (vault-sync.py, set up in vault-sync.json).
' It exits at once if it is already running or if a file "sync-off.txt" lies beside it.
If fso.FileExists(here & "\vault-sync.json") Then
    On Error Resume Next
    sh.Run "pythonw.exe """ & here & "\vault-sync.py""", 0, False
    On Error Goto 0
End If
' Who is out of usage (usage.py), for the assistants and the page. Needs Python; without it nothing happens.
On Error Resume Next
sh.Run "pythonw.exe """ & here & "\usage.py"" auto", 0, False
On Error Goto 0
' Which notes were read or changed today (reads.py), for the label under a note. Also needs Python.
On Error Resume Next
sh.Run "pythonw.exe """ & here & "\reads.py""", 0, False
On Error Goto 0
' The wheel helper passes mouse-wheel steps over the desktop to the wallpaper. It also exits at once if it is
' already running, if Lively is not running, or if a file "wheel-off.txt" lies beside it.
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & here & "\wheel-helper.ps1""", 0, False
