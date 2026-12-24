#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi9-router.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/"
# Extract the exact value type used in the production service. This test
# exercises identifier ownership without running Chromium or touching any profile.
python3 -IS - "$work/main.swift" "$here/Checks.in" <<'PY'
from pathlib import Path
import sys
src=Path('Sources/Cra/Services/DownloadHistory.swift').read_text()
a=src.index('struct PiTransferIndex {')
b=src.index('\n}',a)+2
Path(sys.argv[1]).write_text(src[a:b]+'\n'+Path(sys.argv[2]).read_text())
PY
swiftc -swift-version 5 "$work/main.swift" -o "$work/check"
"$work/check"
