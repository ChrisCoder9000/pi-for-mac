from pathlib import Path
import sys
p=Path(sys.argv[1])/'scripts/scenario.sh'
s=p.read_text()
a=s.index('        if self.path.startswith("/fresh"):')
s=s[:a]+'''        if self.path.startswith("/pi-version.js"):
            Handler.script = getattr(Handler,"script",0)+1
            body = f"document.title += ' asset {Handler.script}'".encode()
            self.send_response(200)
            self.send_header("Content-Type","text/javascript")
            self.send_header("Cache-Control","public, max-age=86400")
            self.send_header("Content-Length",str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/fresh": print("NAV requests", self.headers.get("Cache-Control"), flush=True)
'''+s[a:]
s=s.replace('answer {Handler.fresh}<div style=height:5000px></div>','answer {Handler.fresh}<div style=height:5000px></div><script src=/pi-version.js></script>')
p.write_text(s)
