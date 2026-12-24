#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi11-capture
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
test -x "$CRA_APP/Contents/MacOS/Pi"
test "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
unset CRA_TEST_INPUT_WINDOW PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_DATA CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT CRA_BUDGETS
base="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$base"
base="$(cd "$base" && pwd -P)"
root="$(mktemp -d "$base/pi11-capture.XXXXXXXX")"
mkdir -p "$root/Tests/Scenarios" "$root/home/Library/Logs/DiagnosticReports"
echo "Isolated capture root $root"
cp -R scripts "$root/"
cp -R Tests/Fixtures "$root/Tests/"
scenario=pi11-capture-share-filter
cat Tests/Scenarios/pi8-capture-menu-stays.scenario "$fixture/filter.scenario.in" >"$root/Tests/Scenarios/$scenario.scenario"
echo "env CRA_TEST_PASTEBOARD=local.pi.synthetic.pi11-share.$$" >>"$root/Tests/Scenarios/$scenario.scenario"
# Never ask the real binary to present a system picker or open Messages.
if grep -E 'run=(Share|Send)' "$root/Tests/Scenarios/$scenario.scenario"; then exit 8; fi
cd "$root"
env HOME="$root/home" CFFIXED_USER_HOME="$root/home" CRA_TEST_PASTEBOARD="local.pi.synthetic.pi11-share.$$" \
    bash scripts/scenario.sh "$scenario" 2>&1 | tee "$root/result.log"
grep -Fq "$scenario: passed" "$root/result.log"
python3 -IS - "build/scenarios/$scenario/cra.log" <<'PY'
from pathlib import Path
import re,sys
report=Path(sys.argv[1]).read_text()
sizes=re.findall(r'pasteboard image (?:copied|filtered): (\d+x\d+)',report)
assert len(sizes)==2 and len(set(sizes)) == 1
print("PASS C10 typed Share only filters the menu and retains the private clipboard image dimensions.")
PY
