# Setting this up for someone: instructions for an AI assistant

You are reading this because a person gave you a link to this repo and asked you to set up the vault wallpaper for them. Follow these steps as written. The whole thing takes one or two minutes of their time. Do not design anything new, do not write your own scripts, and do not change the files in this repo: everything needed is here, and `setup.ps1` does the work once you give it the answers.

If you can only read this page and cannot run commands on their PC, give the person the **By hand** section at the end instead.

## What this is

A desktop wallpaper for Windows, shown by Lively Wallpaper, that draws an Obsidian vault (a folder of markdown notes) as a live 3D graph and shows AI coding chats, Claude Code and Codex, as bright cores wired to the notes they read. It also opens a real chat in a window set into the desktop. Everything is local; nothing is sent anywhere. The README explains the rest, but you do not need it to do the setup.

## Step 1: check the PC

Run, in PowerShell:

```
Get-Command claude, codex -ErrorAction SilentlyContinue | Select-Object Name, Source
Get-AppxPackage -Name OpenAI.Codex | Select-Object -ExpandProperty InstallLocation
Test-Path 'C:\Program Files\Lively Wallpaper\Lively.exe'; Test-Path "$env:LOCALAPPDATA\Lively Wallpaper\Library"
```

This tells you which AI tools are installed (the Codex app counts as Codex) and whether Lively is. Nothing here needs to be installed for the setup to run; the setup says what is missing and how to get it. If Lively is missing, tell the person to install it from the Microsoft Store (search "Lively Wallpaper", free) and carry on; the wallpaper can be picked in Lively afterwards.

## Step 2: ask the person four questions

Ask them all at once, in plain words, with the defaults shown. Accept short answers.

1. **Which AI do you use with this?** Claude Code, Codex (ChatGPT), or both. Default: the ones found in step 1; if both are there, both.
2. **Where should the vault live?** An Obsidian vault they already have, or a new folder. Default: `Documents\<project name> Vault`. A folder with no notes gets a starter vault made for it; an existing vault is left as it is and only gets the few files the wallpaper depends on, if they are missing.
3. **Which project should be visible?** The folder where its code lives, if there is one. Chats in that folder then show on the wallpaper under the project's name. If they have no project folder, "none".
4. **Where do the project's pictures and clips land?** A folder such as `Downloads\<project>` or the project's `screenshots` folder, if there is one. The wallpaper shows the newest ones. If none, "none".

If they named a project folder, also ask: **may the setup put two small files, `CLAUDE.md` and `AGENTS.md`, in that folder?** They only say "read the vault's CLAUDE.md first". This is what makes the AI use the vault when it is started in the project instead of in the vault. Default yes. If the folder already has either file, the setup does not touch it and prints the one line to add.

## Step 3: get the repo and run the setup

```
cd $env:USERPROFILE\Documents
git clone https://github.com/TidaIPython/vault-wallpaper.git
cd vault-wallpaper
powershell -ExecutionPolicy Bypass -File setup.ps1 -Vault "<vault folder>" -Tool <claude|codex|both> -ProjectFolder "<project folder or none>" -OutputsFolder "<outputs folder or none>" -LinkProject -Yes
```

Leave `-LinkProject` out if they said no to the two files. Without git, download the ZIP from the repo page and unzip it instead of cloning.

`-Yes` makes the setup take the parameters without asking anything. It then:

- makes the starter vault if the folder has no notes (Home, Current State, Owner Rules, Backlog, Log, templates, playbooks, and the `CLAUDE.md` that tells an AI how to work there and to leave a session note every time);
- copies the wallpaper into `<vault>\_wallpaper` and writes `settings.json` from the answers;
- makes a scheduled task named `<vault name> wallpaper` that keeps the graph current every minute, and starts it;
- adds the page to Lively's library and asks Lively to show it.

Read its output. Green lines are done, yellow lines need the person's attention (a missing tool, Lively not found). Pass the yellow lines on to them in plain words.

## Step 4: check that it works

```
Get-ScheduledTask -TaskName "<vault name> wallpaper" | Select-Object State
Get-Content "<vault>\_wallpaper\live-data.js" | Select-Object -First 1
Get-Content "<vault>\_wallpaper\settings.json"
```

The task should be Ready or Running, `live-data.js` should exist within a minute, and `settings.json` should hold their answers. If the desktop did not change, tell them: open Lively, find the entry named after the vault in the library and click it. In Lively's settings, under Wallpaper → Input, the wallpaper must be allowed to receive the mouse for hovering, dragging and clicking to work.

## Step 5: tell them how it is meant to be used

In a few lines, in your own words:

- Start Claude Code or Codex in the vault folder or in the project folder, or click `› claude` or `› codex` at the bottom right of the wallpaper. The chat appears as a core, and every note it reads lights up with a string to it.
- The vault's `CLAUDE.md` asks every AI session to read `Current State` and `Owner Rules` first, to write decisions down in the owner's own words, and to leave one note per session in `Sessions/` listing what it read and changed. That trail is what the wallpaper draws when no chat is live.
- Pictures and clips go in `<vault>\_outputs` or the outputs folder they named, and show up on the wallpaper.
- To stop it: `remove.ps1` in the repo folder, or delete the scheduled task and pick another wallpaper in Lively.

Then open the vault's `CLAUDE.md` yourself and follow it from now on, including the session note, if you are the AI they will use with this vault.

## By hand (no AI able to run commands)

1. Install Lively Wallpaper from the Microsoft Store (free).
2. On the repo page click Code → Download ZIP, unzip it anywhere.
3. Right-click `setup.ps1` → Run with PowerShell. It asks the four questions above and does the rest.
4. If the desktop did not change, open Lively, find the entry named after the vault and click it.

**The app.** The same wallpaper also comes as one program, with no Lively and no scheduled task needed. If the person prefers that, point them to **Download** in `README.md`: they download the zip, extract it and double-click `VaultWallpaper.exe`. Windows may warn that it is not signed; let the person decide about that themselves, do not click or bypass it for them. A vault you already set up with `setup.ps1` is connected as it is.
