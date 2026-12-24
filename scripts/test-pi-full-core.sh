#!/bin/bash
# Keep defaults, app storage and the browser fixture separate from real profiles.
set -euo pipefail
cd "$(dirname "$0")"/..
mkdir -p build/pi-qa
home=$(mktemp -d "$PWD/build/pi-qa/core.XXXXXXXX")
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_ARC_DIR="$PWD/Tests/Fixtures/Arc"
swift test --package-path Packages/CraCore --scratch-path "$PWD/build/pi-core-qa" --jobs 4
