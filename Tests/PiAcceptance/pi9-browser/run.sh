#!/bin/bash
# B10, overlapping equal IDs in isolated profiles. No foreground events.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
sourceRoot="$PWD"
export CRA_APP="$(cd "${CRA_APP:-$sourceRoot/build/Pi.app}" && pwd -P)"
test "$(plutil -extract CFBundleIdentifier raw "$CRA_APP/Contents/Info.plist")" = local.pi.desktop
plutil -extract CFBundleShortVersionString raw "$CRA_APP/Contents/Info.plist"
mkdir -p build
# Reuse the production scenarios' existing test-only HTTP server and storage copy.
work="$(mktemp -d "${PI_BROWSER_ROOT:-$sourceRoot/build}/pi8-browser.XXXXXX")"
echo "B10 results in $work"
mkdir -p "$work/Tests/Scenarios" "$work/temp" "$work/home"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
cp -R scripts test-local.sh "$work/"
cp -R Tests/Fixtures "$work/Tests/"
python3 -IS "$suite/../pi8-browser/fixture.py" "$work"
python3 -IS "$suite/fixture.py" "$work"
cd "$work"
if [[ $# = 0 ]]; then set -- overlap overlap-reverse overlap-cancel manager manager-reverse; fi
for suffix in "$@"; do
    case "$suffix" in overlap|overlap-reverse|overlap-cancel|manager|manager-reverse);; *) exit 2;; esac
    name="pi9-transfer-$suffix"
    bash test-local.sh "$name" | tee "case-$suffix.log"
done
python3 -IS "$suite/verify.py" "$work" "$@"
