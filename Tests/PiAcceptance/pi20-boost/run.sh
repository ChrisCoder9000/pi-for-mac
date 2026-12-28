#!/bin/bash
# Render the real SwiftUI editor and AppKit code controls in a hidden panel.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi20-boost
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-boost-render.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
out="$(mktemp -d "${PI_TEST_ROOT:-$PWD/build}/pi-boost-panels.XXXXXX")"
mkdir -p "$tmp/home/data" "$out/light" "$out/dark"
python3 -I -S "$fixture/assemble.py" "$tmp/Render.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/Render.swift" -o "$tmp/render"
xcrun swiftc Tests/PiAcceptance/pi18-boost/Compare.swift -o "$tmp/compare"
xcrun swiftc "$fixture/Advanced.swift" -o "$tmp/advanced"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" CRA_DATA_DIR="$tmp/home/data" PI_DATA_DIR="$tmp/home/data"
"$tmp/render" "$out" | tee "$out/render.log"
grep -Eq 'boost fonts: worst dx=-?0\.[0-9] dy=-?0\.[0-9]' "$out/render.log"
for mode in light dark; do
    echo "$mode"
    "$tmp/compare" "$out/$mode"
    "$tmp/advanced" "$out/$mode/advanced.png"
done
echo "Offscreen Boost panels in $out"
