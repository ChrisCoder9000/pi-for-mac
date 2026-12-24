#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/../../.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi8-portrait.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
python3 -I -S - "$work/Renderer.swift" <<'PY'
from pathlib import Path
import sys
s=Path('Sources/Cra/UI/PortraitCapturePopover.swift').read_text()
model=s[s.index('    struct Source {'):s.index('    private var popover:')]
renderer=s[s.index('@MainActor\nenum PortraitCaptureRenderer'):]
renderer=renderer[:renderer.index('\n}')+2]
preview=s[s.index('        // The preview: the background'):s.index('        // The site’s colour.') if '        // The site’s colour.' in s else s.index("        // The site's colour.")]
Path(sys.argv[1]).write_text('''import AppKit
import CraCore
enum PortraitCaptureView {
'''+model+'}\n'+renderer+'''
@MainActor func drawPreview(_ source:PortraitCaptureView.Source,_ c:PortraitCapture.Choices) {
    typealias L = PortraitCapture.Popover
'''+preview+'}\n')
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$work/Renderer.swift" "$here/Portrait.swift" -o "$work/check"
HOME="$work" CFFIXED_USER_HOME="$work" "$work/check"
