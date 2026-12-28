#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi11-cards.XXXXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
python3 -I - "$here" "$TEST_DIR" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI/Sidebar/SpacesManagerView.swift').read_text()
store=Path('Sources/Cra/Services/SidebarStore.swift').read_text()
result=(Path(sys.argv[1])/'Cards.in').read_text()
for key,text,begin,end in [
 ('HANDLE',ui,'    override var mouseDownCanMoveWindow: Bool { false }','\n}'),
 ('RENAME',ui,'    private func target(of event: NSEvent)', '    /// For `cra://debug?spacesCard='),
 ('MOVE',store,'    func moveSpace(_ id: UUID, to index:', '    /// Two windows can'),
 ('METRICS',ui,'    static let card: CGFloat','    /// The Library'),
 ('DROP',ui,'        if let preview, let to = preview.firstIndex(of: id)', '        return true'),
]:
 start=text.index(begin, text.index('private final class SpaceMoveHandle') if key=='HANDLE' else 0)
 result=result.replace('/* '+key+' */',text[start:text.index(end,start)])
(Path(sys.argv[2])/'Cards.swift').write_text(result)
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$TEST_DIR/Cards.swift" -o "$TEST_DIR/Cards"
HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" TMPDIR="$TEST_DIR/" "$TEST_DIR/Cards"
