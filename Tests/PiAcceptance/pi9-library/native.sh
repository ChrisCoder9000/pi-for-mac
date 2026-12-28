#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi9-library.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/" CRA_DATA_DIR="$work/pi" PI_DATA_DIR="$work/pi"
export PI_LIBRARY_WORK="$work"
python3 -IS - "$work" "$here" <<'PY'
from pathlib import Path
import base64, re, sys
work=Path(sys.argv[1])
here=Path(sys.argv[2])
image=Path('Tests/Fixtures/Pages/downloads.html').read_text()
(work/'Source.png').write_bytes(base64.b64decode(re.search('data:image/png;base64,([^"]+)',image).group(1)))
# Compile production menu, history and drag item creation. Record system
# boundaries in place of showing Finder, deleting files, or initiating a drag.
menu=Path('Sources/Cra/UI/Sidebar/DownloadRowMenu.swift').read_text()
menu=menu.replace('NSWorkspace.shared.', 'RecordingWorkspace.shared.')
service=Path('Sources/Cra/Services/DownloadHistory.swift').read_text()
assert service.count('NSWorkspace.shared.recycle(')==1
service=service.replace('NSWorkspace.shared.recycle(', 'RecordingWorkspace.shared.recycle(')
(work/'History.swift').write_text(service)
items=Path('Sources/Cra/UI/Sidebar/List/SpaceColumnView.swift').read_text()
a=items.index('@MainActor\nenum MenuItems {')
b=items.index('    @discardableResult\n    static func add(_ menu: NSMenu, space:',a)
menu+='\n'+items[a:b]+'}\n'
tray=Path('Sources/Cra/UI/Sidebar/DownloadsTray.swift').read_text()
a=tray.index('    override func mouseDragged(with event: NSEvent) {')
b=tray.index('    override func mouseUp(',a)
drag=tray[a:b].replace('override func','func')
assert drag.count('beginDraggingSession(with: [item], event: event, source: self)')==1
drag=drag.replace('beginDraggingSession(with: [item], event: event, source: self)','captured = item')
(work/'Menu.swift').write_text(menu)
page=Path('Sources/Cra/UI/Sidebar/LibraryView.swift').read_text()
a=page.index('            let all = DownloadHistory.shared.library(query:')
b=page.index('            for (label, entries) in Self.grouped(shown',a)
(work/'Library.swift').write_text((here/'Checks.in').read_text().replace('/* DRAG */',drag).replace('/* FILTER */',page[a:b]))
driver=Path('scripts/test-tidy-downloads.sh').read_text()
a=driver.index('source scripts/harness-cracore.sh')
b=driver.index('[ -z "${CRA_TEST_KEEP',a)
driver='set -euo pipefail\nTEST_DIR="$PI_LIBRARY_WORK"\n'+driver[a:b]
driver=driver.replace('Sources/Cra/Services/DownloadHistory.swift','"$TEST_DIR/History.swift"').replace('Tests/TidyDownloadsServiceTests.swift','Sources/Cra/Services/FileCopy.swift "$TEST_DIR/Menu.swift" "$TEST_DIR/Library.swift"')
assert 'TidyDownloadsServiceTests' not in driver
(work/'build.sh').write_text(driver)
PY
bash "$work/build.sh"
"$work/tidy-downloads-tests"
