from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
dashboard = Path("Tests/Fixtures/LiveFolders/github-dashboard.json").read_bytes()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        mode = (root / "mode").read_text()
        with (root / "requests").open("a") as log:
            print(mode, self.path, file=log)
        status, body = 200, dashboard
        if mode.startswith("sso-") and (root / ("seen-" + mode)).exists():
            if mode == "sso-json":
                body = b'{"logged_in": false}'
            else:
                status, body = (401 if mode == "sso-out" else 429, b"")
        elif mode == "held":
            for _ in range(1200):
                if (root / "release").exists():
                    break
                time.sleep(.01)
        elif mode in ("out", "all-out") or self.path == "/login":
            status, body = 401, b""
        elif mode == "redirect":
            status, body = 302, b""
        elif mode in ("limited", "all-limited"):
            status, body = 429, b""
        elif mode in ("fallback", "fallback-limited"):
            status, body = (401 if mode == "fallback" else 429, b"") if self.path == "/search" else (200, b'{"results":[]}')
        (root / ("seen-" + mode)).touch()
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "https://github.com/login")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        (root / ("done-" + mode)).touch()


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
(root / "port").write_text(str(server.server_port))
server.serve_forever()
