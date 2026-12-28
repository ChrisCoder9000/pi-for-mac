"""B02. The server requires the entire raw query and prohibits a cached replay."""
import http.server
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import uuid

root = Path(__file__).resolve().parents[3]
app = Path(os.environ.get("CRA_APP", root/"build/Pi.app")).resolve(strict=True)
expected = "/download?x=1&utm_source=required&x=2&sig=fixture%2Bmark"
requests = []

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith('/download'):
            requests.append(self.path)
        if self.path != expected:
            self.send_error(403)
            return
        data = f'<!doctype html><title>Accepted {len(requests)}</title>'.encode()
        self.send_response(200)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Type', 'text/html')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass

with tempfile.TemporaryDirectory(prefix='pi-link.') as directory, http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
    base = Path(directory)
    (base/'Tests/Scenarios').mkdir(parents=True)
    (base/'home').mkdir()
    (base/'tmp').mkdir()
    shutil.copytree(root/'scripts',base/'scripts')
    shutil.copytree(root/'Tests/Fixtures',base/'Tests/Fixtures')
    shutil.copyfile(root/'test-local.sh',base/'test-local.sh')
    plan = (root/'Tests/Scenarios/pi-copy-signed.scenario').read_text()
    plan = plan.replace('${PAGE}', f'http://127.0.0.1:{server.server_port}/download')
    plan = plan.replace('local.pi.synthetic.signed-links', 'local.pi.synthetic.'+uuid.uuid4().hex)
    plan += '''cra://debug?cdp=Runtime.evaluate&params={"expression":"document.title","returnByValue":true}
expect-log "value":"Accepted 2"
'''
    (base/'Tests/Scenarios/roundtrip.scenario').write_text(plan)
    env = dict(os.environ, HOME=str(base/'home'),CFFIXED_USER_HOME=str(base/'home'),
               TMPDIR=str(base/'tmp')+'/',CRA_APP=str(app))
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        subprocess.run(['bash','test-local.sh','roundtrip'],env=env,cwd=base,check=True)
    finally:
        server.shutdown()
    assert requests == [expected, expected], requests
    print('PASS two independent HTTP 200 responses with identical duplicate parameters, required tracking key and escaped signature')
