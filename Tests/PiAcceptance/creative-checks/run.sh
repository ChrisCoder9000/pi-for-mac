#!/bin/bash
# Keep the entire fixture, binary, module cache and app data in this directory.
set -euo pipefail
cd "$(dirname "$0")"
repo="$(cd ../../.. && pwd)"
tmp="$(mktemp -d "$PWD/probe-XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data" TMPDIR="$tmp"
export CLANG_MODULE_CACHE_PATH="$tmp/clang-cache"
mkdir -p "$tmp/data"
# A source-only checkout has no module yet. Reuse the standard harness to
# build it once. Compile EaselHistory directly below to check the current undo
# implementation even during an incremental app build.
if ! compgen -G "$repo/build/harness-cracore/live-*/libCraCore.dylib" >/dev/null; then
    (cd "$repo" && source scripts/harness-cracore.sh)
fi
core="$(find "$repo/build/harness-cracore" -name 'live-*' -type d -maxdepth 1 | head -1)"
test -f "$core/libCraCore.dylib"
/usr/bin/python3 -I -S - "$repo" "$tmp" <<'PY'
from pathlib import Path
import sys
src=Path(sys.argv[1])/'Sources/Cra'
tmp=Path(sys.argv[2])
toolbar=(src/'UI/PaneToolbarView.swift').read_text()
menu=toolbar.split("private func addressMenu() -> NSMenu? {",1)[1].split('menu.addItem(.separator())',1)[0]
assert 'shortcut: "capturePage"' in menu
(tmp/'Toolbar.swift').write_text('import Foundation\nextension FakeToolbar { func addressMenu() -> NSMenu? {'+
                                  menu+'return menu } }\n')
install=(src/'Services/BoostInstall.swift').read_text()
assert install.startswith('import AppKit\n')
(tmp/'Install.swift').write_text(install.replace('import AppKit','import Foundation'))
files=(src/'UI/Easel/EaselBrowser.swift').read_text()
files=files[files.index('@MainActor\nenum EaselFiles {'):]
persistence=(src/'Services/Persistence.swift').read_text()
persistence=persistence[persistence.index('let persistenceQueue = '):]
tabs=(src/'UI/Windows/MainWindowController+Tabs.swift').read_text()
capture=tabs[tabs.index('    func captureSource(_ b:'):tabs.index('    /// The capture menu’s choice' if '    /// The capture menu’s choice' in tabs else "    /// The capture menu's choice")]
canvas=(src/'UI/Easel/EaselCanvasView.swift').read_text()
buttons=canvas[canvas.index('    func pressCaptureButton('):canvas.index('    /// Arc\'s "Replace this screenshot',canvas.index('    func pressCaptureButton('))]
assert '.newEasel' in tabs and '.sendToEasel' in tabs
assert 'EaselFiles.create(withPicture: png, source: source)' in tabs and 'EaselFiles.add(picture: png, to: id, source: source)' in tabs
assert 'switch button' in buttons
sheet=canvas[canvas.index('    private func commit(_ name:'):canvas.index('    // MARK: Drawing',canvas.index('    private func commit(_ name:'))]
history=canvas[canvas.index('    func deleteSelected()'):canvas.index('    /// Edit ▸ Select All')]
(tmp/'App.swift').write_text('import AppKit\nimport CryptoKit\nimport Observation\n'+persistence+'\n'+files+'\nextension CaptureController {\n'+capture+'\n}\nextension Sheet {\n'+buttons+sheet+history+'\n'+
    ' func perform(_ name:String,_ block:(inout Easel) -> Void) {commit(name,block)}\n}\n')
PY
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$tmp/swift-cache" \
    -I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core" \
    "$repo/Sources/Cra/App/CraCoreExports.swift" "$repo/Packages/CraCore/Sources/CraCore/EaselHistory.swift" "$repo/Sources/Cra/Services/EaselFolder.swift" \
    "$repo/Sources/Cra/UI/Notes/PiNoteStore.swift" "$repo/Sources/Cra/Services/PiDocumentArchive.swift" \
    "$repo/Sources/Cra/Services/BoostStore.swift" "$tmp/App.swift" "$tmp/Toolbar.swift" "$tmp/Install.swift" GalleryAdapters.swift Support.swift Checks.swift -o "$tmp/probe"
"$tmp/probe" create
"$tmp/probe" reopen
