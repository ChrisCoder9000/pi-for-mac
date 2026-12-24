#!/bin/bash
# Loopback traffic, disposable browser state, simulated page keyboard and mouse events.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd)"
cd "$suite/../../.."
sourceRoot="$PWD"
app="${CRA_APP:-$sourceRoot/build/Pi.app}"
export CRA_APP="$(cd "$app" && pwd)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
mkdir -p build
work="$(mktemp -d "${PI_NAV_ROOT:-$sourceRoot/build}/pi8-nav.XXXXXX")"
echo "B01 results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
cp "$suite"/pi-nav-*.scenario "$work/Tests/Scenarios/"
python3 -IS "$suite/fixture.py" "$work"
cd "$work"
run_cases() {
    local suffix
    for suffix in "$@"; do
        if bash test-local.sh "pi-nav-$suffix" > "case-$suffix.log" 2>&1; then
            cat "case-$suffix.log"
        else
            cat "case-$suffix.log"
            return 1
        fi
    done
}
run_cases history keyboard & a=$!
run_cases form retry & b=$!
run_cases stop reload delay & c=$!
failed=0
for job in "$a" "$b" "$c"; do wait "$job" || failed=1; done
test "$failed" = 0
python3 -IS "$suite/verify.py" "$work"
