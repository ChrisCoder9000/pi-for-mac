#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi19-arc
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-rail.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    "$fixture/Timeline.swift" -o "$tmp/timing"
"$tmp/timing" | python3 -I -S "$fixture/compare.py" "${1:-/Applications/Arc.app}"
