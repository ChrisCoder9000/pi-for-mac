"""Install the local test endpoints into the temporary server only."""
from pathlib import Path
import json, sys
root=Path(sys.argv[1]).resolve()
suite=Path(__file__).parent.resolve()
assert root.name.startswith('pi8-browser.')
p=root/'scripts/scenario.sh'
s=p.read_text()
a=s.index('        if self.path.startswith("/fresh"):')
s=s[:a]+'''        if self.path.startswith('/b10/'):
            code=self.path.split('/')[-1]
            if code not in ('A','B','C','D','E','F','G','H','I','J'):
                self.send_error(404)
                return
            body=bytes([ord(code)])*65536
            print('B10 start '+code, flush=True)
            self.send_response(200)
            self.send_header("Content-Type","application/octet-stream")
            self.send_header("Content-Disposition",'attachment; filename="report.bin"')
            self.send_header("Content-Length",str(len(body)*4))
            self.send_header("Cache-Control","no-store")
            self.end_headers()
            try:
                self.wfile.write(body)
                self.wfile.flush()
                if code in ('A','B'):
                    time.sleep(15)
                if code=='F':
                    print("B10 cut "+code,flush=True)
                    self.close_connection=True
                    return
                self.wfile.write(body*3)
                print("B10 sent "+code,flush=True)
            except (ConnectionResetError,BrokenPipeError):
                print("B10 disconnect "+code,flush=True)
            return
'''+s[a:]
a=s.index('  cp "$DATA"/cra*.log')
s=s[:a]+'''  for state in downloads.json settings.json; do
    if [ -f "$DATA/$state" ]; then cp "$DATA/$state" "$OUT/$state"; fi
  done
  ls -A "$DATA/home/Downloads" > "$OUT/default-folder.txt"
'''+s[a:]
a=s.index('      old="$PID"; send ')
s=s[:a]+'''      if [ "$NAME" = pi-transfer-move ]; then
        mv "$ROOT/files/pi-transfer-move/chosen" "$ROOT/files/pi-transfer-move/retired" || exit 1
      fi
'''+s[a:]
p.write_text(s)
for case in suite.glob('pi-transfer-*.scenario'):
    location=root/'files'/case.stem
    for name in ['chosen','shifted','profile']:
        (location/name).mkdir(parents=True)
    (root/'Tests/Scenarios'/case.name).write_text(case.read_text().replace('@folder@',str(location)))
