---
type: meta
---
# About this vault

## Why it is built this way

- **Three layers.** Sources that are never edited, notes the AI keeps current (`Systems/`, `Decisions/`), and a short instruction file (`CLAUDE.md`, which `AGENTS.md` points to so that every assistant finds it).
- **State, not memory.** One small page of what is true now ([[Current State]]) and one list of open work ([[Backlog]]). The gain is not that the AI remembers more; it is that there is one current answer to check against.
- **One home for each fact.** Two notes that disagree are the most common failure. So rules stay in [[Owner Rules]], numbers stay in the code, and everything else links.
- **Decisions keep the owner's words.** AI suggestions wait in `Inbox/` until adopted, so a shortcut never quietly becomes a decision.
- **A trail.** Every session writes a note in `Sessions/` listing what it read and changed. The desktop wallpaper is drawn from these notes and from the chats themselves.
- **Plain markdown.** No plugin is needed. AI tools write plain files reliably and plugin syntax unreliably.

## What is in each folder

| Folder | What | Who writes it |
|---|---|---|
| (top) | Home, CLAUDE, Current State, Owner Rules, Backlog, Log | AI, each session |
| `Systems/` | One note per part of the project | AI, when something changes |
| `Decisions/` | One note per decision by the owner | AI, in the owner's words |
| `Inbox/` | Ideas and proposals, not yet true | Anyone |
| `Sessions/` | One note per AI session | AI, every session |
| `Playbooks/` | Short procedures | Rarely changed |
| `Templates/` | Shapes for new notes | Rarely changed |
| `_outputs/` | Pictures and clips the work produces; the wallpaper shows the newest | AI or owner |
| `_wallpaper/` | The desktop wallpaper's page and scripts | The installer |

## Using it

- **In Obsidian**: choose "Open folder as vault" and pick this folder.
- **With an AI assistant**: start Claude Code or Codex in this folder, or point it here alongside the project's code. It reads `CLAUDE.md` (or `AGENTS.md`, which points to it) and goes from there.
