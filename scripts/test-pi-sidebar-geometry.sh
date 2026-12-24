#!/bin/bash
# Replay the real header's layout over offscreen layer-backed test controls.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi-sidebar-geometry.XXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
python3 -I -B - "$work/Frames.swift" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI')
s=(ui/'Sidebar/List/SidebarView.swift').read_text()
theme=(ui/'Theme.swift').read_text()
def declaration(text,name):
    a=text.index(name)
    return text[a:text.index('\n}',a)+2]+'\n'
body='import AppKit\nimport CraCore\n'
body+=declaration(theme,'enum SidebarDensitySetting {')
body+=declaration(theme,'enum CraMetrics {')
body+=declaration(s,'private func roundSidebarButton(').replace('private func','func')
a=s.index('    var sidebarToggleButton: SidebarGlyphButton?')
b=s.index('    /// The ••• menu',a)
body+='extension TestHeader {\n'+s[a:b].replace('override func layout()', 'func layout()').replace('        super.layout()\n','')+'}\n'
pill=s[s.index('final class SidebarURLPill:'):]
body+='extension TestPill {\n'+next(x for x in pill.splitlines() if 'static let arcCorner:' in x)+'\n'
body+=next(x for x in pill.splitlines() if 'var height: CGFloat' in x)+'\n}\n'
for line in ['narrow = (navRow || devNav) && narrowWidth','layer?.cornerRadius = Self.arcCorner','pressFill.place(in: bounds, corner: 6)']:
    if line not in s: raise SystemExit('Recheck header fixture for '+line)
Path(sys.argv[1]).write_text(body)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    "$work/Frames.swift" Tests/PiSidebarGeometryTests.swift -o "$work/check"
export HOME="$work" CFFIXED_USER_HOME="$work" CRA_DATA_DIR="$work" PI_DATA_DIR="$work"
"$work/check"
