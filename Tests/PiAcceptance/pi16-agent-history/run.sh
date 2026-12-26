#!/bin/bash
# Compile the production history tool with a dictionary in place of its app.
# No agent listener, browser session, network connection or stored credentials.
set -euo pipefail
cd "$(dirname "$0")/../../.."
suite=Tests/PiAcceptance/pi16-agent-history
services=Sources/Cra/Services
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-history.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home"
source scripts/harness-cracore.sh
{
    echo 'import Foundation'
    sed -n '/^private enum AgentHistoryScope {/,/^}$/p' "$services/MCPServer.swift"
    echo 'private enum MCPCDP {'
    sed -n '/^    static func content(_ value: Any)/,/^    }$/p' "$services/MCPPage.swift"
    echo '}'
    echo 'private extension Session {'
    sed -n '/^    private func historySearch(/,/^    }$/p' "$services/MCPServer.swift"
    echo '}'
    cat "$suite/Checks.in"
} > "$tmp/History.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/History.swift" -o "$tmp/probe"
"$tmp/probe"
