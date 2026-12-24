#!/bin/bash
set -euo pipefail
d="$(cd "$(dirname "$0")" && pwd)"
if [[ -f "$d/../../../scripts/harness-cracore.sh" ]]; then
    cd "$d/../../.."
else
    cd "$d/../../pi"
fi
export HOME="$(mktemp -d "$d/ask.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
export CFFIXED_USER_HOME="$HOME" CRA_DATA_DIR="$HOME" PI_DATA_DIR="$HOME" TMPDIR="$HOME/" CRA_TIDY_FAKE_MODEL=1
source scripts/harness-cracore.sh
python3 -IS - "$HOME/Ask.swift" "$d/AskMain.in" <<'PY'
import sys,pathlib
case=pathlib.Path('Tests/AskOnPageServiceTests.swift').read_text()
a=case.index('    static func main() async throws')
b=case.index('    private static func streamingAndHistory()')
pathlib.Path(sys.argv[1]).write_text(case[:a]+pathlib.Path(sys.argv[2]).read_text()+case[b:])
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
 Sources/Cra/Services/{Scheduler,LanguageModelFailure,AskOnPagePageSource,AskOnPageService}.swift Tests/Support/ManualScheduler.swift \
 Tests/AskOnPageSupport/{BrowserServices,AppServices}.swift "$HOME/Ask.swift" -o "$HOME/t"
"$HOME/t" printscript >"$HOME/content.js"
node "$d/page.js" "$HOME"
"$HOME/t" "$HOME"
