#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="${1:-$PWD/build/Pi.app}"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
test "$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")" = Pi
unset PI_DATA_DIR CRA_DATA_DIR CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p build/pi-qa
d="$(mktemp -d "$PWD/build/pi-qa/pi-private.XXXXXXXX")"
trap 'rm -rf "$d"' EXIT
export HOME="$d/home" CFFIXED_USER_HOME="$d/home" CRA_SCENARIO_DATA="$d" CRA_BUDGETS=report
export CRA_APP="$app" CRA_DIA_DIR="$d/test-dia"
mkdir -p "$HOME/Library/Logs/DiagnosticReports"
scripts/scenario.sh pi-private-twice
scripts/scenario.sh pi-history-audit
python3 -I -S - "$d" <<'PY'
import sqlite3,sys
from pathlib import Path
root=Path(sys.argv[1])
assert root.name.startswith("pi-private.") and root.parent.name=="pi-qa"
found=0
for hist in (root/'Chromium').glob('*/History'):
    if not hist.is_file() or root not in hist.resolve().parents:continue
    with sqlite3.connect(hist.as_uri()+'?mode=ro', uri=True) as db:
        assert db.execute("SELECT COUNT(*) FROM urls WHERE url LIKE '%pi-incognito-47953%'").fetchone()[0]==0
        found+=db.execute("SELECT COUNT(*) FROM urls WHERE url LIKE '%page.html?n=main%'").fetchone()[0]
assert found>0, 'No ordinary history record for the control page'
print("PASS Normal history recorded the control page and contained no private marker")
PY
