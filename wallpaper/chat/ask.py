# The chat behind the wallpaper's message box: "@claude ...", "@codex ...", "@dots ..." (owner, 2026-12-31).
# owner-message.ps1 puts what the owner typed into this assistant's inbox and opens cmd-host.ps1 -Tool ask<name>, which runs
# this in a console on the wallpaper. It runs Claude Code or Codex without its own screen and shows only the first thing the
# assistant says and the last one; in between, a clock. What it did can be read in its transcript as usual.
# - A window that is open carries its chat on; a closed one starts a fresh chat. /new starts afresh, /stop ends the work.
# - The last answer also goes to Handoff/Messages.md ("... to Owner: ..."), so the Handoff panel shows it.
# - A last line "NEEDS YOU: question" becomes a "needs you" line, which rings the bell. The answer, typed under the
#   question or in this window, comes back into this same chat, also when the window was closed meanwhile.
# Everything is kept in %LOCALAPPDATA%\VaultWallpaper\ask\<name>. It opens no port. Use: python ask.py claude
import datetime, json, os, queue, re, shutil, subprocess, sys, textwrap, threading, time
from pathlib import Path

WALL = Path(__file__).resolve().parent.parent
HOME = WALL.parent                                   # the vault whose Handoff is the main one
ROOT = Path(os.environ.get('VAULT_ASK_DIR') or Path(os.environ['LOCALAPPDATA']) / 'VaultWallpaper' / 'ask')
HAND = Path(os.environ.get('VAULT_ASK_HANDOFF') or HOME / 'Handoff')      # both can be moved for testing
NAMES = {'claude': 'Claude', 'codex': 'Codex', 'dots': 'Dots'}
# Plain letters and simple marks only: it passes through a .cmd file as one argument.
RULES = ('The owner wrote this in the message box on the wallpaper. They see only your first message and your last one, nothing in between. '
         'So before anything else, before any tool, write one or two plain sentences: what you understood and what you will do. '
         'Then work without commentary. End with a short final answer in everyday words. '
         'It is copied into the Handoff messages for you, so do not add a line to Owner yourself. '
         'If you cannot go on without the owner, for an approval or an answer, make the very last line of your final message start with NEEDS YOU: '
         'followed by one short question, under 110 characters, that can be answered in a few words. It rings the bell on the wallpaper, '
         'and the answer comes back to you in this same chat.')
GREY, WHITE, BOLD, GOLD, RED, OFF = '\x1b[90m', '\x1b[37m', '\x1b[97m', '\x1b[93m', '\x1b[91m', '\x1b[0m'
TINT = {'claude': '\x1b[95m', 'codex': '\x1b[92m', 'dots': '\x1b[96m'}


def now(): return datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
def one_line(s): return re.sub(r'\s+', ' ', s).strip()


class Parser:
    """Turns the tool's event lines into: the chat's id, what the assistant said, an error."""
    def __init__(self, tool): self.tool, self.session, self.said, self.error, self.done = tool, None, [], None, False

    def feed(self, line):
        """Returns the text when this line is something the assistant said."""
        try: o = json.loads(line)
        except ValueError: return None
        if not isinstance(o, dict): return None
        if self.tool == 'claude':
            if o.get('session_id'): self.session = o['session_id']
            if o.get('type') == 'result':
                self.done = True
                self.error = str(o.get('result') or o.get('subtype') or 'It stopped with an error.') if o.get('is_error') else None
            if o.get('type') != 'assistant' or o.get('parent_tool_use_id'): return None      # a helper's words are not its own
            c = (o.get('message') or {}).get('content')
            text = '\n'.join(x.get('text', '') for x in c if isinstance(x, dict) and x.get('type') == 'text').strip() if isinstance(c, list) else ''
        else:
            if o.get('type') == 'thread.started': self.session = o.get('thread_id') or self.session
            if o.get('type') == 'turn.completed': self.done, self.error = True, None
            if o.get('type') in ('turn.failed', 'error'):
                e = o.get('error'); self.error = str((e.get('message') if isinstance(e, dict) else e) or o.get('message') or 'It stopped with an error.')
            i = o.get('item') or {}
            text = (i.get('text') or '').strip() if o.get('type') == 'item.completed' and i.get('type') == 'agent_message' else ''
        if text: self.said.append(text)
        return text or None


def split_ask(text):
    """The last answer without its NEEDS YOU line, and the question."""
    m = re.search(r'(?m)^[\s*_>#-]*NEEDS YOU:[\s*_]*(.+?)[\s*_]*$(?![\s\S]*^[\s*_>#-]*NEEDS YOU:)', text)
    if not m: return text, None
    return (text[:m.start()] + text[m.end():]).strip(), one_line(m.group(1).replace('[[', '').replace(']]', '').replace('`', '').replace('**', '').replace('"', "'"))


class Notes:
    """The two shared notes. Others write there too: a line is only added at the end, and only our own line is taken out."""
    def add(self, name, line):
        for _ in range(30):
            try:
                with open(HAND / name, 'r+b') as f:
                    f.seek(0, 2); n = f.tell(); tail = b'\n'
                    if n: f.seek(n - 1); tail = f.read(1)
                    f.seek(0, 2); f.write((b'' if tail == b'\n' else b'\n') + line.encode('utf-8') + b'\n')
                return True
            except OSError: time.sleep(0.1)
        return False

    def drop(self, name, line):
        """False: somebody is writing there, try later."""
        try:
            p = HAND / name; s = p.read_bytes()
            if re.match(rb'<!-- ACTIVE \|', s): return False
            keep = [l for l in s.split(b'\n') if l.rstrip(b'\r') != line.encode('utf-8')]
            n = b'\n'.join(keep)
            if n != s: p.write_bytes(n)
            return True
        except OSError: return False


class Ask:
    def __init__(self, who):
        self.who, self.name, self.tool = who, NAMES[who], 'claude' if who == 'claude' else 'codex'
        self.dir = ROOT / who; self.inbox = self.dir / 'in'; self.inbox.mkdir(parents=True, exist_ok=True)
        self.notes, self.events, self.todo, self.drops = Notes(), queue.Queue(), [], []
        self.proc = self.parse = None; self.began = 0; self.typed = ''; self.shown = None; self.stopped = False
        try: self.state = json.loads((self.dir / 'state.json').read_text(encoding='utf-8'))
        except (OSError, ValueError): self.state = {}
        self.state.setdefault('asks', [])
        self.live = False          # nothing said in this window yet: the next message starts a fresh chat

    # ---- what is kept
    def save(self):
        t = self.dir / 'state.tmp'; t.write_text(json.dumps(self.state, ensure_ascii=False, indent=1), encoding='utf-8'); os.replace(t, self.dir / 'state.json')
        flag = {'on': bool(self.proc), 'asking': bool(self.state['asks'])}
        try: (WALL / f'ask-{self.who}.js').write_text(f'window.ASKING = window.ASKING || {{}}; window.ASKING.{self.who} = {json.dumps(flag)};', encoding='utf-8')
        except OSError: pass

    # ---- the screen
    def width(self): return max(24, shutil.get_terminal_size((60, 20)).columns - 2)
    def clear(self):
        if self.shown is not None: sys.stdout.write('\r\x1b[2K'); self.shown = None
    def say(self, head, text, colour, side=''):
        self.clear(); text = re.sub(r'\[\[(?:[^\]|]*\|)?([^\]]*)\]\]', r'\1', text).replace('**', '').replace('`', '')
        print(f'{colour}{head}{OFF}  {GREY}{side}{OFF}')
        for l in text.splitlines():
            pad = re.match(r'\s*(?:[-*]\s+|\d+\.\s+)?', l).group(0)
            for x in textwrap.wrap(l, self.width(), subsequent_indent=' ' * len(pad)) or ['']: print(WHITE + x + OFF)
        print(flush=True)
    def status(self):
        room = self.width() - 4
        if self.proc:
            s = int(time.time() - self.began); left = f'working {s // 60}:{s % 60:02d}'
            wait = f', {len(self.todo)} waiting' if self.todo else ''
            line = f'{GREY}{left}{wait}{OFF}' + (f'  {self.typed[-(max(4, room - len(left + wait) - 2)):]}' if self.typed else '')
        else: line = f'{TINT[self.who]}\u203a{OFF} ' + (self.typed[-room:] if self.typed else '')
        if line != self.shown: sys.stdout.write('\r\x1b[2K' + line); sys.stdout.flush(); self.shown = line

    # ---- a turn
    def command(self, session):
        if self.tool == 'claude':
            exe = shutil.which('claude')
            if not exe: return None
            real = Path(exe).parent / 'node_modules/@anthropic-ai/claude-code/bin/claude.exe'
            return [str(real if real.exists() else exe), '-p', '--output-format', 'stream-json', '--verbose', '--permission-mode', 'auto', '--append-system-prompt', RULES] + (['--resume', session] if session else [])
        exe = shutil.which('codex')
        if not exe: return None
        c = [exe, 'exec', '--json', '--skip-git-repo-check', '-c', 'developer_instructions=' + RULES]
        return c + (['resume', session, '-'] if session else ['-'])

    def start(self, item):
        text = item['text']; kind = item.get('kind', 'message')
        folder = item.get('dir') or self.state.get('dir') or str(HOME)
        if kind == 'answer':
            a = next((x for x in self.state['asks'] if x['q'] == item.get('q')), None)
            if a: self.state['session'], folder = a['session'], a['dir']; self.settle(a)
            shown, text = text, f'Answer to your question "{item.get("q")}": {text}'
        else:
            shown = text
            if kind == 'typed':
                folder = self.state.get('dir') or folder
                for a in [x for x in self.state['asks'] if x['session'] == self.state.get('session')]: self.settle(a)
            elif item.get('new') or not self.live or folder != self.state.get('dir'): self.state['session'] = None
        if not os.path.isdir(folder): folder = str(HOME)
        self.live = True; self.state['dir'] = folder
        self.say('You', shown, BOLD, datetime.datetime.now().strftime('%H:%M'))
        cmd = self.command(self.state.get('session'))
        if not cmd: self.save(); return self.say(self.name, f'The {self.tool} command is not installed on this PC.', RED)
        env = {k: v for k, v in os.environ.items() if k not in ('CLAUDECODE', 'CLAUDE_CODE_ENTRYPOINT', 'CLAUDE_CODE_SESSION_ID', 'CLAUDE_CODE_SSE_PORT', 'CLAUDE_CODE_CHILD_SESSION')}
        self.parse, self.began, self.stopped, self.first = Parser(self.tool), time.time(), False, None
        try: self.proc = subprocess.Popen(cmd, cwd=folder, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, creationflags=0x08000000)
        except OSError as e: self.proc = None; self.save(); return self.say(self.name, f'Could not start: {e}', RED)
        threading.Thread(target=self.pump, args=(self.proc, text), daemon=True).start()
        self.save()

    def pump(self, p, text):
        err = []
        t = threading.Thread(target=lambda: err.extend(p.stderr.read().decode('utf-8', 'replace').splitlines()[-4:]), daemon=True); t.start()
        try: p.stdin.write(text.encode('utf-8')); p.stdin.close()
        except OSError: pass
        for l in p.stdout: self.events.put(('line', l.decode('utf-8', 'replace')))
        p.wait(); t.join(2); self.events.put(('end', ' '.join(err)))

    def stop(self):
        if self.proc: self.stopped = True; subprocess.run(['taskkill', '/PID', str(self.proc.pid), '/T', '/F'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=0x08000000)

    def finish(self, err):
        P, code = self.parse, self.proc.returncode; self.proc = None
        took = int(time.time() - self.began); side = f'{took // 60}:{took % 60:02d}'
        if P.session: self.state['session'] = P.session
        if self.stopped: self.say(self.name, 'Stopped.', GREY, side); self.save(); return
        if P.error or (code and not P.done) or not P.said:
            if not P.said: self.state['session'] = None      # nothing to carry on: the next message starts afresh
            why = one_line(P.error or err or 'It ended without an answer.')[:400]
            self.say(self.name, why, RED, side); self.notes.add('Messages.md', f'- {now()} {self.name} to Owner: I could not finish this: {why[:200]}'); self.save(); return
        text, q = split_ask(P.said[-1])
        if len(P.said) > 1 and text: self.say(self.name, text, TINT[self.who], 'done \u00b7 ' + side)
        if text or not q: self.notes.add('Messages.md', f'- {now()} {self.name} to Owner: ' + textwrap.shorten(one_line(text), 500, placeholder=' ...'))
        if q:
            q = textwrap.shorten(q, 160, placeholder=' ...'); line = f'- {now()} {self.name}, needs you: {q}'
            if self.notes.add('In plain words.md', line): self.state['asks'].append({'q': q, 'line': line, 'session': self.state.get('session'), 'dir': self.state['dir']})
            self.say('Needs you', q, GOLD, 'answer here or at the bell')
        self.save()

    def settle(self, a): self.state['asks'].remove(a); self.drops.append(a['line'])

    # ---- the loop
    def take(self, item):
        t = item['text'].strip()
        if t == '/stop': self.todo.clear(); self.stop(); return
        if t == '/new' or t.startswith('/new '): item['new'] = True; item['kind'] = 'message'; item['dir'] = item.get('dir') or self.state.get('dir'); t = t[4:].strip()
        item['text'] = t
        if t: self.todo.append(item)
        elif item.get('new'): self.live = False; self.say('New chat', 'The next message starts afresh.', GREY)

    def poll(self):
        for f in sorted(self.inbox.glob('*.json')):
            try: item = json.loads(f.read_text(encoding='utf-8-sig')); f.unlink()
            except ValueError: f.unlink(missing_ok=True); continue
            except OSError: continue
            if isinstance(item, dict) and isinstance(item.get('text'), str): self.take(item)

    def key(self, c):
        if c == '\r':
            t, self.typed = self.typed.strip(), ''
            if t: self.take({'text': t, 'kind': 'typed'})
        elif c == '\b': self.typed = self.typed[:-1]
        elif c == '\x7f': self.typed = re.sub(r'\S*\s*$', '', self.typed)
        elif c in '\x1b\x03': self.typed = ''; self.stop() if c == '\x03' else None
        elif c >= ' ': self.typed += c

    def step(self):
        """One round; True while there is anything going on."""
        self.poll()
        while True:
            try: kind, x = self.events.get_nowait()
            except queue.Empty: break
            if kind == 'end': self.finish(x); break
            t = self.parse.feed(x)
            if t and self.first is None: self.first = t; s = split_ask(t)[0]; self.say(self.name, s, TINT[self.who], datetime.datetime.now().strftime('%H:%M')) if s else None
        if not self.proc and self.todo: self.start(self.todo.pop(0))
        if self.drops: self.drops = [l for l in self.drops if not self.notes.drop('In plain words.md', l)]
        return bool(self.proc or self.todo or self.drops)


def main():
    who = sys.argv[1] if len(sys.argv) > 1 else ''
    if who not in NAMES: raise SystemExit('Use: python ask.py claude, codex or dots')
    a = Ask(who); sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    if '--once' in sys.argv:      # for testing: handles what is in the inbox and ends
        while a.step(): time.sleep(0.05)
        a.save(); return
    import ctypes, msvcrt
    os.system(''); k = ctypes.windll.kernel32; h = k.GetStdHandle(-10); m = ctypes.c_uint()
    if k.GetConsoleMode(h, ctypes.byref(m)): k.SetConsoleMode(h, m.value & ~0x0001)      # Ctrl+C is a key here, not the end
    # The window gets its final width a moment after the start; words printed before that would be cut in the middle.
    size, since, t0 = None, 0, time.time()
    while time.time() - t0 < 4 and time.time() - since < 1.2:
        z = shutil.get_terminal_size().columns
        if z != size or not since: size, since = z, time.time()
        time.sleep(0.05)
    a.save(); a.poll()
    if not a.todo:      # opened from the bell or the list: the chat it had goes on
        a.live = bool(a.state.get('session'))
        for x in a.state['asks']: a.say('Needs you', x['q'], GOLD, 'type your answer')
        if a.state['asks']: a.state['session'], a.state['dir'] = a.state['asks'][-1]['session'], a.state['asks'][-1]['dir']
    while True:
        a.step()
        while msvcrt.kbhit():
            c = msvcrt.getwch()
            if c in '\x00\xe0': msvcrt.getwch(); continue
            a.key(c)
        a.status(); time.sleep(0.04)


if __name__ == '__main__': main()
