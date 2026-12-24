#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
repo="$(cd ../../.. && pwd)"
tmp="$(mktemp -d "$PWD/check-XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CLANG_MODULE_CACHE_PATH="$tmp/clang-cache"
mkdir -p "$tmp/data"
/usr/bin/python3 -I -S - "$repo/Sources/Cra/UI/Notes" "$tmp" <<'PY'
from pathlib import Path
import sys
src,d = map(Path,sys.argv[1:])
notes = (src/'PiNotes.swift').read_text()
editor = (src/'PiNoteEditor.swift').read_text()
visit = notes[notes.index('        editor.visit = '):notes.index('        return editor')]
events = editor[editor.index('    @objc private func undoEdit'):editor.index('    func controlTextDidChange')]
flush = editor[editor.index('    @objc func flush()'):editor.index('    @objc private func export()')]
(d/'Editor.swift').write_text('''import Foundation
extension Editor {
    func connect(_ app: AppDelegate, profile: UUID?) {
        let editor = self
''' + visit + '''    }
''' + events + flush + '''
    func undo() { undoEdit() }
    func redo() { redoEdit() }
    func apply(_ index: Int) { format(NSButton(tag:index)) }
}
''')
PY
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$tmp/swift-cache" \
    "$repo/Sources/Cra/UI/Notes/PiNoteStore.swift" "$repo/Sources/Cra/UI/Notes/PiNoteMarkdown.swift" \
    "$tmp/Editor.swift" Memory.swift Probe.swift -o "$tmp/probe"
"$tmp/probe" create
"$tmp/probe" reopen
