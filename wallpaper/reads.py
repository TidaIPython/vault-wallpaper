"""Which notes were read or changed today, by whom and when, for the label under a note on the wallpaper.

Run every minute by run-hidden.vbs. It goes through what the chats of today left behind on this PC and keeps only note
names, times and the assistant's name: Claude Code's transcripts (~/.claude/projects), Codex's (~/.codex/sessions), the
activity files of online assistants beside this script, and the Read and Changed lists of today's session notes. A note
counts as read when a chat opened it with a tool or named it in a command that shows files. Only new lines are looked at;
the tally lives in %LOCALAPPDATA%/VaultWallpaper/reads-state.json and starts again each day. Writes reads-data.js.
"""
import fnmatch, glob, json, os, re, sys, time
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser('~')
STATE = os.path.join(os.environ.get('LOCALAPPDATA', HERE), 'VaultWallpaper', 'reads-state.json')
OUT = os.path.join(HERE, 'reads-data.js')
SKIP = re.compile(r'/(templates|_tools|_wallpaper|_outputs|\.obsidian|\.trash|\.git)/')
SHOW = re.compile(r'(?<![\w-])(cat|head|tail|sed|awk|less|more|nl|bat|grep|rg|diff|get-content|gc|type|select-string|read_text|readalltext|readalllines|readfile(?:sync)?|open|rd)(?![\w-])')
WHOLE = re.compile(r'(?<![\w-])(cat|head|tail|sed|less|more|bat|get-content|gc|type)(?![\w-])')
COUNT = re.compile(r'(?<![\w-])(grep|rg)\s+(-\w+\s+)*-\w*[clqL]')      # only counts or lists, shows no text
WRITE = re.compile(r'sed\s+-i|set-content|add-content|out-file|write_text|writealltext|appendalltext|>>?\s*["\'a-z.~/$]')


def norm(s): return re.sub(r'/{2,}', '/', re.sub(r'\\(?= )', '', s).replace('\\', '/')).lower()


def full(p, base=''):
    p = norm(p).strip().strip('"\'')
    p = re.sub(r'^(~|\$home|\$env:userprofile|%userprofile%)(?=/|$)', norm(HOME), p)
    p = re.sub(r'^/([a-z])/', r'\1:/', p)
    if not re.match(r'[a-z]:/', p): p = (base.rstrip('/') + '/' + p) if base else p
    return os.path.normpath(p).replace('\\', '/').lower() if p else ''


def vaults():
    v = [(None, os.path.dirname(HERE))]
    try:
        with open(os.path.join(HERE, 'vaults.json'), encoding='utf-8-sig') as f: v += [(x['name'], x['path']) for x in json.load(f) if x.get('kind') != 'project']
    except (OSError, ValueError, KeyError): pass
    return v


def js(f):
    try:
        with open(os.path.join(HERE, f), encoding='utf-8-sig') as h: x = h.read()
        return json.JSONDecoder().raw_decode(x[re.search(r'=\s*', x).end():])[0]
    except (OSError, ValueError, AttributeError): return {}


class Tally:
    def __init__(s, day):
        s.day = day; s.d = {'day': time.strftime('%Y-%m-%d', time.localtime(day)), 'files': {}, 'notes': {}}
        try:
            with open(STATE, encoding='utf-8') as f: old = json.load(f)
            if old.get('day') == s.d['day']: s.d = old
        except (OSError, ValueError): pass
        s.others = [a for a in js('assistants-data.js') or [] if isinstance(a, dict) and a.get('id')]      # besides Claude Code and Codex
        s.paths = {}; s.roots = []; s.names = {}      # full path -> id; vault folders; (vault, name) -> id
        for name, root in vaults():
            r = full(root); s.roots.append((r, name))
            for p in glob.glob(os.path.join(glob.escape(root), '**', '*.md'), recursive=True):
                q = full(p)
                if SKIP.search(q[len(r):]): continue
                b = os.path.splitext(os.path.basename(p))[0]; i = (name + ' \u25b8 ' if name else '') + b
                s.paths[q] = i; s.names[(name, b.lower())] = i

    def born(s, q):       # a pattern such as *.md cannot have shown a note that was made later
        try: return os.path.getctime(q)
        except OSError: return 0

    def mark(s, i, kind, t, who, weak=False):
        if not i or t < s.day: return
        n = s.d['notes'].setdefault(i, {}); old = n.get(kind)
        if weak and n: return
        if not old or t >= old[0]: n[kind] = [int(t), who]

    def command(s, text, base, t, who):
        """Notes named in a command. Relative names count from the folder the command runs in."""
        text = norm(text)
        if '.md' not in text: return
        home = norm(HOME); text = re.sub(r'(?<![\w.])(~|\$home|\$env:userprofile)(?=/)', lambda m: home, text)
        text = re.sub(r'(?<![\w:.])/([a-z])/', r'\1:/', text); script = '<<' in text or 'open(' in text
        for seg in re.split(r'\n|;|&&|\|', text):
            m = re.match(r'\s*(?:cd|pushd|set-location)\s+("[^"]+"|\'[^\']+\'|\S+)', seg)
            if m: base = full(m[1], base); continue
            if '.md' not in seg or not (SHOW.search(seg) or script) or COUNT.search(seg): continue
            made = re.search(r'open\([^()]*,\s*["\'][wax]', seg)
            kind = 'c' if made or WRITE.search(seg) and not WHOLE.search(re.sub(r'sed\s+-i', '', seg)) else 'r'
            for q, i in s.paths.items():
                at = seg.find(q)
                if at < 0 and base and q.startswith(base + '/'):
                    m = re.search(r'(?<![\w/+.:$*-])(?:\./)?' + re.escape(q[len(base) + 1:]) + r'(?![\w-])', seg); at = m.start() if m else -1
                    if at > 0 and seg[at - 1] in '"\'' and re.search(r'\+\s*["\']$', seg[:at]): at = -1      # joined to a folder not known here
                if at >= 0: s.mark(i, kind, t, who)
            if '*' in seg and WHOLE.search(seg):
                for w in re.findall(r'"[^"]*\*[^"]*\.md"|[^\s"\']*(?:"[^"]*"[^\s"\']*)*\*[^\s"\']*(?:"[^"]*"[^\s"\']*)*\.md', seg):
                    g = full(w.replace('"', ''), base)
                    for q, i in s.paths.items():
                        if q.count('/') == g.count('/') and fnmatch.fnmatchcase(q, g) and s.born(q) <= t: s.mark(i, 'r', t, who)

    def path(s, p, base, kind, t, who): s.mark(s.paths.get(full(str(p or ''), base)), kind, t, who)

    def claude(s, o, st, t):
        base = full(o.get('cwd') or ''); m = o.get('message') or {}
        if o.get('type') != 'assistant' or not isinstance(m.get('content'), list): return
        for b in m['content']:
            if not isinstance(b, dict) or b.get('type') != 'tool_use' or not isinstance(b.get('input'), dict): continue
            i, n = b['input'], b.get('name')
            if n in ('Read', 'Grep'): s.path(i.get('file_path') or i.get('path'), base, 'r', t, 'Claude')
            elif n in ('Edit', 'Write', 'MultiEdit'): s.path(i.get('file_path'), base, 'c', t, 'Claude')
            elif n in ('Bash', 'PowerShell'): s.command(str(i.get('command') or ''), base, t, 'Claude')

    def codex(s, o, st, t):
        p = o.get('payload') or {}
        if o.get('type') in ('session_meta', 'turn_context'):
            if p.get('cwd'): st['cwd'] = full(p['cwd'])
            return
        base = st.get('cwd', ''); who = next((a.get('name') or a['id'] for a in s.others for r, n in s.roots if a.get('tool') == 'codex' and n and n == a.get('vault') and (base + '/').startswith(r + '/')), 'Codex')
        if o.get('type') != 'response_item' or p.get('type') not in ('function_call', 'custom_tool_call'): return
        x = str(p.get('arguments') or p.get('input') or '')
        if p.get('name') == 'apply_patch' or '*** Begin Patch' in x:
            for f in re.findall(r'\*\*\* (?:Add|Update) File: (.+?\.md)', x): s.path(re.sub(r'\\\\', r'\\', f), base, 'c', t, who)
            return
        m = re.search(r'workdir["\']?\s*:\s*["\'`]([^"\'`]+)', x)
        s.command(x.replace('\\n', '\n').replace('\\"', '"'), full(m[1]) if m else base, t, who)

    def follow(s, files, fn, need):
        for p in files:
            try:
                size = os.path.getsize(p)
                if os.path.getmtime(p) < s.day: continue
                st = s.d['files'].setdefault(p, {'at': 0})
                if size < st['at']: st['at'] = 0
                if size == st['at']: continue
                with open(p, 'rb') as f:
                    f.seek(st['at'])
                    for line in f:
                        if not line.endswith(b'\n'): break
                        st['at'] += len(line)
                        if not any(k in line for k in need): continue
                        try: o = json.loads(line); t = datetime.fromisoformat(o['timestamp'].replace('Z', '+00:00')).timestamp()
                        except (ValueError, KeyError, TypeError, AttributeError): continue
                        fn(o, st, t)
            except OSError: continue

    def online(s):
        by = {n or os.path.basename(os.path.dirname(HERE)): n for _, n in s.roots}
        def add(v, n, k, t, who):
            if v in by and n: s.mark(s.names.get((by[v], str(n).lower())), 'c' if k == 'write' else 'r', t, who)
        for a, l in js('assistant-activity-data.js').items():
            for e in l: add(e.get('v'), e.get('n'), e.get('k'), e.get('t', 0), a.capitalize())
        for f in glob.glob(os.path.join(HERE, '*-activity-data.js')):
            a = os.path.basename(f)[:-len('-activity-data.js')]; d = js(os.path.basename(f)) if a != 'assistant' else {}
            for e in d.get('events') or []:
                try: t = datetime.fromisoformat(e['time']).timestamp()
                except (KeyError, ValueError): continue
                add(e.get('vault'), e.get('note'), e.get('kind'), t, a.capitalize())

    def sessions(s):
        """What a chat says itself in its session note; only for notes without a better trace."""
        for name, root in vaults():
            for p in glob.glob(os.path.join(glob.escape(root), 'Sessions', '*.md')):
                t = os.path.getmtime(p)
                if t < s.day: continue
                with open(p, encoding='utf-8-sig', errors='replace') as f: x = f.read()
                w = re.search(r'(?m)^who:\s*(.+?)\s*$', x); w = re.search('|'.join(['Claude', 'Codex'] + [re.escape(x) for a in s.others for x in (a.get('name'), a.get('signs')) if x]), w[1]) if w else None; who = w[0] if w else 'a chat'
                for head, kind in (('Read', 'r'), ('Changed', 'c')):
                    m = re.search(r'(?ms)^## ' + head + r'\s*$(.*?)(?=^## |\Z)', x)
                    for l in re.findall(r'\[\[([^\]|#]+)', m[1] if m else ''):
                        b = l.strip().split('/')[-1].lower(); s.mark(s.names.get((name, b)) or s.names.get((None, b)), kind, t, who, True)

    def save(s):
        for p in [p for p in s.d['files'] if not os.path.exists(p)]: del s.d['files'][p]
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        notes = dict(s.d['notes'])
        for q, i in s.paths.items():      # no trace of a chat, but the file itself changed today: say so, without a name
            try: t = os.path.getmtime(q)
            except OSError: continue
            if i not in notes and t >= s.day: notes[i] = {'c': [int(t), '']}
        for p, x in ((STATE, json.dumps(s.d)), (OUT, 'window.READS = ' + json.dumps({'day': s.d['day'], 'notes': notes}) + ';')):
            with open(p + '.tmp', 'w', encoding='utf-8') as f: f.write(x)
            os.replace(p + '.tmp', p)


def main():
    import msvcrt
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE + '.lock', 'a+b') as k:
        k.seek(0)
        try: msvcrt.locking(k.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError: return            # the last run is still at it
        n = time.localtime(); s = Tally(time.mktime((n.tm_year, n.tm_mon, n.tm_mday, 0, 0, 0, 0, 0, -1)))
        s.follow(glob.glob(os.path.join(HOME, '.claude', 'projects', '**', '*.jsonl'), recursive=True), s.claude, (b'.md',))
        s.follow(glob.glob(os.path.join(HOME, '.codex', 'sessions', '*', '*', '*', '*.jsonl')), s.codex, (b'.md', b'"turn_context"', b'"session_meta"'))
        s.online(); s.sessions(); s.save()


if __name__ == '__main__': main()
