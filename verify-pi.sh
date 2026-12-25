#!/bin/bash
# Pi-only release checks. Keep upstream tests and disposable browser profiles separate.
set -euo pipefail
cd "$(dirname "$0")"
app="${CRA_APP:-$PWD/build/Pi.app}"
test -d "$app"
codesign --verify --deep --strict --verbose=2 "$app"
plist="$app/Contents/Info.plist"
[ "$(plutil -extract CFBundleIdentifier raw "$plist")" = local.pi.desktop ]
[ "$(plutil -extract CFBundleExecutable raw "$plist")" = Pi ]
[ "$(plutil -extract CFBundleDisplayName raw "$plist")" = Pi ]
cmp resources/Pi-Space-Reader.html "$app/Contents/Resources/Pi-Space-Reader.html"
bash scripts/test-pi-isolation.sh "$plist"
bash Tests/PiAcceptance/pi13-policy/run.sh
python3 Tests/PiAcceptance/pi13-feed/run.py
bash Tests/PiAcceptance/pi13-ui/run.sh
bash scripts/test-idle-timers-prefs.sh
bash scripts/test-pi-handoff.sh "$app"
mkdir -p build/pi-qa
home=$(mktemp -d "$PWD/build/pi-qa/run.XXXXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_ARC_DIR="$PWD/Tests/Fixtures/Arc"
export PI_SHEET_SCREENSHOTS="$PWD/build/review"
for suite in pi-launch-guard pi-meeting pi-search-review pi-migration-recovery local-sidebar pi-classic-settings pi-visual-metrics pi-import-review pi-import-memory pi-bookmarks pi-documents pi-motion pi-tab-sharing pi-quote pi-shared-documents pi-workspace pi-notes pi-shortcuts key-bindings pi-ai pi-permissions store cloud-sync ask-on-page-content ask-on-page-service ask-on-page-lifecycle ask-on-page-quotes; do
    bash "scripts/test-$suite.sh"
done
node Tests/PiSpaceReaderTests.js
CRA_APP="$app" ./test-local.sh pi-import-arc pi-import-dia pi-import-history pi-import-long local-first-run pi-notes pi-notes-split arc-file-menu arc-tabs-menu arc-parity-actions
