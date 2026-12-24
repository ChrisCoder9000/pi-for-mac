#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/max.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
export CFFIXED_USER_HOME="$HOME" CRA_DATA_DIR="$HOME" PI_DATA_DIR="$HOME" TMPDIR="$HOME/"
source scripts/harness-cracore.sh
python3 -IS - "$HOME/Fixture.swift" <<'PY'
import sys,pathlib
fixture=pathlib.Path('Tests/PageWatchServiceTests.swift').read_text()
pane=pathlib.Path('Sources/Cra/UI/Settings/MaxPane.swift').read_text()
def snippet(source,start,end):
    loc=source.index(start)
    return source[loc:source.index(end,loc)]
with open(sys.argv[1],'w') as f:
    f.write('import Foundation\nimport CraCore\nextension WatchTest {\n')
    f.write(snippet(fixture,'    static let baseline:', '    @MainActor\n    private static func nothingRunsWhileOffOrWithoutTheModel'))
    f.write('}\n@MainActor func press(_ service: StatusSource, _ store: Store) {\n')
    f.write(snippet(pane,'        let available = service.status','        SettingsScrollView'))
    f.write(snippet(pane,'                            let on = MaxMasterSwitch.pressTurnsOn','                            .buttonStyle('))
    guard=snippet(pane,'                            .disabled(!available)','\n')
    f.write(guard+'\n}\n')
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
 Sources/Cra/Services/{Scheduler,PiAIProvider,Persistence,PageWatchService,PageWatchNotifier,CraLog}.swift Sources/Cra/Perf/Perf.swift Tests/Support/ManualScheduler.swift \
 "$HOME/Fixture.swift" "$d/MaxTest.swift" -o "$HOME/t"
"$HOME/t" "$HOME"
