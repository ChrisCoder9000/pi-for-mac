#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/zap-review.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" PI_DATA_DIR="$tmp/data" CRA_DATA_DIR="$tmp/data"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Tests/PiAcceptance/pi6-boost/Zap.swift -o "$tmp/helper"
node Tests/PiAcceptance/pi6-boost/zap.js "$tmp"
