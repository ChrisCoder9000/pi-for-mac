#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
p=Tests/PiAcceptance/pi7-easel
bash "$p/recovery.sh"
source "$p/compile.sh"
python3 -I -S - "$temp" <<'PY'
from pathlib import Path
import sys, subprocess, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
seen=[]
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def do_GET(self):
        seen.append((self.path, self.headers.get("Cookie"), self.headers.get("Authorization")))
        if self.path in ["/same","/cross"]:
            self.send_response(302)
            self.send_header("Location","/ok" if self.path=="/same" else other+"/blocked")
            self.send_header("Set-Cookie","denied=true; Path=/")
            self.end_headers()
        elif self.path=="/offline":
            self.send_error(503)
        else:
            body=b"<html><head><title>Local Preview</title></head></html>"
            self.send_response(200)
            self.send_header("Content-Type","text/html")
            self.send_header("Content-Length",str(len(body)))
            self.end_headers()
            self.wfile.write(body)
with ThreadingHTTPServer(("127.0.0.1",0),Handler) as primary, ThreadingHTTPServer(("127.0.0.1",0),Handler) as denied:
    for server in [primary,denied]:
        threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        other=f"http://127.0.0.1:{denied.server_port}"
        exe=Path(sys.argv[1])/"check"
        subprocess.run([exe,f"http://127.0.0.1:{primary.server_port}"],check=True,timeout=60)
        assert [x[0] for x in seen]==["/same","/ok","/cross","/offline","/ok"],seen
        assert all(not c and not a for _,c,a in seen),seen
        print("PASS C16 • Loopback redirect stayed at the allowed port. The other server saw zero requests. No cookies or credentials accompanied the retry.")
        subprocess.run([exe,"reopen"],check=True,timeout=30)
    finally:
        primary.shutdown()
        denied.shutdown()
PY
