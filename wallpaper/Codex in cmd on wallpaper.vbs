' Double-click to open a new Codex chat (OpenAI's command line tool) in a command window in the wallpaper's chat panel
' (the same as clicking the panel's "codex" line). If one is already open it is brought back instead. Its X ends that chat.
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & Replace(WScript.ScriptFullName, "Codex in cmd on wallpaper.vbs", "chat\cmd-host.ps1") & """ -Tool codex", 0, False
