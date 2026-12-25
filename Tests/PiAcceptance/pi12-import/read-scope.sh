#!/bin/bash
# Trace attempted Foundation file reads, SQLite snapshot requests and Arc icon
# probes in a temporary build of the importers, including missing files.
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi12-preview.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
export HOME="$TEST_DIR/home" CFFIXED_USER_HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR"
export CRA_ARC_DIR="$TEST_DIR/Arc" CRA_DIA_DIR="$TEST_DIR/no-dia"
export CRA_DATA_DIR="$TEST_DIR/app" PI_DATA_DIR="$TEST_DIR/app"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$TEST_DIR/Import"
test -z "$(find Tests/Fixtures/Arc -type l -print -quit)"
cp -R Tests/Fixtures/Arc "$CRA_ARC_DIR"
source scripts/harness-cracore.sh
python3 -I -S - "$TEST_DIR" <<'PY'
from pathlib import Path
import sys
tmp = Path(sys.argv[1])
for src in Path('Sources/Cra/Services/Import').glob('*.swift'):
    text = src.read_text()
    text = text.replace('Data(contentsOf:', 'PiPreviewTrace.read(contentsOf:')
    text = text.replace('SQLiteSnapshot(copying:', 'PiPreviewTrace.snapshot(copying:')
    if src.name == 'Importers.swift':
        marker = 'static func faviconFile(forItemID id: String, in cache: String = "SidebarItemsFaviconCache") -> String? {'
        assert text.count(marker) == 1
        text = text.replace(marker, marker + '\n        PiPreviewTrace.files.insert(cache)')
    (tmp/'Import'/src.name).write_text(text)
body = Path('scripts/test-store.sh').read_text()
body = body[body.index('xcrun swiftc '):body.index('# The slowest tests')]
body = body.replace('Sources/Cra/Services/Import/*.swift', '"$TEST_DIR"/Import/*.swift')
body = body.replace('Tests/StoreTests.swift', 'Tests/PiAcceptance/pi12-import/Preview.swift')
(tmp/'compile.sh').write_text(body)
PY
source "$TEST_DIR/compile.sh"
"$TEST_DIR/store-tests"
