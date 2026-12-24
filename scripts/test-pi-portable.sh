#!/bin/bash
# Compare the same synthetic Arc sidebar through the three file restore paths.
# No NSApplication, browser, network, or external user data.
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-portable-XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
mkdir -p "$home/fixture"
# Retain a single Space, add a nested folder and a loose pin with the same
# address as a Today item. The original, checked-in fixture stays unchanged.
python3 -IS - "$home/fixture/sample.json" <<'PY'
import copy, json, sys
with open("Tests/Fixtures/Arc/StorableSidebar.json") as f:
    data = json.load(f)
main = next(c for c in data["sidebar"]["containers"] if "spaces" in c)
main["spaces"] = main["spaces"][:2]
items = {obj["id"]: obj for obj in main["items"][1::2] if not obj["id"].startswith("work-")}
items["loose"] = dict(copy.deepcopy(items["home-t1"]), id="loose", parentID="home-pinned", title="Loose pin")
items["home-pinned"]["childrenIds"].insert(0,"loose")
items["nested"] = dict(copy.deepcopy(items["home-folder"]), id="nested", title="Reviews", parentID="home-folder", childrenIds=["home-p2"])
items["home-folder"]["childrenIds"] = ["home-p1","nested"]
items["home-p2"]["parentID"] = "nested"
main["items"] = [part for pair in items.items() for part in pair]
with open(sys.argv[1],"w") as f:
    json.dump(data, f)
PY
# Extract the exact production reader, duplicate selection, preview notices,
# history and HTML writer without linking the surrounding window controllers.
src=Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift
{
  echo 'import AppKit'
  echo 'import CryptoKit'
  sed -n '/^private struct SidebarSnapshot:/,/^}/p' "$src" | sed 's/^private struct SidebarSnapshot/struct SidebarSnapshot/'
  echo '@MainActor'
  sed -n '/^enum PiSidebarHistory {/,/^}/p; /^struct PiSpaceFile: Codable {/,/^}/p' "$src"
  echo '@MainActor func initialSelection(_ value: ImportPlan) -> Set<Int> {'
  echo 'var duplicates = Set<Int>(), selected = Set<Int>()'
  sed -n '/let last = PiSidebarHistory.previousSources/,/selected = Set(value.spaces.indices).subtracting(duplicates)/p' "$src"
  echo 'return selected }'
  echo 'func previewNotice(_ source: URL?) -> String {'
  sed -n '/^    private var explanation: String {/,/^    }/p' "$src" | sed '1d'
  sed -n '/^enum SidebarExport {/,/^    }/p; /^    private static func stamp(/,/^}/p' Sources/Cra/Services/SidebarExport.swift
} >"$home/Portable.swift"
(
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Tests/PiPortableTest.swift "$home/Portable.swift"@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  for mode in export json md html; do
    mkdir -p "$home/$mode"
    CRA_DATA_DIR="$home/$mode" PI_DATA_DIR="$home/$mode" "$TEST_DIR/store-tests" "$home/fixture" "$mode"
  done
)
