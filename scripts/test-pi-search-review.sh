#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/..
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-search-review.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp"
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" Sources/Cra/Services/PiSearchReview.swift Tests/PiSearchReviewTests.swift -o "$tmp/t"
"$tmp/t"
