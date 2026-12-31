---
type: meta
---
# About the wallpaper

`_wallpaper/index.html` draws this vault as a live 3D graph for the desktop, shown by the free app Lively Wallpaper. Every note is a dot, every link a line, and each AI chat that uses the vault is a bright core with a string to every note it touched: purple for Claude Code, green for Codex. The newest session note lights up its notes when nothing is live.

Everything it does is local: scripts beside the page read the chat transcripts on this PC and the notes in this folder, and send nothing anywhere.

- The full description, the settings and how to stop it are in the project's README, in the folder you installed from.
- `_wallpaper/settings.json` holds this vault's name and the extra folders to show pictures from.
- To stop it: delete the scheduled task named after this vault in Task Scheduler, end the hidden `powershell.exe` that runs `watch-live.ps1`, and pick another wallpaper in Lively. Or run `remove.ps1` from the installer's folder.
