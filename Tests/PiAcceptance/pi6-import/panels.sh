#!/bin/bash
# Read and change two isolated search profiles via the real view bindings and picker.
# Chromium's preference bridge, keyword catalog and extension ownership are fixtures.
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
mkdir -p build
sandbox="$(mktemp -d "$PWD/build/pi-import-panels.XXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/source" CRA_DIA_DIR="$sandbox/nodia" CRA_DATA_DIR="$sandbox/fresh" PI_DATA_DIR="$sandbox/fresh" TMPDIR="$sandbox"
export PI_IMPORT_IMAGES="${PI_IMPORT_IMAGES:-$sandbox/images}"
mkdir -p "$HOME" "$CRA_ARC_DIR" "$CRA_DATA_DIR" "$PI_IMPORT_IMAGES"
python3 -IS - "$out" "$sandbox" <<'PY'
from pathlib import Path
import sys
out,tmp=map(Path,sys.argv[1:])
root=Path('Sources/Cra')
view=(root/'UI/Onboarding/ImportFlowViews.swift').read_text()
model=(root/'UI/Onboarding/ImportFlow.swift').read_text()
svc=(root/'Services/SearchEngines.swift').read_text()
adapter=(out/'Adapter.in').read_text()
def section(src,a,b):
  i=src.index(a)
  return src[i:src.index(b,i)]
content=(out/'Panels.in').read_text()
content=content.replace('// ENGINE', '\n'.join([
  section(svc, '    static let chosenPref', '    static let settingsPage'),
  section(svc, '    func importPreview(', '    private func profileDefault('),
  section(svc, '    func setDefault(_ engine: ChromiumSearchEngine, profileID:', '    func controllingExtension('),
  section(svc, '    private var pending:', '    /// Chromium\'s record of an engine'),
  section(svc, '    private static func preferencesFile(', '    /// Profiles whose space-trigger')
]))
content=content.replace('// MODEL','@Observable '+adapter[adapter.index('@MainActor final class Review'):]+
  section(model,'    var searchSources:', '    func setupMapping()')+
  section(model,'    var proposedNames:', '    func eligible(')+
  '    var choices = PiImportChoices()\n}\n')
content=content.replace('// CONTROLS',section(view,'    private func enabled(_ key:', '    private func label(_ value: ImportedLinkDestination)'))
content=content.replace('// PROVIDER',section(view,'        let current = model.existingSearch(folder)','        return VStack(alignment: .leading, spacing: 5)')+'        _ = details\n        return binding')
content=content.replace('// STRUCTURE',section(view,'                        if !sp.piRecoveryWarnings.isEmpty {','                    }\n                    if model.choices.archive'))
# The offscreen fixture sets only disclosure state, keeping both private
# groups expanded so the reviewer can see every row without scrolling.
assert content.count('DisclosureGroup(')==2
content=content.replace('warnings") {','warnings", isExpanded: .constant(true)) {')
content=content.replace('audit.unreadable) unreadable") {','audit.unreadable) unreadable", isExpanded: .constant(true)) {')
assert content.count('isExpanded: .constant(true)')==2
(tmp/'Review.swift').write_text(content)
PY
source scripts/harness-cracore.sh
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/Review.swift"@' > "$sandbox/compile.sh"
source "$sandbox/compile.sh"
for phase in before declined accepted restart; do
    "$sandbox/store-tests" "$phase"
done
