#!/bin/bash
# These tests use macOS full screen, keyboard focus and the real pointer.
# Run on an idle Mac. The event driver checks the target PID before clicking.
set -euo pipefail
cd "$(dirname "$0")/../../.."
suite="$PWD/Tests/PiAcceptance/pi16-windows"
export CRA_APP="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
test "$(plutil -extract CFBundleExecutable raw "$CRA_APP/Contents/Info.plist")" = Pi
test -x "$CRA_APP/Contents/MacOS/Pi"
if ! codesign -dv "$CRA_APP" 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null; then
    echo "Use an ad hoc local Pi build for these checks." >&2
    exit 2
fi
unset PI_DATA_DIR CRA_DATA_DIR CRA_ARC_DIR CRA_DIA_DIR CRA_FLAGS CRA_TEST_INPUT_WINDOW CRA_MCP_ENABLED CRA_SHARING_ENDPOINT CRA_SCENARIO_DATA CRA_TEST_ACTIVATE CRA_SNAPSHOT_RECORD
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
run="$(mktemp -d "$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd)/pi16-windows.XXXXXXXX")"
echo "Window checks in $run"
mkdir -p "$run/Tests/Scenarios"
cp -R scripts "$run/"
cp -R Tests/Fixtures "$run/Tests/"
if [[ "$#" -eq 0 ]]; then
    set -- tab-elsewhere-click-brings-page fullscreen-hidden-sidebar fullscreen-window-chrome pi-frame-return pi-frame-edit pi-frame-drag page-dialog-leave-site window-fullscreen-escape
fi
status=0
for name; do
    case "$name" in
        tab-elsewhere-click-brings-page|fullscreen-hidden-sidebar|fullscreen-window-chrome|page-dialog-leave-site|window-fullscreen-escape|fullscreen-edge-after-green-button|window-fullscreen-exit-rebound|pi-frame-return|pi-frame-edit|pi-frame-drag) ;;
        *) echo "Unsupported window test" >&2; exit 2 ;;
    esac
    # Keep the isolated browser test backend, including for foreground cases.
    # An explicit activation gives the test window keyboard focus.
    python3 -IS "$suite/prepare.py" "$name" >"$run/Tests/Scenarios/$name.scenario"
    home="$run/home-$name"
    mkdir -p "$home/Library/Logs/DiagnosticReports"
    if (cd "$run"; HOME="$home" CFFIXED_USER_HOME="$home" CRA_BUDGETS=report CRA_SCENARIO_SCREEN=1 \
        CRA_TEST_PASTEBOARD="local.pi.synthetic.$$.window" bash scripts/scenario.sh "$name") > "$run/$name.log" 2>&1 &&
        grep -Fq "$name: passed" "$run/$name.log"; then
        echo "PASS $name"
    else
        echo "FAIL $name"
        tail -10 "$run/$name.log" |cut -c1-180
        status=1
    fi
done
exit "$status"
