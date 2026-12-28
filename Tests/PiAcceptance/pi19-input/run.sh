#!/bin/bash
# Exercise the real event branches with local Swift value types. No browser, AppKit windows,
# user preferences, posted events, monitors or hardware feedback.
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi19-input
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-input.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
source scripts/harness-cracore.sh
python3 -I -S - "$fixture/Checks.in" "$tmp/Checks.swift" <<'PY'
from pathlib import Path
import sys
ui = Path("Sources/Cra/UI")
peek = (ui / "Windows/LittleWindowController+Peek.swift").read_text()
shade = (ui / "Windows/PeekDimPanel.swift").read_text()
sidebar = (ui / "Sidebar/List/SpaceListView.swift").read_text()
library = (ui / "Windows/MainWindowController+Library.swift").read_text()
monitor = library[library.index("    func installSwipeMonitor()"):library.index("    /// Two fingers touched over the sidebar")]
handler = peek[peek.index("    private func peekScrolled("):peek.index("    /// The card's picture where the fingers")]
scroll, = [line for line in shade.splitlines() if "override func scrollWheel(" in line]
routes = sidebar[sidebar.index("final class SidebarListScrollView:"):sidebar.index("/// Arc 1.171's list scroller")]
fixture = Path(sys.argv[1]).read_text()
for tag, source in [("PEEK", handler), ("SHADE", scroll), ("LIST", routes), ("MONITOR", monitor)]:
    marker = "// " + tag
    assert fixture.count(marker) == 1 and source.strip()
    fixture = fixture.replace(marker, source)
Path(sys.argv[2]).write_text(fixture)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/Checks.swift" -o "$tmp/checks"
HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp" "$tmp/checks"
