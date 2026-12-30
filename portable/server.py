"""Single local session. Serve only the renderer and its structured state."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import secrets
from threading import Lock


def serve(session, port):
    prefix = '/' + secrets.token_urlsafe(24) + '/'
    lock = Lock()
    assets = Path(__file__).parent

    class Handler(BaseHTTPRequestHandler):
        def answer(self, data, mime='application/json', status=200):
            self.send_response(status)
            self.send_header('Content-Type', mime + '; charset=utf-8')
            self.send_header('Content-Length', str(len(data)))
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Referrer-Policy', 'no-referrer')
            self.send_header('Content-Security-Policy', "default-src 'self'; style-src 'unsafe-inline'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'")
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.headers.get('Host') != host:
                return self.send_error(403)
            if self.path == prefix:
                return self.answer((assets / 'index.html').read_bytes(), 'text/html')
            if self.path in [prefix + 'view.js', prefix + 'controls.js']:
                return self.answer((assets / self.path[len(prefix):]).read_bytes(), 'text/javascript')
            if self.path == prefix + 'state':
                with lock:
                    data = json.dumps(session.state).encode()
                return self.answer(data)
            self.send_error(404)

        def do_POST(self):
            if (self.path != prefix + 'state' or self.headers.get('Host') != host or
                    self.headers.get('Origin') != 'http://' + host or
                    self.headers.get_content_type() != 'application/json'):
                return self.send_error(403)
            try:
                size = int(self.headers.get('Content-Length', '0'))
                if size < 1 or size > 1_048_576:
                    return self.send_error(413)
                e = json.loads(self.rfile.read(size))
                with lock:
                    if not isinstance(e, dict) or e.get('version') != session.version or session.state.get('closed'):
                        return self.answer(json.dumps(session.state).encode(), status=409)
                    session.event(int(e['action']), str(e['key']), str(e['value']),
                                  int(e['width']), int(e['height']), bool(e['reduced']))
                    data = json.dumps(session.state).encode()
            except (TypeError, ValueError, KeyError):
                return self.send_error(400)
            self.answer(data)

        def log_message(self, fmt, *args):
            pass

    with ThreadingHTTPServer(('127.0.0.1', port), Handler) as server:
        host = f'127.0.0.1:{server.server_port}'
        print(f'http://{host}{prefix}', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
