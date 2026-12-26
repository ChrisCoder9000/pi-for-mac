#!/bin/bash
# Compile the production ZIP writer, disclosure view, summary and App Info
# against a disposable store and fabricated extension / display / runtime data.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi17-diagnostics
source scripts/harness-cracore.sh
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-diagnostics.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -I -S "$fixture/prepare.py" "$tmp"
cp "$fixture/Checks.in" "$tmp/Checks.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Sources/Cra/Perf/PerfFiles.swift "$tmp/"*.swift -o "$tmp/review"
nm -u "$tmp/review" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
mkdir -p "$tmp/home/Library/Logs/DiagnosticReports" "$tmp/staging"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" CRA_DATA_DIR="$tmp/home" PI_DATA_DIR="$tmp/home" TMPDIR="$tmp/staging/"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$tmp/review"
python3 -I -S "$fixture/audit.py" "$HOME"
