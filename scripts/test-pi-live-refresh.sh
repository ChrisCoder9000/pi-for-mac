#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-live-refresh.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
source scripts/harness-cracore.sh
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
python3 -I -S - "$tmp" <<'PY'
from pathlib import Path
import sys
src = Path('Sources/Cra/Services/LiveFolderManager.swift').read_text()
timing = src[src.index("    nonisolated static let refreshInterval:"):src.index("    func start(store:")]
methods = src[src.index("    func stop() {"):src.index("    nonisolated static func needsSignIn")]
(Path(sys.argv[1])/'Timing.swift').write_text('import Foundation\nextension RefreshProbe {\n'+timing+methods+'}\n')
PY
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" \
    Sources/Cra/Services/Scheduler.swift Tests/Support/ManualScheduler.swift \
    Tests/PiLiveRefreshTests.swift "$tmp/Timing.swift" -o "$tmp/probe"
"$tmp/probe"
