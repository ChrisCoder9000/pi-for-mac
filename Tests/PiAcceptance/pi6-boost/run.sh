#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/boost-review.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export PLAYWRIGHT_BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/Library/Caches/ms-playwright}"
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" PI_DATA_DIR="$tmp/data" CRA_DATA_DIR="$tmp/data"
mkdir -p "$CRA_DATA_DIR"
source scripts/harness-cracore.sh
/usr/bin/python3 -I -S - "$tmp" <<'PYTHON'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Boosts/BoostEditor.swift').read_text()
methods=ui[ui.index("    @ViewBuilder private var code:"):ui.index("    private var liveCode:")].replace('NSAlert()', 'InterceptedAlert()')
probe=Path('Tests/PiAcceptance/pi6-boost/Panel.in').read_text().replace('    // METHODS',methods)
(Path(sys.argv[1])/'Panel.swift').write_text(probe)
PYTHON
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/Persistence.swift Sources/Cra/Perf/Perf.swift Sources/Cra/Services/CraLog.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift Sources/Cra/Services/PiDocumentArchive.swift \
    Sources/Cra/Services/PiImportCounts.swift Sources/Cra/Services/PiDocumentReader.swift Sources/Cra/Services/BoostStore.swift \
    "$tmp/Panel.swift" Tests/PiAcceptance/pi6-boost/Checks.swift -o "$tmp/review"
for stage in create check approve reload remove panel; do
    "$tmp/review" "$stage"
done
if [[ -n "${PI_PLAYWRIGHT_CORE:-}" ]]; then
    node Tests/PiAcceptance/pi6-boost/page.js "$tmp/data"
fi
