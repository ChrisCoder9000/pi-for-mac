#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi17-menu
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-menu.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -I -S "$fixture/read.py" "$tmp"
cp "$fixture/Checks.in" "$tmp/Checks.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Perf/Perf.swift Sources/Cra/App/{KeyBindings,PiClassicEditing}.swift \
    Sources/Cra/Services/{KeyboardLayoutCharacters,Persistence,CraLog}.swift "$tmp/"*.swift -o "$tmp/check"
mkdir -p "$tmp/home/data"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" PI_DATA_DIR="$tmp/home/data" CRA_DATA_DIR="$tmp/home/data"
"$tmp/check" "$tmp/cases.json"
