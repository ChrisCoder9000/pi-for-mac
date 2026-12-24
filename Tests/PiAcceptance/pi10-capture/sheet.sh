#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi10-capture
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-capture-sheet.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
export CRA_TEST_PASTEBOARD=local.pi.synthetic.pi-ten-sheet CRA_TEST_DOWNLOADS_DIR="$tmp/downloads"
mkdir -p "$CRA_TEST_DOWNLOADS_DIR"
source scripts/harness-cracore.sh
{
    echo 'import AppKit'
    echo 'import CraCore'
    sed -n '/^\/\/\/ A local save sheet/,/^}/p' "${PI_TEST_CAPTURE_SOURCE:-Sources/Cra/UI/Windows}/PageCommands.swift"
    cat "$fixture/Checks.in"
} > "$tmp/main.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/main.swift" -o "$tmp/t"
"$tmp/t"
