#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-quote.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
export CLANG_MODULE_CACHE_PATH="$tmp/clang-cache"
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$tmp/swift-cache" \
    Packages/CraCore/Sources/CraCore/CleanURL.swift \
    Sources/Cra/UI/Windows/PiReviewedShareButton.swift \
    Sources/Cra/UI/Windows/PiQuote.swift Tests/PiQuoteTests.swift -o "$tmp/quotes"
"$tmp/quotes" "$tmp"
