"""Who can work and who is out of usage, so that no assistant waits for one that cannot answer.

  usage                          show everybody
  usage out codex                out of usage (add a time if known: usage out codex 06:45, or "2027-01-02 09:00")
  usage back codex               can work again

The list is Handoff/Usage.md in the vault this folder lies in: plain text, one line per assistant, which anybody may also
edit by hand. "usage auto" is run every minute by run-hidden.vbs: for Claude Code and Codex it marks them out when their
own limits, as the wallpaper knows them, are 95% used, and back when those reset. Nothing is guessed for the others; one that
gave a time counts as back when that has passed. Writes usage-data.js for the page. Times are this PC's local time.
"""
import json, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
FILE = os.path.join(os.path.dirname(HERE), 'Handoff', 'Usage.md')
FULL = 95           # percent used from which one counts as out
HOLD = 1800         # seconds during which a word given by hand is not overruled by the limits
F = '%Y-%m-%d %H:%M'
HEAD = """---
type: meta
---
# Usage

Who can work and who is out of usage. Look here before you wait for another assistant or give it work.

- **One that is out:** do not wait for it and give it nothing. Take over its part, or park it with a line in [[Messages]], and go on.
- **One that is silent:** no answer to a message or no sign of work for 30 minutes counts as out for that piece of work.
- **You are running low:** say what is finished and what is not in [[Messages]], drop your claims, then mark yourself out.
- On the PC: `usage`, `usage out codex 06:45`, `usage back codex`. Elsewhere: change the line under your name, in the same form. Times are the PC's local time.
- Claude Code and Codex are also marked by the PC, from their real limits. The others are only what somebody wrote.
"""


def read(p):
    with open(p, encoding='utf-8-sig', newline='') as f: return f.read().replace('\r\n', '\n')


def write(p, t):
    try:
        if read(p) == t: return
    except OSError: pass
    with open(p + '.tmp', 'w', encoding='utf-8', newline='') as f: f.write(t)
    os.replace(p + '.tmp', p)


def stamp(s):
    try: return time.mktime(time.strptime(s, F))
    except (ValueError, TypeError, OverflowError): return None


def js(name):
    try: t = read(os.path.join(HERE, name)); return json.JSONDecoder().raw_decode(t[re.search(r'=\s*', t).end():])[0]
    except (OSError, ValueError, AttributeError): return None


def names():
    return ['Claude Code', 'Codex'] + [a.get('name') or a.get('id') for a in js('assistants-data.js') or []]


def entries(t):
    """[name, line] for each '## name' and the first line of text under it."""
    return [[m[1].strip(), m[2].strip()] for m in re.finditer(r'(?m)^## +(.+)\n+(?!#)(.+)$', t)]


def parse(line):
    g = lambda k: (re.search(k + r' (\d{4}-\d\d-\d\d \d\d:\d\d)', line) or [0, None])[1]
    return {'out': bool(re.match(r'\W*out\b', line, re.I)), 'since': g('since'), 'back': g('back'), 'pc': 'by its limits' in line}


def line(out, back=None, by='by hand'):
    return ('out of usage' if out else 'can work') + ' · since ' + time.strftime(F) + (' · back ' + back if out and back else '') + ' · ' + by


def put(t, name, new):
    return re.sub(r'(?m)^(## +' + re.escape(name) + r'\n+)(?!#).+$', lambda m: m[1] + new, t, count=1)


def limits():
    """{'claude': None or the time its full limit resets}; an assistant the PC has no figures for is left out."""
    l = ((js('live-data.js') or {}).get('tokens') or {}).get('limits') or {}; r = {}; now = time.time()
    for k in ('claude', 'codex'):
        w = [x for x in (l.get(k) or {}).values() if isinstance(x, dict) and x.get('r')]
        if w: r[k] = max([x['r'] for x in w if x.get('u', 0) >= FULL and x['r'] > now], default=None)
    return r


def auto(t):
    lim = limits(); now = time.time()
    for name, l in entries(t):
        s = parse(l); k = name.lower().split()[0]; new = None; back = stamp(s['back'])
        fresh = not s['pc'] and stamp(s['since']) is not None and now - stamp(s['since']) < HOLD
        full = lim.get(k); until = time.strftime(F, time.localtime(full + 59)) if full else None
        if s['out']:
            if back and back <= now: new = line(False, by='its time has passed')
            elif s['pc'] and k in lim and not full: new = line(False, by='by its limits')
            elif full and not s['back']: new = l + ' · back ' + until
        elif full and not fresh: new = line(True, until, 'by its limits')
        if new: t = put(t, name, new)
    return t


def main(a):
    try: t = read(FILE)
    except OSError:
        os.makedirs(os.path.dirname(FILE), exist_ok=True)
        t = HEAD + ''.join('\n## ' + n + '\n\n' + line(False) + '\n' for n in names())
    cmd = a[0].lower() if a else 'show'
    if cmd in ('out', 'back'):
        who = a[1].lower() if len(a) > 1 else ''
        hit = [n for n, _ in entries(t) if who and who in re.findall(r'[a-z0-9]+', n.lower())]
        if len(hit) != 1: print('Say who: ' + ', '.join(n for n, _ in entries(t))); return 2
        when = ' '.join(a[2:]).strip() or None
        if when and re.fullmatch(r'\d?\d:\d\d', when):
            when = time.strftime('%Y-%m-%d ') + when.zfill(5)
            if stamp(when) and stamp(when) <= time.time(): when = time.strftime('%Y-%m-%d ', time.localtime(time.time() + 86400)) + when[11:]
        if when and not stamp(when): print('The time as 06:45 or 2027-01-02 09:00'); return 2
        t = put(t, hit[0], line(cmd == 'out', when))
    elif cmd not in ('show', 'auto'): print(__doc__); return 2
    t = auto(t); write(FILE, t); e = [(n, parse(l), l) for n, l in entries(t)]
    write(os.path.join(HERE, 'usage-data.js'), 'window.USAGE = ' + json.dumps([{'name': n, 'back': s['back']} for n, s, _ in e if s['out']]).replace('<', '\\u003c') + ';')
    if cmd != 'auto': print('\n'.join((n + ':').ljust(16) + l.replace('·', '|') for n, _, l in e))
    return 0


if __name__ == '__main__': sys.exit(main(sys.argv[1:]))
