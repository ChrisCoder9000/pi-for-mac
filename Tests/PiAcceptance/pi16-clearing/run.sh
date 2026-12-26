#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
dir=Tests/PiAcceptance/pi16-clearing
tmp="$(mktemp -d /tmp/pi-clear.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$dir/Checks.swift" -o "$tmp/check"
"$tmp/check"
if [[ "${1:-}" = --core-only ]]; then exit 0; fi
for profile in Default Work; do
    python3 -IS "$dir/profile.py" --target "$profile"
done
