#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-permissions.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Tests/PiConsentTests.swift -o "$tmp/t"
"$tmp/t"
