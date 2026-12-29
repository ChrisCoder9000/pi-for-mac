#!/bin/bash
# The two app versions share only a disposable profile, including Chromium.
set -euo pipefail
cd "$(dirname "$0")"/../../..
previous="${1:?Supply the previous Pi.app and optionally the new Pi.app}"
current="${2:-$PWD/build/Pi.app}"
for app in "$previous" "$current"; do
  test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
  test "$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")" = Pi
  test -x "$app/Contents/MacOS/Pi"
done
fromVersion="$(plutil -extract CFBundleShortVersionString raw "$previous/Contents/Info.plist")"
toVersion="$(plutil -extract CFBundleShortVersionString raw "$current/Contents/Info.plist")"
case "$fromVersion/$toVersion" in
  0.1.0-pi.10/0.1.0-pi.11|0.1.0-pi.11/0.1.0-pi.12|0.1.0-pi.11/0.1.0-pi.13|0.1.0-pi.12/0.1.0-pi.13|0.1.0-pi.13/0.1.0-pi.14|0.1.0-pi.14/0.1.0-pi.15|0.1.0-pi.15/0.1.0-pi.16|0.1.0-pi.16/0.1.0-pi.17|0.1.0-pi.17/0.1.0-pi.21)
    printf 'Rehearsing Pi upgrade from %s to %s\n' "$fromVersion" "$toVersion" ;;
  *)
    printf 'Unsupported Pi upgrade from %s to %s. Expected Preview 10 to 11, 11 to 12, 11 or 12 to 13, 13 to 14, 14 to 15, 15 to 16, 16 to 17, or 17 to 21.\n' "$fromVersion" "$toVersion" >&2
    exit 2 ;;
esac
mkdir -p build/pi-qa
caseHome="$(mktemp -d "$PWD/build/pi-qa/upgrade.XXXXXXXX")"
trap 'rm -rf "$caseHome"' EXIT
externalHandler() {
    xcrun swift -e 'import AppKit
    for scheme in ["http","https"] { print(NSWorkspace.shared.urlForApplication(toOpen:URL(string:scheme + "://example.invalid/")!)?.standardizedFileURL.path ?? "-") }'
}
defaultBefore="$(externalHandler)"
(
  # Ignore any inherited test profile, import sources, endpoints and command files.
  while IFS= read -r name; do
    case "$name" in CRA_*|PI_*) unset "$name" ;; esac
  done < <(compgen -e)
  export HOME="$caseHome/home" CFFIXED_USER_HOME="$caseHome/home" CRA_SCENARIO_DATA="$caseHome" CRA_BUDGETS=report
  export PI_DATA_DIR="$caseHome" CRA_DATA_DIR="$caseHome" CRA_SYNC_ICLOUD_DIR="$caseHome/mock-cloud"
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
assert root.name.startswith('upgrade.') and root.parent.name=='pi-qa'
assert all(Path(os.environ[k]).resolve()==root.resolve() for k in ['PI_DATA_DIR','CRA_DATA_DIR'])
assert all(Path(os.environ[k]).resolve()==(root/'home').resolve() for k in ['HOME','CFFIXED_USER_HOME'])
for name in ['MarkerArc','MarkerDia','Application Support/Arc','Application Support/Cra']:
    p=root/'home/Library'/name
    assert (p/'sentinel').read_text()=='untouched '+name+'\n' and list(p.iterdir())==[p/'sentinel'],name
w=json.loads((root/'windows.json').read_text())['windows']
assert len(w)==2
state=sorted([(x['focusedSpaceID'],x.get('sidebarVisible',True),x['selectedTabPerSpace']) for x in w],key=str)
assert {x[1] for x in state}=={True,False}
seed=json.loads(Path('Tests/Fixtures/TwoProfiles/sidebar.json').read_text())
sidebar=json.loads((root/'sidebar.json').read_text())
assert {x[0] for x in state}==set(seed['spaceOrder'])
assert {s['id']:s.get('profileID') for s in sidebar['spaces']}=={s['id']:s.get('profileID') for s in seed['spaces']}
assert {p['id'] for p in sidebar['profiles']}=={p['id'] for p in seed['profiles']}
assert len({str(x[2]) for x in state})==2
path=root/'expected.json'
if sys.argv[1]=='before': path.write_text(json.dumps(state))
else: assert json.loads(path.read_text())==[list(item) for item in state],state
print('PASS',sys.argv[1], 'two selections, profile IDs and sidebar states, protected fixture folders unchanged')
PY
  done
)
test "$defaultBefore" = "$(externalHandler)"
echo 'PASS The HTTP and HTTPS handlers stayed unchanged through an upgrade and another launch.'
