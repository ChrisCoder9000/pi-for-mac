#!/bin/bash
# macOS, offline. No browser process, screen capture, input posting or real profile.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi-visual-metrics.XXXXXX")
trap 'rm -rf "$work"' EXIT
source scripts/harness-cracore.sh
# Pull the original lightweight declarations out of views that normally depend
# on browser engines. An upstream rename must fail rather than use a fallback.
python3 -B - "$work/Metrics.swift" <<'PY'
from pathlib import Path
import re, sys
ui = Path('Sources/Cra/UI')
theme = (ui/'Theme.swift').read_text()
rows = (ui/'Sidebar/List/SidebarRowViews.swift').read_text()
bar = (ui/'Sidebar/List/SidebarView.swift').read_text()
def declaration(s, name):
    start = s.index("enum " + name + " {")
    return s[start:s.index("\n}", start)+2] + "\n"
metrics = "import AppKit\n" + declaration(theme,'SidebarDensitySetting') + declaration(theme,'CraMetrics') + declaration(rows,'SplitRowMetrics')
if not re.search(r'private static let closeSize: CGFloat = 24\b',rows):
    raise SystemExit('U05 review tab close target')
if 'SidebarHeaderLayout.navButtons(width: Double(w), floating: floatingSidebarPanel != nil)' not in bar:
    raise SystemExit('U04 review docked versus floating controls')
if 'layer?.cornerRadius = 6' not in bar or 'pressFill.place(in: bounds, corner: 6)' not in bar:
    raise SystemExit('U04 review header and dock radii')
pager = (ui/'Sidebar/List/SpacePagerView.swift').read_text()
spring = pager.index('    static func settleSpring(')
metrics += 'enum TestPager {\n' + pager[spring:pager.index('\n    }',spring)+6] + '\n}\n'
floating = (ui/'Windows/FloatingSidebar.swift').read_text()
metrics += 'enum TestFloating {\n' + '\n'.join(line for line in floating.splitlines()
         if line.strip().startswith(('static let hideDuration:', 'static let hideCurve:'))) + '\n}\n'
# Exercise actual navigation and early completion branches with in-memory collaborators.
place = pager.index('    private func placeStrip(')
metrics += 'extension SamplePager {\n' + pager[place:pager.index('\n    }',place)+6].replace('private func placeStrip','func placeStrip') + '\n}\n'
start = floating.index('    private func slide(shown:')
end = floating.index('        let animation: CABasicAnimation',start)
metrics += 'extension SamplePanel {\n' + floating[start:end].replace('private func slide(', 'func slide(')
metrics += '        _ = from\n        animated = true\n    }\n}\n'
if 'let animated = requested && !ReduceMotion.sidebar' not in floating:
    raise SystemExit('R09 review floating sidebar immediate hide cleanup')
shell = (ui/'ShellView.swift').read_text()
window = (ui/'Windows/CraWindow.swift').read_text()
slide = shell[shell.index('func animateSidebar('):shell.index('private struct SidebarSlide {')]
for token in ['PiSidebarSlide.referenceDuration', 'ReduceMotion.sidebar ? 0 : proposedDuration',
              'PiSidebarSlide.curve(revealing: revealing)', 'revealing: revealing)', 'PiSidebarSlide(started:', 'guard duration > 0']:
    if token not in slide:
        raise SystemExit('R09 review sidebar timing and reduced motion integration in ShellView.swift')
lights = window[window.index('private func updateTrafficLights('):]
for token in ['!ReduceMotion.sidebar','PiSidebarSlide.referenceDuration','PiSidebarSlide.curve(revealing: !hide)']:
    if token not in lights:
        raise SystemExit('R09 review title controls and reduced motion in CraWindow.swift')
Path(sys.argv[1]).write_text(metrics)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/UI/{LayerCorners,ReduceMotion,PiSidebarSlide}.swift \
    Sources/Cra/UI/Sidebar/{SidebarHoverFade,SidebarPressFill,List/PiSidebarClick}.swift \
    "$work/Metrics.swift" Tests/PiVisualMetricsTests.swift -o "$work/check"
(
    export HOME="$work" CFFIXED_USER_HOME="$work" CRA_DATA_DIR="$work" PI_DATA_DIR="$work"
    unset CRA_TEST_REDUCE
    "$work/check"
)
# Independently verify preference persistence, override precedence and isolation.
scripts/test-pi-motion.sh
