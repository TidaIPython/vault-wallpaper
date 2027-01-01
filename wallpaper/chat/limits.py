# Asks Claude Code and Codex how much of their 5-hour and weekly limits is used, for the wallpaper's token panel and for
# usage.py. update-graph.ps1 starts it every five minutes while no game is open. Both questions are answered by the tools
# themselves without a model, so they use no tokens: "/usage" for Claude Code, account/rateLimits/read for Codex.
# Before this, Claude's figures changed only while a chat was open in a command window, and went stale otherwise.
# Only percentages and reset times are kept: claude-limits-data.js and codex-limits-data.js beside the page.
import datetime, json, os, re, shutil, subprocess, sys, tempfile, threading, time
from pathlib import Path
WALL = Path(__file__).resolve().parent.parent
HIDE = 0x08000000


def when(text, now):
    """'Dec 31, 9pm', 'Jan 3, 2027, 4:30pm' or '9pm', in the PC's own time -> seconds."""
    m = re.match(r'(?:([A-Z][a-z]{2}) (\d{1,2}),? (?:(\d{4}),? )?(?:at )?)?(\d{1,2})(?::(\d\d))? ?([ap]m)', text.strip(), re.I)
    if not m: return None
    mon, day, year, h, mi, ap = m.groups(); n = datetime.datetime.fromtimestamp(now)
    d = n.replace(hour=int(h) % 12 + (12 if ap.lower() == 'pm' else 0), minute=int(mi or 0), second=0, microsecond=0)
    if mon:
        d = d.replace(year=int(year or n.year), month='jan feb mar apr may jun jul aug sep oct nov dec'.split().index(mon.lower()) + 1, day=int(day))
        if not year and d < n - datetime.timedelta(days=30): d = d.replace(year=n.year + 1)
    elif d < n: d += datetime.timedelta(days=1)
    return int(d.timestamp())


def claude_figures(text, now):
    got = {}
    for k, name in (('h5', r'Current session'), ('wk', r'Current week \(all models\)')):
        m = re.search(name + r': *([\d.]+)% used([^\n]*)', text)
        if not m: continue
        r = re.search(r'resets (.+)', m.group(2)); r = when(r.group(1), now) if r else None
        if r or not float(m.group(1)): got[k] = {'u': float(m.group(1)), 'r': r or 0}      # nothing used yet: no reset time
    return got


def codex_figures(o):
    l = ((o.get('result') or {}).get('rateLimitsByLimitId') or {}).get('codex') or (o.get('result') or {}).get('rateLimits') or {}
    got = {}
    for w in (l.get('primary'), l.get('secondary')):
        k = {300: 'h5', 10080: 'wk'}.get((w or {}).get('windowDurationMins'))
        if k and w.get('usedPercent') is not None: got[k] = {'u': w['usedPercent'], 'r': w.get('resetsAt') or 0}
    return got


def real(name, pattern):
    """The program itself instead of npm's .cmd around it, so that stopping it leaves nothing running."""
    exe = shutil.which(name)
    return next((str(p) for p in (Path(exe).parent / 'node_modules').glob(pattern)), exe) if exe else None


def ask_claude():
    exe = real('claude', '@anthropic-ai/claude-code/bin/claude.exe')
    if not exe: return {}
    p = subprocess.run([exe, '-p', '/usage', '--no-session-persistence', '--output-format', 'json'], stdin=subprocess.DEVNULL, capture_output=True, timeout=60, cwd=tempfile.gettempdir(), creationflags=HIDE)
    return claude_figures(json.loads(p.stdout.decode('utf-8', 'replace')).get('result') or '', time.time())


def ask_codex():
    exe = real('codex', '@openai/codex/node_modules/@openai/*/vendor/*/bin/codex.exe')
    if not exe: return {}
    p = subprocess.Popen([exe, 'app-server'], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, cwd=tempfile.gettempdir(), creationflags=HIDE)
    stop = threading.Timer(45, p.kill); stop.start()
    def say(o): p.stdin.write((json.dumps(o) + '\n').encode()); p.stdin.flush()
    try:
        say({'id': 1, 'method': 'initialize', 'params': {'clientInfo': {'name': 'wallpaper', 'version': '1'}}})
        for l in p.stdout:
            try: o = json.loads(l)
            except ValueError: continue
            if o.get('id') == 1: say({'method': 'initialized'}); say({'id': 2, 'method': 'account/rateLimits/read'})
            elif o.get('id') == 2: return codex_figures(o)
        return {}
    finally: stop.cancel(); p.kill()


def keep(name, var, ask):
    try: got = ask()
    except Exception as e: print(name, type(e).__name__, e); return
    if not got: print(name, 'no figures'); return
    if name == 'codex': got['at'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.000Z')
    f = WALL / f'{name}-limits-data.js'; t = f.with_suffix('.tmp')
    t.write_text(f'window.{var} = ' + json.dumps(got, separators=(',', ':')) + ';', encoding='utf-8'); os.replace(t, f); print(name, got)


if __name__ == '__main__':
    jobs = [threading.Thread(target=keep, args=a) for a in (('claude', 'CLAUDELIMITS', ask_claude), ('codex', 'CODEXLIMITS', ask_codex))]
    for j in jobs: j.start()
    for j in jobs: j.join()
