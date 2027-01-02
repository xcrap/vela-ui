"""Run a Vela program in a child process. The host owns the event pump."""
import argparse
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

PACKAGE = Path(__file__).resolve().parents[1]
ROOT = PACKAGE.parents[1]
COLUMNS = 'kind key parent title value x y w h extent tint fill shortcut tip disabled style'.split()


def read_field(stream):
    size = bytearray()
    while True:
        c = stream.read(1)
        if c == b':':
            break
        if not c.isdigit() or len(size) > 8:
            raise ValueError('invalid Vela record')
        size += c
    return stream.read(int(size)).decode('utf-8')


def nodes(data):
    buf = io.BytesIO(data.encode())
    result = []
    while buf.tell() < len(buf.getbuffer()):
        node = {k: read_field(buf) for k in COLUMNS}
        for key in ('x', 'y', 'w', 'h', 'extent'):
            node[key] = int(node[key])
        node['style'] = dict(row.split('=', 1) for row in node['style'].split('\n') if row)
        result.append(node)
    return result


class Session:
    def __init__(self, process, fifo, platform="stream"):
        self.platform = platform
        self.process, self.fifo = process, fifo
        self.prefs, self.bindings = {}, {}
        self.state = dict(width=0, height=0, theme=0, title='', nodes=[], effects=[], bindings=self.bindings)
        self.reduced = 0
        self.pending = []
        self.jobs = set()
        self.worker_ready = fifo is not None
        self.version = 0
        self.advance()

    def reply(self, data):
        if self.fifo is None:
            payload = str(data).encode('utf-8')
            self.process.stdin.write(len(payload).to_bytes(4,'little') + payload)
            self.process.stdin.flush()
            return
        with self.fifo.open('wb') as pipe:
            pipe.write(str(data).encode('utf-8'))

    def service(self, name, key, value):
        qt = self.platform == 'qt'
        if name == 'task.input':
            self.worker_ready = True
            return ''
        if name == 'capabilities':
            caps = 'stream controls replay'
            if qt:
                caps += ' qt clipboard panels menu closing'
                if self.worker_ready:
                    caps += ' tasks'
            if qt or self.platform == 'replay':
                from importlib.util import find_spec
                if find_spec('PySide6'):
                    caps += ' text.metrics text.shape'
            return caps
        if (name.startswith('text.') or name == 'measure') and self.platform in ('qt', 'replay'):
            from typography import application, text_service
            application(not qt)
            return text_service(name, key, value)
        if qt:
            if self.worker_ready and name in ('task.start','task.cancel'):
                if name == 'task.start':
                    numeric = value.isascii() and value.isdigit() and len(value) <= 19 and int(value) < 2**63
                    encoded = (value.startswith('t') and len(value) <= 8193 and len(value)%2 and
                               all(c in '0123456789abcdef' for c in value[1:]))
                    if (not key.startswith('ui.task.') or key in self.jobs or len(self.jobs) >= 8 or
                            not (numeric or encoded)):
                        raise ValueError('invalid task or worker limit reached')
                    self.jobs.add(key)
                else:
                    self.jobs.discard(key)
                self.state['effects'].append((name,key,value))
                return ''
            if name in ('open', 'saveAs', 'alert', 'menu'):
                self.state['effects'].append((name, key, value))
                return ''
            if name == 'closing':
                self.state['closing'] = value == '1'
                return ''
            if name in ('copy', 'paste'):
                from typography import application
                clipboard = application(False).clipboard()
                if name == 'copy':
                    clipboard.setText(value)
                    return ''
                return clipboard.text()
        raise ValueError('desktop service unavailable on portable host: ' + name)

    def advance(self):
        stream = self.process.stdout
        self.state['effects'] = []
        while True:
            prefix = stream.read(6)
            if not prefix:
                code = self.process.wait()
                if code:
                    raise RuntimeError(f'Vela program exited with status {code}')
                self.state['closed'] = True
                return
            if prefix != b'@vela ':
                raise ValueError('portable programs must reserve stdout for the view stream')
            op, key, value = (read_field(stream) for _ in range(3))
            if stream.read(1) != b'\n':
                raise ValueError('incomplete Vela record')
            if op == 'open':
                w, h = map(int, value.split())
                self.minimum = (w, h)
                self.state.update(title=key, width=w, height=h)
            elif op == 'minimum':
                self.minimum = (int(key),int(value))
                self.state['minimum'] = self.minimum
            elif op == 'wait':
                if self.pending:
                    self.reply(self.pending.pop(0))
                    continue
                self.version += 1
                self.state['version'] = self.version
                return
            elif op == 'show':
                self.state['nodes'] = nodes(value)
            elif op in ('width', 'height'):
                self.reply(self.state[op])
            elif op == 'theme':
                self.state['theme'] = int(value)
            elif op == 'title':
                self.state['title'] = value
            elif op == 'service':
                name, _, param = key.partition('\n')
                try:
                    answer = '1' + self.service(name, param, value)
                except (ImportError, ValueError, OverflowError) as error:
                    answer = '0' + str(error)
                self.reply(answer)
            elif op == 'clock':
                self.reply(time.monotonic_ns() // 1_000_000)
            elif op == 'reduced':
                self.reply(self.reduced)
            elif op == 'bind':
                self.bindings[key] = value
            elif op == 'load':
                self.reply(self.prefs.get(key, ''))
            elif op == 'save':
                self.prefs[key] = value
            elif op == 'send':
                self.pending.append(f'18\n{key}\n{value}')
            elif op == 'quit':
                self.pending.append('5\n\n')
            else:
                self.state['effects'].append((op, key, value))

    def event(self, action, key='', value='', width=0, height=0, reduced=False):
        if not 0 <= action <= 18 or '\n' in key or '\0' in key + value:
            raise ValueError('invalid event')
        if action == 4:
            self.state.update(width=max(self.minimum[0], min(4096, width)),
                              height=max(self.minimum[1], min(4096, height)))
        self.reduced = int(reduced)
        self.reply(f'{action}\n{key}\n{value}')
        self.advance()


def build(entry, stage, target=None):
    if entry.name in ('window.vel', 'stream.vel') or not entry.is_file():
        raise ValueError('expected a Vela application')
    for src in entry.parent.glob('*.vel'):
        if src.name != 'window.vel' and not src.is_symlink():
            shutil.copyfile(src, stage / src.name)
    shutil.copyfile(PACKAGE / 'desktop/stream.vel', stage / 'window.vel')
    exe = stage / 'application'
    extra = ['--target', target] if target else []
    subprocess.run([ROOT / 'vela', 'build', stage / entry.name, *extra, '-o', exe], cwd=ROOT, check=True, stdout=sys.stderr)
    return exe


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('mode', choices=['web', 'qt', 'replay', 'pipe'])
    parser.add_argument('entry', type=Path)
    parser.add_argument('--port', type=int, default=0)
    parser.add_argument('--steps', type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        stage = Path(temp)
        exe = build(args.entry.resolve(), stage)
        fifo = stage / 'events'
        os.mkfifo(fifo, 0o600)
        process = subprocess.Popen([exe, fifo], stdout=subprocess.PIPE)
        try:
            session = Session(process, fifo, args.mode)
            if args.mode == 'replay':
                if args.steps:
                    for event in json.loads(args.steps.read_text(encoding='utf-8')):
                        session.event(**event)
                print(json.dumps(session.state, ensure_ascii=False))
            elif args.mode == 'web':
                from server import serve
                serve(session, args.port)
            elif args.mode == 'pipe':
                print(json.dumps(session.state), flush=True)
                for line in sys.stdin:
                    session.event(**json.loads(line))
                    print(json.dumps(session.state), flush=True)
                    if session.state.get("closed"):
                        break
            else:
                from qt import run
                run(session)
        finally:
            process.terminate()
            process.wait()


if __name__ == '__main__':
    main()
