#!/bin/bash
# Keep the entire fixture, including Chromium, outside the user's real home.
set -euo pipefail
cd "$(dirname "$0")"/../../..
previous="$1"
current="${2:-$PWD/build/Pi.app}"
for app in "$previous" "$current"; do
  test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
  test -x "$app/Contents/MacOS/Pi"
done
test "$(plutil -extract CFBundleShortVersionString raw "$previous/Contents/Info.plist")" = 0.1.0-pi.10
test "$(plutil -extract CFBundleShortVersionString raw "$current/Contents/Info.plist")" = 0.1.0-pi.11
mkdir -p build/pi-qa
caseHome="$(mktemp -d "$PWD/build/pi-qa/upgrade.XXXXXXXX")"
trap 'rm -rf "$caseHome"' EXIT
externalHandler() {
    xcrun swift -e 'import AppKit
    for scheme in ["http","https"] { print(NSWorkspace.shared.urlForApplication(toOpen:URL(string:scheme + "://example.invalid/")!)?.lastPathComponent ?? "-") }'
}
defaultBefore="$(externalHandler)"
(
  unset PI_DATA_DIR CRA_DATA_DIR CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
  export HOME="$caseHome/home" CFFIXED_USER_HOME="$caseHome/home" CRA_SCENARIO_DATA="$caseHome" CRA_BUDGETS=report
  export CRA_DIA_DIR="$caseHome/home/Library/MarkerDia"
  for dir in MarkerArc MarkerDia 'Application Support/Arc' 'Application Support/Cra'; do
    mkdir -p "$HOME/Library/$dir" "$HOME/Library/Logs/DiagnosticReports"
    printf 'untouched %s\n' "$dir" > "$HOME/Library/$dir/sentinel"
  done
  for stage in before after again; do
    if [[ "$stage" == before ]]; then export CRA_APP="$previous"; else export CRA_APP="$current"; fi
    scripts/scenario.sh "pi-upgrade-$stage"
    python3 -I -S - "$stage" <<'PY'
from pathlib import Path
import json,sys,os
root=Path(os.environ['CRA_SCENARIO_DATA'])
for name in ['MarkerArc','MarkerDia','Application Support/Arc','Application Support/Cra']:
    p=root/'home/Library'/name
    assert (p/'sentinel').read_text()=='untouched '+name+'\n' and list(p.iterdir())==[p/'sentinel'],name
w=json.loads((root/'windows.json').read_text())['windows']
assert len(w)==2
state=sorted([(x['focusedSpaceID'],x.get('sidebarVisible',True),x['selectedTabPerSpace']) for x in w],key=str)
assert {x[1] for x in state}=={True,False}
assert len({x[0] for x in state})==2
assert len({str(x[2]) for x in state})==2
path=root/'expected.json'
if sys.argv[1]=='before': path.write_text(json.dumps(state))
else: assert json.loads(path.read_text())==[list(item) for item in state],state
print('PASS',sys.argv[1], 'two selections and sidebar states, protected fixture folders unchanged')
PY
  done
)
test "$defaultBefore" = "$(externalHandler)"
echo 'PASS The HTTP and HTTPS handlers stayed unchanged through an upgrade and another launch.'
