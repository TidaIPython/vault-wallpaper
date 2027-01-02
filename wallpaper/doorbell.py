"""Rings for the online assistant when this PC has sent it a message.

Started by vault-sync.py, which looks after it every minute, and runs on by itself when the wallpaper is closed or starts anew; exits if
it runs already, if sync-off.txt lies beside it, or if vault-sync.json has no "bell": the number of a draft pull request in the private copy that stays open.
Once vault-sync.py has sent this PC's changes to GitHub, it looks at the lines added to any Handoff/Messages.md. A line for
the online assistant or for All gets one comment on that pull request: "ring: <vaults>, <time>", never the message itself.
A line of the owner rings at once, the others together at most every 10 minutes. bell.json remembers the last commit looked
at and the lines rung for, so that what was written while this was off rings once, and nothing rings twice.
"""
import hashlib, importlib.util, json, msvcrt, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
_s = importlib.util.spec_from_file_location('vault_sync', os.path.join(HERE, 'vault-sync.py'))
sync = importlib.util.module_from_spec(_s); _s.loader.exec_module(sync)      # its settings, log and way to start git and gh
STATE = os.path.join(sync.BASE, 'bell.json')
LOOK = 3            # seconds between looks at what was sent (one small file is read)
GAP = 600           # seconds between two rings
OWNER_GAP = 20      # the same when the owner wrote
LINE = re.compile(r'^\s*[-*] (\d{4}-\d\d-\d\d \d\d:\d\d)(?::\d\d)?\s+(.+?)\s+to\s+([^:]+):\s*\S', re.I)


def calls(line, me):
    """None, or (whether the owner wrote it, a mark for the line), for a line that should ring for `me`."""
    m = LINE.match(line)
    if not m or '[discussion:' in line or '[foreman:' in line: return None      # Foreman's lines only repeat another one
    who = re.sub(r'\s*\(.*', '', m[2]).strip(' @*').lower()
    to = {re.sub(r'\s*\(.*', '', t).strip(' @*').lower() for t in re.split(r',|&|\s+and\s+', re.split(r'\s[-\u2013\u2014]+\s', m[3])[0], flags=re.I)}
    if who == me or not to & {me, 'all', 'everyone'}: return None
    return who == 'owner', hashlib.sha256(line.strip().encode()).hexdigest()[:16]


def sent():
    """The newest commit known to be on GitHub."""
    g = os.path.join(sync.REPO, '.git')
    try:
        with open(os.path.join(g, 'refs', 'remotes', 'origin', 'main')) as f: return f.read().strip()
    except OSError: return sync.git('rev-parse', 'origin/main').strip()


def added(old, new):
    """(vault, line) for every line this PC added to a Messages.md between two commits."""
    vault = None
    for l in sync.git('log', '--no-merges', '--reverse', '--author=' + sync.ME, '--format=', '-p', '--unified=0', '--no-renames', '--no-ext-diff', old + '..' + new, '--', ':(glob)*/Handoff/Messages.md').splitlines():
        if l.startswith('+++ '): vault = l[4:].strip('"').removeprefix('b/').split('/')[0]
        elif l.startswith('+') and vault: yield vault, l[1:]


def look(st, me, new):
    """Takes what was sent since the last look into st['wait']."""
    if st.get('commit') and sync.run('git', 'cat-file', '-e', st['commit'] + '^{commit}', ok=False)[0]: sync.log('bell: the last commit is gone, going on from the newest'); st['commit'] = ''
    if not st.get('commit'): st['commit'] = new; return
    for vault, line in added(st['commit'], new):
        c = calls(line, me)
        if not c or c[1] in st['rung']: continue
        w = st['wait'].setdefault(c[1], {'owner': c[0], 'vaults': []})
        if vault not in w['vaults']: w['vaults'].append(vault)
    st['commit'] = new


def due(st, now):
    return bool(st['wait']) and now - st['last'] >= (OWNER_GAP if any(w['owner'] for w in st['wait'].values()) else GAP)


def ring(st, cfg, S, now):
    S.check_private()
    vaults = sorted({v for w in st['wait'].values() for v in w['vaults']})
    sync.run('gh', 'pr', 'comment', str(int(cfg['bell'])), '--repo', cfg['repo'], '--body', 'ring: ' + ', '.join(vaults) + ', ' + time.strftime('%H:%M:%S'))
    st['rung'] = (st['rung'] + list(st['wait']))[-1000:]; st['wait'] = {}; st['last'] = now
    sync.log('bell: rang for', ', '.join(vaults))


def main():
    if os.path.exists(sync.OFF) or not os.path.exists(sync.CFG): return
    with open(sync.CFG, encoding='utf-8-sig') as f: cfg = json.load(f)
    if not cfg.get('bell') or not os.path.isdir(os.path.join(sync.REPO, '.git')): return
    lock = open(os.path.join(sync.BASE, 'bell.lock'), 'a')
    try: msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
    except OSError: return
    try:
        with open(STATE, encoding='utf-8') as f: st = json.load(f)
    except (OSError, ValueError): st = {}
    st = {'commit': st.get('commit', ''), 'rung': st.get('rung', []), 'wait': st.get('wait', {}), 'last': st.get('last', 0)}
    S = sync.Sync(cfg); me = cfg.get('assistant', 'online'); pause = LOOK
    while not os.path.exists(sync.OFF):
        try:
            new = sent()
            if new and new != st['commit']: look(st, me, new); sync.write(STATE, json.dumps(st).encode())
            if due(st, time.time()): ring(st, cfg, S, time.time()); sync.write(STATE, json.dumps(st).encode())
            pause = LOOK
        except Exception as e:
            sync.log('bell:', type(e).__name__, e); pause = min(pause * 2, 300)      # offline or refused: ask less often
        time.sleep(pause)


if __name__ == '__main__': main()
