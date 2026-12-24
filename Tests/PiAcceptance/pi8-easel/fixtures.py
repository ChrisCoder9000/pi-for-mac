from pathlib import Path
import re, subprocess, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# Existing 60-second H.264 test fixture, video only.
film = Path('Tests/Fixtures/Pages/film.mp4').read_bytes()
assert b'vide' in film and b'soun' not in film
hits = []
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def do_GET(self):
        hits.append((self.server.server_port, self.path, self.headers.get("Cookie")))
        if self.path in ('/home/red','/home/blue'):
            marker = self.path.rsplit('/',1)[1]
            body = b'<html><title>home</title></html>'
            self.send_response(200)
            self.send_header('Content-Type','text/html')
            self.send_header('Set-Cookie',f'testProfile={marker}; Path=/; SameSite=Lax')
        elif self.path == '/jump':
            self.send_response(302)
            self.send_header('Location','/arrive')
            self.end_headers()
            return
        elif self.path == '/arrive':
            cookie = self.headers.get('Cookie')
            if cookie not in ['testProfile=red','testProfile=blue']:
                self.send_error(403)
                return
            body = f'<html><title>session-{cookie.split("=")[1]}</title></html>'.encode()
            self.send_response(200)
            self.send_header('Content-Type','text/html')
        elif self.path == '/player':
            body = b'<html><body><video src="/film.mp4" muted playsinline preload="auto" controls></video></body></html>'
            self.send_response(200)
            self.send_header('Content-Type','text/html')
        elif self.path == '/film.mp4':
            body = film
            requested = re.fullmatch(r'bytes=(\d+)-(\d*)', self.headers.get('Range',''))
            self.send_response(206 if requested else 200)
            self.send_header('Content-Type','video/mp4')
            self.send_header('Accept-Ranges','bytes')
            if requested:
                start=int(requested[1])
                end=min(int(requested[2] or len(body)-1),len(body)-1)
                self.send_header('Content-Range',f'bytes {start}-{end}/{len(body)}')
                body=body[start:end+1]
        else:
            self.send_error(404)
            return
        self.send_header('Content-Length',str(len(body)))
        self.end_headers()
        self.wfile.write(body)

def run(*args):
    subprocess.run([sys.argv[1],*args],check=True,timeout=40)
run('save')
run('reopen')
with ThreadingHTTPServer(('127.0.0.1',0),Handler) as main, ThreadingHTTPServer(('127.0.0.1',0),Handler) as denied:
    for server in (main,denied):
        threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        run('profiles',f'http://127.0.0.1:{main.server_port}')
        for path in ['/jump','/arrive']:
            cookies = [c for _,target,c in hits if target == path]
            assert 'testProfile=red' in cookies and 'testProfile=blue' in cookies, hits
            assert cookies[-1] is None, hits
        run('player',f'http://127.0.0.1:{main.server_port}',f'http://127.0.0.1:{denied.server_port}')
        assert not any(port==denied.server_port for port,_,_ in hits),hits
        assert [(path,cookie) for _,path,cookie in hits if path=='/player']==[('/player',None),('/player',None)],hits
        assert any(path=='/film.mp4' for _,path,_ in hits),hits
        print("PASS C16 • Two clean player loads. No requests reached the disallowed origin.")
    finally:
        main.shutdown()
        denied.shutdown()
