#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p "${PI_TEST_ROOT:-$PWD/build}"
testRoot="$(cd "${PI_TEST_ROOT:-$PWD/build}" && pwd -P)"
run="$(mktemp -d "$testRoot/pi11-native.XXXXXXXX")"
trap 'rm -rf "$run"' EXIT
mkdir -p "$run/home"
# Only declarations for standard Edit items and Pi's plain-paste bridge
# are included. No app state or real event target is used.
python3 -I - "$here/../pi9-edit/Native.in" "$run/main.swift" <<'PY'
from pathlib import Path
import sys
src = Path("Sources/Cra/App/AppDelegate.swift").read_text()
builder = src[src.index("    private func std(_ title:"):src.index("    /// Cra ▸ Services, AppKit")]
commands = [line for line in src.splitlines() if 'edit.addItem(std(L10n.tr(' in line and any('"' + title + '"' in line for title in ["Cut", "Copy", "Paste", "Paste and Match Style", "Undo", "Redo"])]
assert len(commands) == 6
replace = src[src.index('        let replace = std("Find and Replace…",'):src.index('        for id in ["findNext", "findPrevious"')]
paste = src[src.index('    private static let chromiumPasteAndMatchStyle'):src.index('    /// For cra://debug?pasteMatchStyle=')]
assert paste.count('NSApp.keyWindow') == 1
paste = paste.replace("NSApp.keyWindow","testWindow")
swift = Path('Sources/Cra/App/PiEditMenu.swift').read_text() + "\n" + Path(sys.argv[1]).read_text().replace("// MENU", "\n".join(commands)).replace("// FIND",replace)
swift = swift.replace("// BUILDER",builder).replace("// BRIDGE",paste)
swift = swift.replace('let edit = NSMenu(title:', 'let edit = PiEditMenu(title:').replace('if !previousControl && ignoring == key.uppercased()', 'if !previousControl')
swift = swift.replace('ignoring:"V"','ignoring:"v"').replace('ignoring:"Z"','ignoring:"z"')
for token in ["NSPasteboard.general", "NSApp.keyWindow", ".activate(", ".orderFront(", ".makeKey(", ".post("]:
    assert token not in swift, token
Path(sys.argv[2]).write_text(swift)
PY
xcrun swiftc -swift-version 5 "$run/main.swift" -o "$run/Probe"
HOME="$run/home" CFFIXED_USER_HOME="$run/home" TMPDIR="$run/" "$run/Probe"
