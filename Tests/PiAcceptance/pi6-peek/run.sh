#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
cd "$d/../../.."
mkdir -p build
t="$(mktemp -d "$PWD/build/edge.XXXXXX")"
trap 'rm -rf "$t"' EXIT
export HOME="$t" TMPDIR="$t" CFFIXED_USER_HOME="$t" CRA_DATA_DIR="$t" PI_DATA_DIR="$t"
source scripts/harness-cracore.sh
# Copy the actual detached panel, button and in-window host classes. The
# remainder of the files contains the engine's full window controller.
python3 -I -S - "$t" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Windows')
panel=(ui/'PeekChrome.swift').read_text()
host=(ui/'PeekInWindowHost.swift').read_text()
part=panel[panel.index('@MainActor\nfinal class PeekControlsPanel'):panel.index('/// The link or click the Peek grew out of')]
part+=host[host.index('final class PeekInWindowHost:'):host.index('/// The child windows a Peek drawn')]
(Path(sys.argv[1])/'Production.swift').write_text('import AppKit\nimport CraCore\n'+part)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$d/Check.swift" "$t/Production.swift" -o "$t/check"
# --observe also reports measurements on earlier builds that cropped the controls.
"$t/check" "$@"
