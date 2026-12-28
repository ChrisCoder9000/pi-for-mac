"""One loopback feed plus an off-origin tripwire. No browser cookies or outside traffic."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
import threading
import time

root = Path(sys.argv[1])


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        with (root / "requests").open("a") as log:
            print(self.path, bool(self.headers.get('Cookie') or self.headers.get('Authorization')), file=log)
        body = b''
        location = {'/feed': '/news', '/other': f'http://127.0.0.1:{tripwire.server_port}/denied',
                    '/loop': '/back', '/back': '/loop'}.get(self.path)
        if location:
            self.send_response(302)
            self.send_header('Location', location)
            self.send_header('Set-Cookie', 'synthetic=yes; Path=/; HttpOnly')
            body = b'never deliver the body of a redirect'
        elif self.path == '/news':
            self.send_response(200)
            body = b'<rss version="2.0"><channel><title>Fixture</title><item><title>New article</title><link>https://example.test/one</link></item></channel></rss>'
        elif self.path == '/challenge':
            self.send_response(401)
            self.send_header('WWW-Authenticate', 'Basic realm="Synthetic"')
        elif self.path in ('/large', '/stream'):
            self.send_response(200)
            body = b'x' * (4 * 1024 * 1024 + 1)
        elif self.path == '/held':
            for _ in range(500):
                if (root / 'release').exists():
                    break
                time.sleep(.01)
            self.send_response(302)
            self.send_header('Location', '/late')
        else:
            self.send_response(500)
        self.send_header('Content-Type', 'application/rss+xml')
        if self.path != '/stream':
            self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as tripwire, ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
    threading.Thread(target=tripwire.serve_forever, daemon=True).start()
    (root / 'port').write_text(str(server.server_port))
    server.serve_forever()
