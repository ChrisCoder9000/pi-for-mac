#!/bin/bash
# Run the production save and quote callbacks with controllable engine replies.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/pi-pages.XXXXXX")
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" PI_DATA_DIR="$work/pi" CRA_DATA_DIR="$work/pi"
export CRA_SWIFTC_JOBS="${CRA_SWIFTC_JOBS:-3}"
mkdir -p "$PI_DATA_DIR"
source scripts/harness-cracore.sh
python3 -IS - "$work/Commands.swift" <<'PY'
from pathlib import Path
import sys
s = Path("Sources/Cra/UI/Windows/PageCommands.swift").read_text()
protocol = s[s.index("@MainActor\nprotocol PageCommandHost"):s.index("/// Share…")]
actions = s[s.index("    // A reply belongs"):s.index("    /// Capture the entire document")]
Path(sys.argv[1]).write_text("import AppKit\n" + protocol + "@MainActor enum PageCommands {\n" + actions + "}\n")
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$work/Commands.swift" \
    Tests/PiAcceptance/pi17-pages/Checks.swift -o "$work/check"
"$work/check" "$PI_DATA_DIR"
