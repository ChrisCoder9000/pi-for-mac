#!/bin/bash
# Exercise production diagnostics collection and command dispatch with no AppKit
# process, Chromium instance, file-backed data, pasteboard or real task list.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-collector.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
python3 -I -S - "$tmp/Routes.swift" <<'PY'
from pathlib import Path
import sys

root = Path("Sources/Cra")

def method(path, declaration):
    source = (root / path).read_text()
    start = source.index("    " + declaration)
    return source[start:source.index("\n    }", start) + len("\n    }")]

collector = method("Services/Diagnostics.swift", "private static func collectPages(")
probe = (root / "Services/PageProbe.swift").read_text()
probe = probe[probe.index("    private static let script"):probe.index("    /// Where Cra put")]
log = (root / "Services/CraLog.swift").read_text()
hosts = log[log.index("    static func host("):log.rindex("\n}")]
tasks = method("App/AppDelegate.swift", "private func openTaskManager()")
Path(sys.argv[1]).write_text("""
import Foundation
extension Diagnostics {
""" + collector.replace("private static func collectPages", "static func collectPages") + """
}
extension PageProbe {
""" + probe + """
}
extension CraLog {
""" + hosts + """
}
extension TaskRoute {
""" + tasks.replace("private func openTaskManager", "func openTaskManager") + """
}
""")
PY
cp Tests/PiAcceptance/pi19-diagnostics/Checks.in "$tmp/Checks.swift"
core=Packages/CraCore/Sources/CraCore
xcrun swiftc -j 2 -swift-version 5 -parse-as-library \
  "$core"/{ChromeCommandPages,DiagnosticsRedaction,Perf/SiteNames}.swift \
  "$tmp"/*.swift -o "$tmp/collector"
mkdir -p "$tmp/home"
HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" TMPDIR="$tmp/" \
  /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$tmp/collector"
