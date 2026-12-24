#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-ai-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp"
cat Tests/PiAcceptance/pi8-ai/Browser.in > "$tmp/Browser.swift"
sed '/^import CraEngine$/d' Sources/Cra/UI/Settings/PiAIOrigin.swift >> "$tmp/Browser.swift"
xcrun swiftc -swift-version 5 -parse-as-library Sources/Cra/Services/PiAIProvider.swift Sources/Cra/UI/Settings/PiAI.swift "$tmp/Browser.swift" Tests/PiAIProviderTests.swift -o "$tmp/tests"
"$tmp/tests"
