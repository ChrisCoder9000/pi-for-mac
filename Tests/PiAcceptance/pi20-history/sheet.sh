#!/bin/bash
# Render the actual history view, including its task, bindings and SQLite reader.
set -euo pipefail
cd "$(dirname "$0")"/../../..
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi20-history
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi20-timeline.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
tmp="$(cd "$tmp" && pwd -P)"
mkdir -p "$tmp/home/Library" "$tmp/profile"
python3 -IBS - "$tmp/Probe.swift" <<'PY'
from pathlib import Path
import sys
ui = Path("Sources/Cra/UI/Windows/ImportedHistory.swift").read_text()
store = Path("Sources/Cra/Services/Import/PiVisitTimeline.swift").read_text()
sqlite = Path("Sources/Cra/Services/Import/CredentialImport.swift").read_text()
# Omit the browser controller and the unused importer, keeping the production
# view and its read, undo and storage paths. Observe the actual SwiftUI state.
ui = ui[ui.index("private struct ImportedHistoryView:"):]
anchor = "var body: some View {"
assert ui.count(anchor) == 1
ui = ui.replace(anchor, anchor + "\n        let _ = Probe.sample($search, $page, records, loading, notice)")
assert ui.count("Text(verbatim: entry.url)") == 1
ui = ui.replace("Text(verbatim: entry.url)", "Text(verbatim: Probe.subtitle(entry.url))")
store = store[store.index("enum PiVisitTimeline {"):]
store = store[:store.index("    /// The immutable approved bytes")] + store[store.index("    static func read("):]
sqlite = sqlite[sqlite.index("    static func bind(", sqlite.index("enum SQLite {")):]
sqlite = "enum SQLite {\n" + sqlite[:sqlite.index("\n}") + 2]
fixture = Path("Tests/PiAcceptance/pi20-history/Sheet.in").read_text()
Path(sys.argv[1]).write_text(fixture + "\n" + sqlite + "\n" + store + "\n" + ui)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/Probe.swift" -o "$tmp/probe"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" PI_DATA_DIR="$tmp/profile" TMPDIR="$tmp/"
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' \
   "$tmp/probe" "${1:-$tmp}" -AppleLanguages "(en)"
