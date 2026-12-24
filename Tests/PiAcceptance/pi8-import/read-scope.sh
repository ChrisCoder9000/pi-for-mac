#!/bin/bash
# Count Foundation Data reads in a temporary copy of the Pi importers while
# discovering Arc and previewing one Space with optional categories disabled.
# File names are never printed. This is not a trace of SQLite or system calls.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi8-discovery.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
export HOME="$TEST_DIR/home" CFFIXED_USER_HOME="$TEST_DIR/home" TMPDIR="$TEST_DIR"
export CRA_ARC_DIR="$TEST_DIR/source" CRA_DIA_DIR="$TEST_DIR/no-dia"
export CRA_DATA_DIR="$TEST_DIR/app" PI_DATA_DIR="$TEST_DIR/app"
mkdir -p "$HOME" "$CRA_DATA_DIR" "$TEST_DIR/Import"
cp -R Tests/Fixtures/Arc "$CRA_ARC_DIR"
test ! -L "$CRA_ARC_DIR"
test -z "$(find "$CRA_ARC_DIR" -type l -print -quit)"
source scripts/harness-cracore.sh
python3 -I - "$TEST_DIR" <<'PY'
from pathlib import Path
import sys
tmp=Path(sys.argv[1])
for src in Path('Sources/Cra/Services/Import').glob('*.swift'):
    text=src.read_text()
    if src.name in ['Importers.swift','ExtensionImporter.swift','ChromiumImporter.swift']:
        text=text.replace('Data(contentsOf:', 'PiReadScope.read(contentsOf:')
    (tmp/'Import'/src.name).write_text(text)
body=Path('scripts/test-store.sh').read_text()
body=body[body.index('xcrun swiftc '):body.index('# The slowest tests')]
body=body.replace('Sources/Cra/Services/Import/*.swift','"$TEST_DIR"/Import/*.swift')
body=body.replace('Tests/StoreTests.swift','"$TEST_DIR"/Check.swift')
(tmp/'compile.sh').write_text(body)
PY
cat > "$TEST_DIR/Check.swift" <<'SWIFT'
import AppKit
import CraCore

enum PiReadScope {
    static var reads: [String] = []
    static func read(contentsOf url: URL, options: Data.ReadingOptions = []) throws -> Data {
        guard url.standardizedFileURL.path.hasPrefix(ArcImporter.supportDir.standardizedFileURL.path + "/") else {
            fatalError("Read outside the copied source profile")
        }
        let data = try Data(contentsOf: url, options: options)
        let kinds = ["StorableSidebar.json":"sidebar", "StorableArchiveItems.json":"archive",
                     "StorableCommandBarAdditionalRanking.json":"ranking", "StorableWindows.json":"layout",
                     "company.thebrowser.Browser.plist":"preferences", "StorableLinkRouting.json":"routing",
                     "Preferences":"profile", "Secure Preferences":"profile","Local State":"profileMetadata"]
        reads.append(kinds[url.lastPathComponent] ?? "other")
        return data
    }
    static func report(_ stage: String) {
        let counts = Dictionary(grouping:reads,by:{$0}).mapValues(\.count)
        print(stage,counts.keys.sorted().map { "\($0)=\(counts[$0]!)" }.joined(separator:" "))
    }
}

@main @MainActor private enum Check {
    static func main() throws {
        let original = try ImportSource.arc.plan()
        guard let first = original.spaces.first else { fatalError("Missing selected space") }
        PiReadScope.report("Initial plan")
        PiReadScope.reads = []
        _ = ImportSource.arc.extensions()
        PiReadScope.report("Extension discovery")
        PiReadScope.reads = []
        var choices = PiImportChoices()
        choices.setAll(false)
        choices.pins = true
        var review = PiImportReview()
        review.targets[first.historySource] = .existing("Default")
        let filtered = review.filtered(original, choices: choices, spaces: [0], existing: [])
        precondition(filtered.spaces.count == 1 && filtered.spaces[0].title == first.title)
        precondition(filtered.spaces[0].pinned.count == first.pinned.count && !first.pinned.isEmpty)
        precondition(filtered.settings.isEmpty && filtered.archive.isEmpty && filtered.commandBarPicks.isEmpty)
        precondition(filtered.spaces[0].today.isEmpty && filtered.spaces[0].favorites.isEmpty)
        precondition(!choices.history && !choices.preferences && !choices.ranking)
        precondition(PiReadScope.reads.isEmpty)
        print("PASS one Space with pins only. No new observed reads after discovery. Excluded categories dropped from apply plan.")
    }
}
SWIFT
source "$TEST_DIR/compile.sh"
"$TEST_DIR/store-tests"
