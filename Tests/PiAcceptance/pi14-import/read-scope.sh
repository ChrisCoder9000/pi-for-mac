#!/bin/bash
# Trace attempted reads, including files that are absent, in a temporary copy
# of the production importers. No browser process, credentials or user files.
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi14-preview.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
export HOME="$TEST_DIR/home" CFFIXED_USER_HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR"
export CRA_ARC_DIR="$TEST_DIR/no-arc" CRA_DIA_DIR="$TEST_DIR/Dia"
export CRA_DATA_DIR="$TEST_DIR/app" PI_DATA_DIR="$TEST_DIR/app"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$TEST_DIR/Import" "$CRA_DIA_DIR"
test -z "$(find Tests/Fixtures/Chromium Tests/Fixtures/Arc Tests/Fixtures/Dia -type l -print -quit)"
cp Tests/Fixtures/Dia/Storable*.json "$CRA_DIA_DIR"
for root in "$TEST_DIR/Chromium" "$CRA_DIA_DIR/User Data"; do
    mkdir -p "$root"
    for folder in Default 'Profile 1'; do
        mkdir "$root/$folder"
        cp -R "Tests/Fixtures/Arc/User Data/Default/Extensions" "$root/$folder/"
        cp "Tests/Fixtures/Arc/User Data/Default/Preferences" "$root/$folder/"
        cp -R Tests/Fixtures/Chromium/Default/Sessions "$root/$folder/"
        cp Tests/Fixtures/Chromium/Default/Bookmarks "$root/$folder/Bookmarks"
    done
    echo '{"profile":{"info_cache":{"Default":{"name":"Personal"},"Profile 1":{"name":"Work"}}}}' > "$root/Local State"
    ln -s Default "$root/Profile 9"
done
source scripts/harness-cracore.sh
python3 -I -S - "$TEST_DIR" <<'PY'
from pathlib import Path
import sys
tmp = Path(sys.argv[1])
# Label copies of the shared legacy fixtures for each profile. The additional
# test matrix exercises anonymous, contradictory and unknown owner metadata.
import json
for file in (tmp/'Dia').glob("Storable*.json"):
    content = json.loads(file.read_text())
    content["containers"] = [
        dict(row, profile=profile) for row in content["containers"] for profile in ("Default", "Profile 1")
    ]
    file.write_text(json.dumps(content))
for src in Path('Sources/Cra/Services/Import').glob('*.swift'):
    text = src.read_text().replace('Data(contentsOf:', 'PreviewTrace.read(contentsOf:')
    text = text.replace('SQLiteSnapshot(copying:', 'PreviewTrace.snapshot(copying:')
    (tmp/'Import'/src.name).write_text(text)
body = Path('scripts/test-store.sh').read_text()
body = body[body.index('xcrun swiftc '):body.index('# The slowest tests')]
body = body.replace('Sources/Cra/Services/Import/*.swift', '"$TEST_DIR"/Import/*.swift')
body = body.replace('Tests/StoreTests.swift', '"$TEST_DIR"/Preview.swift')
(tmp/'compile.sh').write_text(body)
PY
{
    cat Tests/PiAcceptance/pi14-import/Preview.swift
    cat Tests/PiAcceptance/pi14-import/LegacyDia.in
    echo
    sed -n '/^private struct ChromiumPreviewPicker: View {/,/^}$/p' Sources/Cra/UI/Onboarding/ImportFlowViews.swift
} > "$TEST_DIR/Preview.swift"
source "$TEST_DIR/compile.sh"
"$TEST_DIR/store-tests"
