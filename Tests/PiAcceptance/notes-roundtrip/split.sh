#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
repo="$(cd ../../.. && pwd)"
tmp="$(mktemp -d "$PWD/check-XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CLANG_MODULE_CACHE_PATH="$tmp/clang-cache"
mkdir -p "$tmp/data"
/usr/bin/python3 -I -S - "$repo/Sources/Cra" "$tmp" <<'PY'
from pathlib import Path
import sys
src,d = map(Path,sys.argv[1:])
notes = (src/'UI/Notes/PiNotes.swift').read_text()
commands=notes[notes.index('    private static func context()'):notes.index('    fileprivate static func content(')]
switch=(src/'App/AppDelegate.swift').read_text()
dispatch='\n'.join(line for line in switch.splitlines() if 'case "piNewNote' in line)
assert dispatch.count('PiNotes.') == 2
(d/'Dispatch.swift').write_text('''import Foundation
enum PiNotes {
    static weak var application: AppDelegate?
    static func send(_ id:String) {
        switch id {
''' + dispatch + '''
        default: fatalError()
        }
    }
    static func reopen(_ note:PiNote) { open(note.url,title:note.title) }
''' + commands + '\n}')
PY
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$tmp/swift-cache" \
    "$repo/Sources/Cra/UI/Notes/PiNoteStore.swift" "$tmp/Dispatch.swift" Split.swift -o "$tmp/probe"
"$tmp/probe" create
"$tmp/probe" reopen
