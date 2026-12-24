#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi9-share
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-share-cancel.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" TMPDIR="$tmp/temp"
mkdir -p "$HOME" "$TMPDIR"
node Tests/PiSpaceReaderTests.js
node "$fixture/reader.js"
