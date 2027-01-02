"""Keeps a private GitHub copy of the vaults, both ways, so an online assistant can read and change notes.

Started every minute by run-hidden.vbs; exits if it runs already, if vault-sync.json is missing or if sync-off.txt lies
beside it. vault-sync.json (private): {"repo": "owner/name", "assistant": "duet", "exclude": ["Vault/folder/*.json"]}.
The vaults are this one and those in vaults.json. It works in a clone of its own under %LOCALAPPDATA%\\VaultWallpaper\\sync.

Goes up: every file of the vaults except folders starting with a dot, _wallpaper, what "exclude" names, files over 50 MB
and text that looks like it holds a key. Never pushes to a repository that is not private.
Comes down: notes, pictures, clips and tables only. Instruction files (CLAUDE.md, AGENTS.md) and anything that could run
stay as they are on this PC. Changed on both sides: this PC's version stays and the online one is put beside it.
doorbell.py is started with it, which wakes that assistant when a message for it went up.
Activity: an online change lights its note on the wallpaper; reads, and what it does elsewhere, come from
activity/<assistant>/<day>.log.
"""
import ctypes, fnmatch, json, msvcrt, os, re, shutil, subprocess, sys, time
from datetime import datetime, timezone, timedelta

HERE = os.path.dirname(os.path.abspath(__file__))
OFF = os.path.join(HERE, 'sync-off.txt')
CFG = os.path.join(HERE, 'vault-sync.json')
BASE = os.path.join(os.environ['LOCALAPPDATA'], 'VaultWallpaper', 'sync')
REPO = os.path.join(BASE, 'repo'); LOG = os.path.join(BASE, 'sync.log'); STATE = os.path.join(BASE, 'state.json')
OUT = os.path.join(HERE, 'assistant-activity-data.js')
ME = 'vault-sync@localhost'
ASK = 10            # seconds between looks at GitHub
BUSY = 4            # the same while the assistant is at work: something came in during the last 10 minutes
SEND = 60           # seconds between sending this PC's changes
FRESH = 300         # an online change older than this is taken over but not shown as live
MAX = 50 * 1024 * 1024
DOWN = {'.md', '.txt', '.csv', '.canvas', '.json', '.png', '.jpg', '.jpeg', '.webp', '.gif', '.mp4', '.webm', '.svg', '.pdf'}
KEEP = {'claude.md', 'agents.md', 'claude.local.md', 'gemini.md'}
SECRET = re.compile(rb'sk-ant-[A-Za-z0-9_-]{16}|sk-[A-Za-z0-9]{24}|gh[pousr]_[A-Za-z0-9]{24}|github_pat_[A-Za-z0-9_]{16}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30}|xox[bap]-[0-9A-Za-z-]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|_\|WARNING:-DO-NOT-SHARE|api/webhooks/\d{8,}/')
DOING = re.compile(r'^\S+Z\s+doing\s+(\S.{0,79})')
LINE = re.compile(r'^\S+Z\s+(read|write)\s+(.+?\.md)\s*$')


def log(*a):
    try:
        if os.path.exists(LOG) and os.path.getsize(LOG) > 300000: os.replace(LOG, LOG + '.old')
        with open(LOG, 'a', encoding='utf-8') as f: f.write(time.strftime('%Y-%m-%d %H:%M:%S ') + ' '.join(map(str, a)) + '\n')
    except OSError: pass


def run(*a, ok=True, raw=False, timeout=180):
    # Winget's GitHub CLI lives outside PATH on this PC. Use only its verified installed path.
    if a and a[0] == 'gh' and not shutil.which('gh'):
        gh = os.path.join(os.environ['LOCALAPPDATA'], 'Microsoft', 'WinGet', 'Packages', 'GitHub.cli_Microsoft.Winget.Source_8wekyb3d8bbwe', 'bin', 'gh.exe')
        if os.path.isfile(gh): a = (gh,) + a[1:]
    if a and a[0] == 'git' and not shutil.which('git'):
        git = os.path.join(os.environ.get('ProgramFiles', r'C:\Program Files'), 'Git', 'cmd', 'git.exe')
        if os.path.isfile(git): a = (git,) + a[1:]
    env = dict(os.environ, GIT_TERMINAL_PROMPT='0', GCM_INTERACTIVE='never')
    r = subprocess.run(a, cwd=REPO if os.path.isdir(REPO) else BASE, capture_output=True, env=env, timeout=timeout, creationflags=0x08000000)
    if ok and r.returncode: raise RuntimeError(' '.join(a[:4]) + ': ' + r.stderr.decode('utf-8', 'replace')[-300:])
    return r.stdout if raw else (r.returncode, r.stdout.decode('utf-8', 'replace'))[1 if ok else slice(None)]


def git(*a, **k): return run('git', *a, **k)
def paths(*a): return [p.decode('utf-8') for p in git(*a, raw=True).split(b'\0') if p]


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + '.sync-tmp'
    with open(tmp, 'wb') as f: f.write(data)
    os.replace(tmp, path)


def vaults():
    v = {os.path.basename(os.path.dirname(HERE)): os.path.dirname(HERE)}
    with open(os.path.join(HERE, 'vaults.json'), encoding='utf-8-sig') as f:
        for x in json.load(f):
            if x.get('kind') == 'project': continue      # a project shown by add-project.ps1 is never copied anywhere
            v[os.path.basename(x['path'].rstrip('\\/'))] = x['path']
    return v


class Sync:
    def __init__(s, cfg):
        s.cfg = cfg; s.seen = {}; s.told = set(); s.private = 0; s.rang = 0; s.ringer = None
        try:
            with open(STATE, encoding='utf-8') as f: s.state = json.load(f)
        except (OSError, ValueError): s.state = {}

    def left_out(s, rel):
        p = rel.split('/')
        return any(x.startswith('.') for x in p) or '_wallpaper' in p or p[-1].endswith('.sync-tmp') or any(fnmatch.fnmatch(rel, x) for x in s.cfg.get('exclude', []))

    def once(s, *a):
        if a not in s.told: s.told.add(a); log(*a)

    def check_private(s):
        if time.time() - s.private < 600: return
        r = json.loads(run('gh', 'repo', 'view', s.cfg['repo'], '--json', 'isPrivate'))
        if r.get('isPrivate') is not True: raise RuntimeError('the repository is not private: nothing is sent')
        s.private = time.time()

    def take_local(s):
        """This PC's files into the clone, as one commit. Returns whether anything changed."""
        tracked = set(paths('ls-files', '-z')); new = False
        for name, root in vaults().items():
            if not os.path.isdir(root): s.once('missing, left as it is:', name); continue
            here = set()
            for d, ds, fs in os.walk(root):
                rd = os.path.relpath(d, root).replace('\\', '/'); rd = '' if rd == '.' else rd + '/'
                ds[:] = [x for x in ds if not s.left_out(name + '/' + rd + x)]
                for f in fs:
                    rel = name + '/' + rd + f; src = os.path.join(d, f)
                    if s.left_out(rel): continue
                    try: st = os.stat(src)
                    except OSError: here.add(rel); continue
                    here.add(rel); key = (st.st_size, st.st_mtime_ns); dst = os.path.join(REPO, *rel.split('/'))
                    if s.seen.get(rel) == key and os.path.exists(dst): continue
                    if st.st_size > MAX: s.once('too large, not sent:', rel); continue
                    try:
                        with open(src, 'rb') as h: data = h.read()
                    except OSError: continue
                    if SECRET.search(data) and os.path.splitext(f)[1].lower() not in DOWN - {'.md', '.txt', '.csv', '.json', '.canvas', '.svg'}:
                        s.once('looks like it holds a key, not sent:', rel); continue
                    s.seen[rel] = key
                    try:
                        with open(dst, 'rb') as h: same = h.read() == data
                    except OSError: same = False
                    if not same: write(dst, data); new = True
            old = [p for p in tracked if p.startswith(name + '/')]; gone = [p for p in old if p not in here]
            if len(gone) > 10 and len(gone) > 0.4 * len(old): s.once('many notes missing at once, not removed online:', name, len(gone)); continue
            for p in gone:
                s.seen.pop(p, None); new = True
                try: os.remove(os.path.join(REPO, *p.split('/')))
                except OSError: pass
        cut = (datetime.now(timezone.utc) - timedelta(days=7)).strftime('%Y-%m-%d')
        for p in tracked:
            m = re.match(r'activity/[a-z]+/(\d{4}-\d\d-\d\d)\.log$', p)
            if m and m[1] < cut: os.remove(os.path.join(REPO, *p.split('/'))); new = True
        if not new: return False
        git('add', '-A')
        if run('git', 'diff', '--cached', '--quiet', ok=False)[0] == 0: return False
        git('commit', '-q', '-m', 'From the PC'); return True

    def bring(s):
        """The online changes: merged in the clone, then written to the vaults. False: try again in a moment."""
        mine = git('rev-parse', 'HEAD').strip(); theirs = git('rev-parse', 'origin/main').strip()
        if run('git', 'merge-base', '--is-ancestor', theirs, mine, ok=False)[0] == 0: return True
        names = set(vaults()); base = git('merge-base', mine, theirs).strip()
        # lists that everybody only adds lines to: added on both sides at once, both additions stay in the one file
        write(os.path.join(REPO, '.git', 'info', 'attributes'), b'Messages.md merge=union\nLog.md merge=union\n\"In plain words.md\" merge=union\n')
        try:
            if run('git', 'merge', '-q', '--no-edit', 'origin/main', ok=False)[0]:
                bad = paths('diff', '--name-only', '--diff-filter=U', '-z')
                if not bad: raise RuntimeError('merge refused')
                for p in bad:
                    ours, hers = (run('git', 'show', ':%d:%s' % (n, p), ok=False) for n in (2, 3))
                    f = os.path.join(REPO, *p.split('/')); in_vault = p.split('/')[0] in names
                    if hers[0] == 0 and (ours[0] or not in_vault): write(f, git('show', ':3:' + p, raw=True))
                    elif ours[0] == 0:
                        write(f, git('show', ':2:' + p, raw=True))
                        if hers[0] == 0 and os.path.basename(p).lower() not in KEEP:
                            a, e = os.path.splitext(f); write(a + ' (online version ' + time.strftime('%Y-%m-%d %H%M') + ')' + e, git('show', ':3:' + p, raw=True)); log('changed on both sides, kept both:', p)
                    elif os.path.exists(f): os.remove(f)
                git('add', '-A'); git('commit', '-q', '--no-edit')
            todo = []; back = []; items = paths('diff', '--name-status', '--no-renames', '-z', mine, 'HEAD')
            for k, p in zip(items[::2], items[1::2]):
                if p.split('/')[0] not in names: continue
                leaf = os.path.basename(p).lower()
                (back if s.left_out(p) or leaf in KEEP or os.path.splitext(leaf)[1] not in DOWN else todo).append((k, p))
            gone = [x for x in todo if x[0] == 'D']
            if len(gone) > 10: log('many notes deleted online at once, kept:', len(gone)); back += gone; todo = [x for x in todo if x[0] != 'D']
            for k, p in back:
                log('online change not taken over:', p)
                if k == 'A': git('rm', '-q', '-f', '--', p)
                else: git('checkout', mine, '--', p)
            if back and run('git', 'diff', '--cached', '--quiet', ok=False)[0]: git('commit', '-q', '-m', "Kept the PC's version")
            roots = vaults(); jobs = []
            for k, p in todo:      # only where the note is still what the merge started from
                live = os.path.join(roots[p.split('/')[0]], *p.split('/')[1:])
                if os.path.islink(live): raise RuntimeError('link: ' + p)
                now = None
                if os.path.exists(live):
                    with open(live, 'rb') as h: now = h.read()
                if now != (None if k == 'A' else git('show', mine + ':' + p, raw=True)): raise InterruptedError(p)
                jobs.append((k, p, live, None if k == 'D' else git('show', 'HEAD:' + p, raw=True)))
        except Exception as e:
            run('git', 'merge', '--abort', ok=False); git('reset', '-q', '--hard', mine); s.seen = {}
            if isinstance(e, InterruptedError): return False
            raise
        for k, p, live, data in jobs:
            if k == 'D':
                if os.path.exists(live): os.remove(live)
                s.seen.pop(p, None)
            else:
                write(live, data); st = os.stat(live); s.seen[p] = (st.st_size, st.st_mtime_ns)
        if jobs: log('taken over from online:', ', '.join(k + ' ' + p for k, p, _, _ in jobs[:12]))
        try: s.show(base, theirs, names)
        except Exception as e: log('activity:', e)
        return True

    def show(s, a, b, names):
        """Route explicit activity by namespace; keep legacy note edits on the configured default."""
        default = s.cfg.get('assistant', 'online'); now = time.time(); ev = {}
        allowed = {default, 'annex', 'duet'}
        for c in git('log', '--no-merges', '--reverse', '--format=%H %ct %ae', a + '..' + b).splitlines():
            h, at, mail = (c.split(' ', 2) + [''])[:3]
            if mail == ME or now - int(at) > FRESH: continue
            it = paths('diff-tree', '--no-commit-id', '-r', '--root', '--no-renames', '--name-status', '-z', h)
            changes = list(zip(it[::2], it[1::2]))
            namespaces = {m[1] for k, p in changes if k != 'D' and (m := re.fullmatch(r'activity/([a-z]+)\/(\d{4}-\d\d-\d\d)\.log', p)) and m[1] in allowed}
            author = next(iter(namespaces)) if len(namespaces) == 1 else default
            for k, p in changes:
                if p.endswith('.md') and p.split('/')[0] in names and k != 'D' and not s.left_out(p) and os.path.basename(p).lower() not in KEEP:
                    ev[(author, p)] = 'write'
                lm = re.fullmatch(r'activity/([a-z]+)\/(\d{4}-\d\d-\d\d)\.log', p)
                if not lm or lm[1] not in allowed or k == 'D': continue
                who = lm[1]
                for l in git('show', '--format=', '--unified=0', h, '--', p).splitlines():
                    if not l.startswith('+') or l.startswith('+++'): continue
                    m = LINE.match(l[1:])
                    if m and m[2].split('/')[0] in names and len(m[2]) < 300 and not s.left_out(m[2]):
                        ev.setdefault((who, m[2]), m[1])
                    m = DOING.match(l[1:])
                    if m: ev[(who, ''.join(x for x in m[1] if x.isprintable()).strip())] = 'doing'
        if not ev: return
        old = [e for e in s.state.get('events', []) if now - e['t'] < 1800]; n = s.state.get('n', 0)
        for (who, p), k in ev.items():
            n += 1; old.append({'i': n, 't': int(now), 'who': who, 'k': k, 'v': '' if k == 'doing' else p.split('/')[0], 'n': p if k == 'doing' else p.rsplit('/', 1)[-1][:-3]})
        by = {}
        for e in old: by.setdefault(e.get('who', default), []).append(e)
        s.state.update(events=sorted([e for group in by.values() for e in group[-60:]], key=lambda e: e['i']), n=n); s.save()

    def save(s):
        default = s.cfg.get('assistant', 'online'); groups = {default: [], 'annex': []}
        for e in s.state.get('events', []):
            groups.setdefault(e.get('who', default), []).append(e)
        write(STATE, json.dumps(s.state).encode())
        write(OUT, ('window.ASSISTANT_ACTIVITY = ' + json.dumps(groups).replace('<', '\\u003c') + ';').encode())

    def setup(s):
        os.makedirs(BASE, exist_ok=True); s.check_private()
        if not os.path.isdir(os.path.join(REPO, '.git')):
            run('git', 'clone', '-q', 'https://github.com/' + s.cfg['repo'] + '.git', REPO, timeout=600)
        for k, v in (('user.name', 'PC sync'), ('user.email', ME), ('core.autocrlf', 'false'), ('core.longpaths', 'true'), ('core.symlinks', 'false'), ('commit.gpgsign', 'false'), ('core.hooksPath', 'none'), ('merge.renames', 'false')): git('config', k, v)
        run('git', 'merge', '--abort', ok=False); git('reset', '-q', '--hard', 'HEAD'); git('clean', '-qfd'); s.save()

    def push(s):
        s.check_private()
        if run('git', 'push', '-q', 'origin', 'HEAD:main', ok=False, timeout=600)[0]: return False
        return True

    def bell(s):
        """doorbell.py tells the assistant at once that a message came ("bell" in vault-sync.json). Looked after every minute:
        it exits at once if it runs already, so one that ended alone is back within a minute."""
        f = os.path.join(HERE, 'doorbell.py')
        if not s.cfg.get('bell') or time.time() - s.rang < 60 or not os.path.exists(f): return
        s.rang = time.time()
        if s.ringer is None or s.ringer.poll() is not None: s.ringer = subprocess.Popen([sys.executable, f], cwd=BASE, close_fds=True, creationflags=0x08000000 | 0x00000200, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def loop(s):
        sent = 0; wait = ASK; due = False
        while not os.path.exists(OFF):
            try:
                s.bell()
                head = git('ls-remote', 'origin', 'refs/heads/main').split()[0]
                news = head != git('rev-parse', 'origin/main').strip()
                if news: git('fetch', '-q', 'origin', 'main')
                if news or due or time.time() - sent > SEND:
                    s.take_local(); sent = time.time(); due = not s.bring()
                    if not due and git('rev-parse', 'HEAD').strip() != git('rev-parse', 'origin/main').strip(): due = not s.push()
                wait = ASK
            except Exception as e:
                log('error:', type(e).__name__, e); wait = min(wait * 2, 300)      # offline or refused: ask less often
            last = (s.state.get('events') or [{'t': 0}])[-1]['t']
            time.sleep(1 if due and wait == ASK else BUSY if wait == ASK and time.time() - last < 600 else wait)


if __name__ == '__main__':
    if os.path.exists(OFF) or not os.path.exists(CFG): sys.exit()
    os.makedirs(BASE, exist_ok=True); lock = open(os.path.join(BASE, 'lock'), 'a')
    try: msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError: sys.exit()
    with open(CFG, encoding='utf-8-sig') as f: S = Sync(json.load(f))
    try: S.setup(); S.loop()
    except Exception as e: log('stopped:', type(e).__name__, e); time.sleep(20)
