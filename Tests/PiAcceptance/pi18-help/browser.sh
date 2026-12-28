#!/bin/bash
# Open only a loopback page. All reports, profiles and pasteboards are synthetic.
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
test "$(plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist")" = Pi
test "$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")" = Pi
test -s "$app/Contents/Resources/tr.lproj/InfoPlist.strings"
tmp="$(mktemp -d /private/tmp/pi18-help.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
for locale in en tr; do
    (
        while IFS= read -r name; do
            case "$name" in CRA_*|PI_*) unset "$name" ;; esac
        done < <(compgen -e)
        export CRA_APP="$app" CRA_SCENARIO_DATA="$tmp/$locale" CRA_BUDGETS=report
        export HOME="$CRA_SCENARIO_DATA/home" CFFIXED_USER_HOME="$CRA_SCENARIO_DATA/home"
        mkdir -p "$HOME/Library/Logs/DiagnosticReports"
        export PI_DATA_DIR="$CRA_SCENARIO_DATA" CRA_DATA_DIR="$CRA_SCENARIO_DATA" CRA_SYNC_ICLOUD_DIR="$CRA_SCENARIO_DATA/mock-cloud"
        for run in 1 2; do
            # The runner includes previous cra*.log files in expect-log searches.
            # Start a new log for each launch while retaining this test profile.
            rm -f "$CRA_SCENARIO_DATA"/cra*.log "$CRA_SCENARIO_DATA/chromium.log"
            scripts/scenario.sh "pi18-help-$locale"
            python3 -IS - "$CRA_APP" "$CRA_SCENARIO_DATA" "$locale" "$run" <<'PY'
from pathlib import Path
import json, plistlib, sys, zipfile
app, root = map(Path, sys.argv[1:3])
locale, run = sys.argv[3:]
info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
ident = 'Pi '+info['CFBundleShortVersionString']+' ('+info['CFBundleVersion']+')'
dest = root / ('diagnostics-'+locale+'.zip')
with zipfile.ZipFile(dest) as z:
    assert z.testzip() is None
    content = {n.split('/',1)[1]: z.read(n) for n in z.namelist() if not n.endswith('/')}
assert {'summary.txt','pages.txt','gpu.json','cra.log'} <= set(content)
summary = content['summary.txt'].decode()
assert summary.startswith(ident) and 'min (Pi)' in summary and 'min (Cra)' not in summary
settings=json.loads(summary.split('Settings:',1)[1].split('Extensions:',1)[0].strip())
assert settings['perfHidesSiteNames'] and settings['memberName'] is True
for marker in (b'PI18_QUERY_FIXTURE', b'PI18_MEMBER_FIXTURE'):
    assert all(marker not in b for b in content.values()), 'Diagnostic export failed the private marker check'
dest.unlink()  # Require a fresh ZIP after restart.
print(f'PASS F12 {locale} start {run}, live Pi menu, private Copy App Info, {len(content)} redacted diagnostic files')
PY
        done
    )
done
python3 -IB Tests/PiAcceptance/pi18-help/verify-bundle.py "$app"
