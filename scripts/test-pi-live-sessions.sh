#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-live-sessions.XXXXXX")"
cleanup() {
    if [ -n "${server:-}" ]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 Sources/CraPluginHost/main.swift -framework JavaScriptCore -o "$tmp/CraPluginHost"
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
    Tests/Support/PiLiveTransport.swift -o "$tmp/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
    -emit-module-path "$tmp/CraEngine.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" -I "$tmp" -L "$tmp" -lCraEngine \
    Sources/Cra/Perf/Perf.swift Sources/Cra/Services/{CraLog,Scheduler,Persistence,LiveFolderManager,LiveFolderPluginStore,PiRestrictedFetch}.swift \
    Tests/Support/ManualScheduler.swift Tests/PiLiveSessionTests.swift -o "$tmp/test"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
plugin="$CRA_DATA_DIR/LiveFolderPlugins/pi.fixture"
mkdir -p "$plugin"
cp resources/live-folder-plugins/rss/icon.svg "$plugin/"
python3 -I -S - "$tmp" "$plugin" <<'PY' &
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import sys,time,json
from pathlib import Path
scratch,plugin=map(Path,sys.argv[1:])
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        with (scratch/'requests').open('a') as f: print(self.path,file=f)
        mode=self.path[1:]
        if mode.startswith('final-'):
            # PiLiveTransport forwards Location as the engine's final URL.
            # Simulate a completed hop without sending anything off loopback.
            _,kind,status=mode.split('-')
            self.send_response(int(status))
            if kind=='path':
                self.send_header('Location',origin+'/unreviewed')
            elif kind=='origin':
                self.send_header('Location','http://127.0.0.1:1/unreviewed')
            self.end_headers()
            self.wfile.write(b'fixture-body')
            return
        if not mode.endswith(('-redirect','-second')):
            for i in range(1000):
                if mode=='control' or (scratch/('release-'+mode)).exists(): break
                time.sleep(.01)
            self.send_response(302)
            self.send_header('Location',origin+self.path+'-redirect')
        else:
            self.send_response(200)
        self.end_headers()
        (scratch/('done-'+mode)).touch()
server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
origin='http://127.0.0.1:'+str(server.server_port)
(plugin/'manifest.json').write_text(json.dumps(dict(id='pi.fixture',name='Fixture',version='1.0',apiVersion=1,entry='main.js',sessionOrigins=[origin])))
(plugin/'main.js').write_text('''
const origin = "ORIGIN";
return {
    describe() {return {folderTitle:"Fixture", menuTitle:"Fixture", icon:"icon.svg", filters:[], statusMessages:{}};},
    signIn() {return {title:"Sign in",url:origin,warning:""};},
    finalResponses(paths) {
        return paths.map(path => {
            const url = origin + path;
            const response = cra.session.fetch(url);
            return {status:response.status, original:response.url === url, body:response.body};
        });
    },
    checks() {
        cra.session.fetch(origin + "/checks");
        return {checks:{passed:1, failed:0, pending:0, skipped:0, failing:[]}};
    },
    refresh(input) {
        const url = origin + "/" + input.settings.mode;
        cra.session.fetch(url);
        cra.session.fetch(url + "-second");
        return {items:[], actions:[], preservedGroups:[]};
    }
};
'''.replace('ORIGIN', origin))
(scratch/'ready').touch()
server.serve_forever()
PY
server=$!
for i in {1..300}; do [ -f "$tmp/ready" ] && break; sleep .01; done
test -f "$tmp/ready"
"$tmp/test" "$tmp"
