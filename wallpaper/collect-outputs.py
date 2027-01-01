# Moves pictures and clips that were made outside the vault into its _outputs folder, where the wallpaper shows them.
# settings.json beside this file names the folders: "collectOutputsFrom": ["C:\\path\\to\\project\\shots"]. Without it
# nothing happens. update-graph.ps1 starts this every ten minutes while no game is open. A file is moved only when nothing
# in its folder was written for an hour, so a test that is still running keeps its pictures. Nothing is ever deleted or
# written over: a second file of the same name gets its time in the name.
import json, os, sys, time
from pathlib import Path
WALL = Path(__file__).resolve().parent
KINDS = {'.png', '.jpg', '.jpeg', '.webp', '.gif', '.mp4', '.webm', '.pdf'}


def collect(source, target, wait=3600, now=None):
    now = now or time.time(); moved = 0
    files = [p for p in source.rglob('*') if p.is_file()]
    if not files or now - max(p.stat().st_mtime for p in files) < wait: return 0
    for p in files:
        if p.suffix.lower() not in KINDS: continue
        to = target / p.relative_to(source)
        if to.exists(): to = to.with_name(f'{to.stem} {time.strftime("%Y-%m-%d %H%M%S", time.localtime(p.stat().st_mtime))}{to.suffix}')
        if to.exists(): continue
        try: to.parent.mkdir(parents=True, exist_ok=True); os.rename(p, to); moved += 1      # on another disk, or open in a program: stays where it is
        except OSError: pass
    return moved


if __name__ == '__main__':
    try: folders = json.loads((WALL / 'settings.json').read_text(encoding='utf-8-sig')).get('collectOutputsFrom') or []
    except (OSError, ValueError): folders = []
    for f in folders:
        f = Path(os.path.expandvars(f))
        if f.is_dir(): print(collect(f, WALL.parent / '_outputs' / 'Test pictures' / f.parent.name), 'moved from', f)
