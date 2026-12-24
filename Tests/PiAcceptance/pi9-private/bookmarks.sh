#!/bin/bash
set -euo pipefail
umask 077
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
work="$1"
[[ "$(basename "$work")" == pi9-private.* && -f "$work/Tests/Scenarios/pi9-private-export.scenario" ]]
for stage in open closed restored; do
    test -f "$work/build/scenarios/pi9-private-export/checkpoints/$stage/sidebar.json" || {
        echo "Missing sidebar snapshot for $stage. Finish the browser run first." >&2
        exit 1
    }
done
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
python3 -IS - "$work" <<'PY'
from pathlib import Path
import sys
work=Path(sys.argv[1])
store=Path('Sources/Cra/Services/SidebarStore.swift').read_text()
export=Path('Sources/Cra/Services/SidebarExport.swift').read_text()
code="""import Foundation
import CraCore
struct SidebarStore {
    let spaces: [UUID:Space]
    let spaceOrder: [UUID]
    let items: [UUID:SidebarItem]
"""
code+=store[store.index('    var orderedSpaces:'):].splitlines()[0]+'\n'
code+=store[store.index('    func children(of id: UUID)'):store.index('    /// Count of every tab under a container')]
code+='}\n'+export[export.index('enum SidebarExport {'):export.index('    /// Asks where to save')]
code+=export[export.index('    private static func stamp'):]
code+="""
@main struct Check {
    @MainActor static func main() throws {
        for name in CommandLine.arguments.dropFirst() {
            let path=URL(fileURLWithPath:name)
            let decoder=JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let doc=try decoder.decode(SidebarDocument.self, from:Data(contentsOf:path))
            let store=SidebarStore(spaces:Dictionary(uniqueKeysWithValues: doc.spaces.map { ($0.id,$0) }),
                                   spaceOrder:doc.spaceOrder,items:Dictionary(uniqueKeysWithValues: doc.items.map { ($0.id,$0) }))
            let html=SidebarExport.bookmarksHTML(store)
            try html.write(to:path.deletingLastPathComponent().appendingPathComponent("spaces.html"),atomically:true,encoding:.utf8)
            guard html.contains("piguard-public-62742"), !html.contains("piguard-private-59371") else {
                print("Missing pinned control or private marker present")
                exit(1)
            }
            print("PASS bookmark serializer", path.deletingLastPathComponent().lastPathComponent)
        }
    }
}
"""
(work/'Check.swift').write_text(code)
PY
core="${PI_CRA_CORE:-}"
if [[ -z "$core" ]]; then
    source scripts/harness-cracore.sh
    swiftc -parse-as-library "${CRACORE[@]}" "$work/Check.swift" -o "$work/check"
else
    swiftc -parse-as-library -I "$core" -L "$core" -lCraCore -Xlinker -rpath -Xlinker "$core" "$work/Check.swift" -o "$work/check"
fi
"$work/check" "$work"/build/scenarios/pi9-private-export/checkpoints/{open,closed,restored}/sidebar.json
