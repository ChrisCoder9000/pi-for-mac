#!/bin/bash
# Smoke checks using a fresh macOS home and a disposable Chromium profile per scenario.
set -euo pipefail
cd "$(dirname "$0")"
app="${CRA_APP:-$PWD/build/Pi.app}"
test -d "$app"
identifier="$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)"
executable="$(/usr/bin/plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$identifier" != local.pi.desktop || "$executable" != Pi || ! -x "$app/Contents/MacOS/Pi" ]]; then
    echo "Expected the Pi test app. Nothing launched." >&2
    exit 2
fi
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_SCENARIO_DATA CRA_SCENARIO_SCREEN CRA_FLAGS CRA_MCP_ENABLED CRA_SHARING_ENDPOINT
mkdir -p build/qa
if [ "$#" = 0 ]; then
    set -- local-first-run arc-parity-actions arc-file-menu arc-tabs-menu arc-theme-data split-add-open-tab command-bar-arc-type arc-menus-appearance peek-opening-page little-window-address auto-archive-toast easel-untitled favorites-shared-one-page boost-editor restored-tab-loads-fresh
fi
status=0
for name; do
    [[ "$name" =~ ^[a-zA-Z0-9-]+$ ]] || exit 2
    # Give every scenario its own test board even if the fixture omits its declaration.
    export CRA_TEST_PASTEBOARD="local.pi.qa.$$.${name}"
    if [[ "$name" == pi-copy-* ]] && ! grep -Eq '^env CRA_TEST_PASTEBOARD=local[.]pi[.]synthetic[.][a-z-]+$' "Tests/Scenarios/$name.scenario"; then
        echo "Missing isolated clipboard for $name. Nothing launched." >&2
        exit 2
    fi
    data="$(mktemp -d "$PWD/build/qa/$name.XXXXXX")"
    mkdir -p "$data/home/Library/Logs/DiagnosticReports"
    if env HOME="$data/home" CFFIXED_USER_HOME="$data/home" CRA_APP="$app" CRA_BUDGETS=report scripts/scenario.sh "$name" >"$data/log" 2>&1; then
        if grep -Fq "$name: passed" "$data/log"; then
            echo "PASS $name"
        else
            echo "Review $name"
            tail -8 "$data/log"
            status=1
        fi
    else
        echo "FAIL $name"
        tail -14 "$data/log"
        status=1
    fi
done
exit "$status"
