#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/side-motion.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" TMPDIR="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp" CRA_TEST_REDUCE=off
source scripts/harness-cracore.sh
# Copy the production label, trailing controls and press handlers. The small test hosts
# supply fixed row state instead of constructing a browser or touching the system pointer.
python3 -I -S - "$tmp" <<'PYTHON'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI')
src=(ui/'Sidebar/List/SidebarRowViews.swift').read_text()
theme=(ui/'Theme.swift').read_text()
row=src[src.index('final class TabRowView:'):]
geometry=row[row.index('        let h = bounds.height',row.index('    override func layout() {')):]
geometry=geometry[:geometry.index('        if let f = renameField {')]
assert 'titleLabel.frame = arcTitleFrame(' in geometry
for prefix in ['        favicon.placeClassicMark()', '        if let glow = agentGlow','        if let tint = agentTint']:
    geometry='\n'.join(line for line in geometry.splitlines() if not line.startswith(prefix))
arc=src[src.index('    func arcTitleFrame('):]
arc=arc[:arc.index('\n    }')+6]
labels=src[src.index('enum SidebarText {'):src.index('extension NSView {',src.index('enum SidebarText {'))]
press=src[src.index('    private func setPressed(_ on: Bool, animated: Bool = true) {',src.index('final class SidebarGlyphButton')):]
press=press[:press.index('\n    }')+6]
metrics='\n'.join(line for line in theme.splitlines() if line.startswith(('    static let favicon:','    static let rowLeading:','    static let indent:')))
generated=Path('Tests/PiAcceptance/pi6-motion/Motion.in').read_text()
for tag,value in [('LABELS',labels),('METRICS',metrics),('GEOMETRY',geometry),('ARC',arc),('PRESS',press)]:
    generated=generated.replace('// '+tag,value)
(Path(sys.argv[1])/'Motion.swift').write_text(generated)
PYTHON
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/UI/ReduceMotion.swift Sources/Cra/UI/Sidebar/{SidebarHoverFade,SidebarPressFill,List/SidebarLabel}.swift \
    "$tmp/Motion.swift" -o "$tmp/review"
"$tmp/review" "${PI_MOTION_TRACE:-$PWD/build/pi-side-motion.csv}"
