"""Replay a disposable Live Folder session over IPv4 loopback only."""
import argparse
from http.client import HTTPConnection
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
from threading import Thread
import time

HERE = Path(__file__).resolve().parent
DASHBOARD = (HERE.parents[1] / 'Fixtures/LiveFolders/github-dashboard.json').read_bytes()
# Test the same cacheable address before login, after login, after logout and on recovery.
# A boolean records the presence of the fixture cookie. No header values are logged.
COOKIE = 'pi_fixture=active'
STEPS = [
    ('/pulls', False, 401, b'{"logged_in":false}'),
    ('/session/start', False, 200, b'{}'),
    ('/pulls', True, 200, DASHBOARD),
    ('/pulls', True, 403, b'{"message":"SSO required"}'),
    ('/pulls', True, 429, b'{"message":"rate limited"}'),
    ('/session/end', True, 200, b'{}'),
    ('/pulls', False, 401, b'{"logged_in":false}'),
    ('/session/start', False, 200, b'{}'),
    ('/pulls', True, 200, DASHBOARD),
    # Leave the redirect until the end so we can diagnose it independently
    # of cookie handling across the sign-out and second login.
    ('/pulls', True, 302, b''),
    ('/session/end', True, 200, b'{}'),
]


class Responder(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        seen = self.server.seen
        i = len(seen)
        actual = self.path, COOKIE in self.headers.get("Cookie", "").split("; ")
        seen.append(actual)
        if i >= len(STEPS) or actual != STEPS[i][:2]:
            self.send_error(409)
            return
        path, _, status, data = STEPS[i]
        self.send_response(status)
        if path.startswith('/session/'):
            value = COOKIE if path == '/session/start' else 'pi_fixture=; Max-Age=0'
            self.send_header('Set-Cookie', value + '; Path=/; HttpOnly; SameSite=Lax')
        if status == 302:
            self.send_header('Location', '/login')
        self.send_header('Content-Type', 'application/json')
        self.send_header('Cache-Control', 'private, max-age=900' if path == '/pulls' else 'no-store')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)


def fixture_only(port):
    """Check the server sequence without launching or simulating a browser."""
    for path, present, status, body in STEPS:
        connection = HTTPConnection('127.0.0.1', port, timeout=3)
        try:
            connection.request('GET', path, headers={'Cookie': COOKIE} if present else {})
            response = connection.getresponse()
            assert response.status == status and response.read() == body
            assert (response.getheader('Location') == '/login') == (status == 302)
            if path.startswith('/session/'):
                assert ('Max-Age=0' in response.getheader('Set-Cookie')) == (path == '/session/end')
        finally:
            connection.close()
    print("PASS server fixture only, no browser launched")


def browser(base, server):
    port = server.server_port
    # This helper validates the local bundle identifier, ad hoc signature and synthetic home.
    session = runpy.run_path(str(HERE.parent / 'pi16-windows/session.py'))
    app = session['app']
    assert app.name == 'Pi.app' and 'Applications' not in app.parts
    profile = base / 'profile'
    profile.mkdir()
    (profile / 'settings.json').write_text(json.dumps({'hasSeenImportPrompt': True}))
    log = base / 'session.log'
    commands = base / 'commands'
    commands.touch()
    env = session['environment'](base, profile, False)
    env.update(CRA_COMMAND_FILE=str(commands), TMPDIR=str(base) + '/')
    for key in list(env):
        if key.lower() in ('http_proxy', 'https_proxy', 'all_proxy'):
            del env[key]
    env.update(NO_PROXY='127.0.0.1', no_proxy='127.0.0.1')
    args = [str(session['exe']), '--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1']
    with log.open('wb') as stream:
        child = subprocess.Popen(args, cwd=base, env=env, stdout=stream, stderr=subprocess.STDOUT)

    def send(command):
        with commands.open('a') as out:
            print('cra://' + command, file=out)

    def expect(suffix, start=0):
        end = time.monotonic() + 25
        while child.poll() is None and time.monotonic() < end:
            text = log.read_bytes()[start:].decode(errors='replace')
            if any(line.endswith(suffix) for line in text.splitlines()):
                return
            if any(path == '/login' for path, _ in server.seen):
                raise AssertionError('The engine followed a redirect to /login before plugin approval')
            time.sleep(.07)
        raise AssertionError('Missing ' + suffix)

    try:
        expect(f'pid {child.pid} reads commands from CRA_COMMAND_FILE')
        origin = f'http://127.0.0.1:{port}'
        for index, (path, present, status, data) in enumerate(STEPS, start=1):
            start = log.stat().st_size
            send('debug?pluginFetch=' + origin + path)
            body = f'{len(data.decode())} chars' if data else 'empty'
            final = '/login' if status == 302 else path
            expect(f'plugin fetch status={status} body={body} url={origin}{final}', start)
            print(f'PASS step {index} {path}, fixture cookie {present}, HTTP {status}, body {body}', flush=True)
        send('debug?quit=1')
        assert child.wait(timeout=25) == 0 and 'fault:' not in log.read_text(errors='replace')
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fixture-only', action='store_true')
    parser.add_argument('--lifecycle-only', action='store_true',
                        help='test cookies, HTTP errors and recovery separately from redirects')
    args = parser.parse_args()
    if args.lifecycle_only:
        STEPS = [step for step in STEPS if step[2] != 302]
    if not __debug__ or (not args.fixture_only and not os.getenv('CRA_APP')):
        parser.error('Enable assertions and supply CRA_APP for a browser test.')
    os.umask(0o077)
    with ThreadingHTTPServer(('127.0.0.1', 0), Responder) as server:
        server.seen = []
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            if args.fixture_only:
                fixture_only(server.server_port)
            else:
                with tempfile.TemporaryDirectory(dir='/tmp', prefix='pi-live-folders.') as folder:
                    browser(Path(folder), server)
            assert server.seen == [step[:2] for step in STEPS]
            if args.lifecycle_only:
                print('PASS 10 requests in order, session lifecycle only, redirect test excluded')
            else:
                print('PASS 11 requests in order, no automatic redirect to /login')
        finally:
            server.shutdown()
