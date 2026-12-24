#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/../../..
: "${PI_PLAYWRIGHT_CORE:?Point PI_PLAYWRIGHT_CORE to an installed Playwright core package.}"
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
root="$(mktemp -d "${TMPDIR:-/tmp}/pi-ai-selection.XXXXXX")"
trap 'rm -rf "$root"' EXIT
export HOME="$root" CFFIXED_USER_HOME="$root" TMPDIR="$root/"
node Tests/PiAcceptance/pi8-ai/selection.js
