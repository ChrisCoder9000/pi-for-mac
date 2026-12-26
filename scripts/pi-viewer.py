#!/usr/bin/env python3
"""Read-only, same-Mac Pi document viewer. Start explicitly for one profile."""
import argparse
import contextlib
import fcntl
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import stat
import threading
from urllib.parse import unquote


PAGE = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pi · Local viewer</title><link rel="stylesheet" href="/style.css">
<script defer src="/viewer.js"></script></head><body>
<header><b>π</b> Pi <span>Local viewer</span></header>
<main><div><span id="status" role="status">Opening the link…</span><button>Refresh</button></div>
<article hidden><h1 dir="auto"></h1><p dir="auto"></p></article>
<footer>Read-only · Anyone with the link on this Mac can read the published text while the viewer runs.</footer>
</main></body></html>"""
STYLE = """
*{box-sizing:border-box}body{margin:0 auto;width:min(760px,88%);color:#242743;background:#f8f8fd;font:16px/1.6 system-ui,sans-serif}
header,div{display:flex;align-items:center;gap:12px}header{font-weight:650;font-size:20px;margin:6vh 0}
b{background:linear-gradient(145deg,#4933c9,#4a8afa);border-radius:11px;width:37px;text-align:center;font:italic bold 29px/37px Georgia;color:white}
span,footer{font-size:14px;color:#53597b;font-weight:450}div{justify-content:space-between}
article{overflow-wrap:anywhere}h1{font-size:clamp(28px,5vw,44px);line-height:1.13;letter-spacing:-.03em}
p{font-size:18px;white-space:pre-wrap}button{border:0;border-radius:20px;padding:8px 17px;background:#4438b6;color:white;font:inherit;cursor:pointer}
footer{margin:8vh 0 3vh;border-top:1px solid #8787ac66;padding-top:1em}
@media(prefers-color-scheme:dark){body{background:#1b1b2a;color:#ededff}span,footer{color:#c4c6df}button{background:#534dce}}
"""
SCRIPT = """
'use strict';
const statusLine = document.querySelector('#status'), article = document.querySelector('article');
let generation = 0;
function clearPage() {
  generation++;
  article.hidden = true;
  article.querySelector('h1').textContent = article.querySelector('p').textContent = '';
  statusLine.textContent = 'Opening the link…';
}
async function refresh() {
  clearPage();
  const ticket = generation, key = location.hash.slice(1);
  if (!/^[a-f0-9]{64}\\.[a-f0-9]{64}$/.test(key)) {
    statusLine.textContent = 'Open a complete viewer link from Pi.';
    return;
  }
  const timer = new AbortController();
  const timeout = setTimeout(() => timer.abort(), 5000);
  try {
    const response = await fetch('/read', {method:'POST', headers:{Authorization:'Bearer '+key},
      cache:'no-store', credentials:'omit', mode:'same-origin', redirect:'error', signal:timer.signal});
    if (ticket !== generation) return;
    if (!response.ok) {
      statusLine.textContent = 'This link is unavailable or has been revoked.';
      return;
    }
    const value = await response.json();
    if (ticket !== generation) return;
    article.querySelector('h1').textContent = value.title;
    article.querySelector('p').textContent = value.text;
    article.hidden = false;
    statusLine.textContent = value.kind + ' · Latest published version';
  } catch {
    if (ticket === generation) statusLine.textContent = 'Viewer unavailable. Check that the host is running.';
  } finally { clearTimeout(timeout); }
}
document.querySelector('button').addEventListener('click', refresh);
addEventListener('hashchange', refresh);
addEventListener('pagehide', clearPage);
addEventListener('pageshow', refresh);
"""
ASSETS = {"/": ("text/html", PAGE), "/style.css": ("text/css", STYLE), "/viewer.js": ("text/javascript", SCRIPT)}
MAX_BYTES = 512 * 1024


def check_owner(fd, directory=False):
    mode = os.fstat(fd)
    valid = stat.S_ISDIR(mode.st_mode) if directory else stat.S_ISREG(mode.st_mode) and mode.st_nlink == 1
    if not valid or mode.st_uid != os.geteuid() or mode.st_mode & 0o077:
        raise ValueError("Private files and folders must belong to this user.")


# Match PiViewer.Publication and PiSnapshot.validate in the app. A record
# the owner cannot review and revoke must never remain readable here.
REVISION = re.compile(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
BLOCKED = re.compile(r"""(?i)\b(?:file|data|javascript|blob|smb|ftp):|(?:^|[\s("'<])(?:~/|/(?:Users|Volumes|private|var|etc|tmp)/)|(?://|\\\\)[^\s/?#]*@|\b(?:localhost|127\.\d+\.\d+\.\d+|0\.0\.0\.0|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(?:1[6-9]|2\d|3[01])\.\d+\.\d+)\b|\[::1\]""")


def unique_fields(pairs):
    record = dict(pairs)
    if len(record) != len(pairs):
        raise ValueError("Duplicate publication field.")
    return record


def check_host(server):
    # Recheck credentials and identity on every read. A still-open descriptor
    # must not serve a folder or port marker the app can no longer reach.
    check_owner(server.directory, directory=True)
    check_owner(server.marker)
    if not os.path.samestat(os.fstat(server.directory), os.stat(server.folder_path, follow_symlinks=False)):
        raise ValueError("Viewer directory changed.")
    marker = os.stat("service.port", dir_fd=server.directory, follow_symlinks=False)
    if (not os.path.samestat(os.fstat(server.marker), marker)
            or os.pread(server.marker, 7, 0) != str(server.server_port).encode("ascii")):
        raise ValueError("Viewer marker changed.")


def read_document(server, name, key):
    # name is an exact 64-character lowercase hex string, never a path.
    check_host(server)
    directory = server.directory
    fd = os.open(name + ".viewer", os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW, dir_fd=directory)
    with os.fdopen(fd, "rb") as stream:
        check_owner(fd)
        raw = stream.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES:
        return None
    record = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_fields)
    if (not isinstance(record, dict) or type(record.get("port")) is not int
            or record["port"] != server.server_port or not hmac.compare_digest(record["secret"], key)
            or not REVISION.fullmatch(record["revision"])):
        return None
    text = record["content"]
    fields = ("kind", "title", "text")
    if (not isinstance(text, dict) or text.get("kind") not in ("Note", "Easel")
            or not all(isinstance(text.get(k), str) for k in fields)):
        return None
    title, body = text["title"], text["text"]
    if (not title.strip() or len(title.encode()) > 1024 or len(body.encode()) > 256 * 1024
            or re.search(r"[\r\n\v\f\x85\u2028\u2029]", title)):
        return None
    full = title + "\n" + body
    if BLOCKED.search(full) or BLOCKED.search(unquote(full)):
        return None
    check_host(server)
    return {k: text[k] for k in fields}


class Viewer(BaseHTTPRequestHandler):
    timeout = 5
    def log_message(self, *args):
        pass  # No request lines, viewer credentials, addresses or document data in logs.

    def reply(self, status, kind="text/plain", content=""):
        body = content.encode()
        self.send_response(status)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; "
                         "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.send_header("Referrer-Policy", "same-origin")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_error(self, code, message=None, explain=None):
        self.reply(code)

    def do_GET(self):
        if self.headers.get_all("Host") != [self.server.host] or self.path not in ASSETS:
            return self.reply(404)
        self.reply(200, *ASSETS[self.path])

    def do_POST(self):
        if (self.path != "/read" or self.headers.get_all("Host") != [self.server.host]
                or self.headers.get_all("Origin") != ["http://" + self.server.host]
                or self.headers.get("Sec-Fetch-Site", "same-origin") != "same-origin"):
            return self.reply(403)
        credential = re.fullmatch(r"Bearer ([a-f0-9]{64})\.([a-f0-9]{64})", self.headers.get("Authorization", ""))
        if credential:
            try:
                content = read_document(self.server, *credential.groups())
            except (OSError, KeyError, ValueError, TypeError, RecursionError):
                content = None
            if content:
                return self.reply(200, "application/json", json.dumps(content))
        self.reply(404)


class LocalServer(ThreadingHTTPServer):
    slots = threading.BoundedSemaphore(16)

    def handle_error(self, request, client_address):
        pass

    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            return self.shutdown_request(request)
        super().process_request(request, client_address)

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()


def serve(directory, port):
    if not re.fullmatch(r"ViewerLinks-(?:Default|[0-9a-fA-F-]{36})", directory.name):
        raise ValueError("Choose the viewer folder shown in Shared Documents.")
    directory.mkdir(mode=0o700, exist_ok=True)
    with contextlib.ExitStack() as cleanup:
        root = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        cleanup.callback(os.close, root)
        check_owner(root, directory=True)
        server = cleanup.enter_context(LocalServer(("127.0.0.1", port), Viewer))
        server.host = "127.0.0.1:" + str(server.server_port)
        server.directory = root
        server.folder_path = directory
        # A failed bind or second process must never clobber an active port.
        lock = os.open("service.port", os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600, dir_fd=root)
        cleanup.callback(os.close, lock)
        check_owner(lock)
        server.marker = lock
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        os.ftruncate(lock, 0)
        os.write(lock, str(server.server_port).encode("ascii"))
        print("Pi viewer listening on " + server.host + ". Press Ctrl-C to stop.", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="private folder from Shared Documents → Viewer Link")
    parser.add_argument("--port", type=int, default=51357)
    args = parser.parse_args()
    if args.port != 0 and not 1024 <= args.port <= 65535:
        parser.error("Choose a port from 1024 to 65535.")
    try:
        serve(args.directory, args.port)
    except KeyboardInterrupt:
        pass
    except (ValueError, OSError):
        parser.exit(1, "Could not start the local viewer. Check the private folder, ownership and port availability.\n")
