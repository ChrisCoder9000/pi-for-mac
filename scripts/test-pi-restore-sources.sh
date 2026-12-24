#!/bin/bash
# Compare the same synthetic Arc sidebar through the three file restore paths.
# No NSApplication, browser, network, or external user data.
set -euo pipefail
cd "$(dirname "$0")/.."
home="$(mktemp -d "${TMPDIR:-/tmp}/pi-portable-XXXXXX")"
trap 'rm -rf "$home"' EXIT
export HOME="$home" CFFIXED_USER_HOME="$home" CRA_ARC_DIR="$home/no-arc" CRA_DIA_DIR="$home/no-dia"
mkdir -p "$home/fixture"
python3 -IS - "$home/fixture" <<'FIXTURE'
from pathlib import Path
import copy,json,sys
root=Path(sys.argv[1])
sample=json.load(open("Tests/Fixtures/Arc/StorableSidebar.json"))
themes=json.load(open("Packages/CraCore/Tests/CraCoreTests/Fixtures/arc-window-themes.json"))
(root/'complete.json').write_text(json.dumps(sample))
(root/'bad.json').write_text('{"sidebar":')
main=sample['sidebar']['containers'][1]
a,b=main['spaces'][1::2]
a['customInfo'].update(themes['gradientAppearanceBasedDark']['customInfo'])
b['customInfo'].update(themes['solidRedDark']['customInfo'])
b['profile']=a['profile']
rows={item['id']:item for item in main['items'][1::2]}
rows['copy']=dict(copy.deepcopy(rows['home-p1']),id='copy',title='Second copy')
rows['home-p1']['data']['tab']['currentURL']='https://example.com/news/article'
rows['home-folder']['childrenIds']+=['copy','absent','home-folder','deep0','badpage']
rows['badpage']=dict(copy.deepcopy(rows['home-p2']),id='badpage',data={'tab':{'savedURL':'file:///not-for-transfer'}})
for i in range(35):
 rows[f'deep{i}']=dict(copy.deepcopy(rows['home-folder']),id=f'deep{i}',title=f'Level {i}',childrenIds=[f'deep{i+1}'])
b['customInfo']['iconType']={'symbol':'heart.fill'}
def folderIcon(key, value):
 rows[key]['data']['list']['customInfo']={'iconType':value}
folderIcon('home-folder',{'icon':'star'})
folderIcon('deep0',{'icon':'unmapped-folder-01'})
folderIcon('deep1',{'icon':'pizza'})
folderIcon('deep2',{'emoji_v2':'🌵'})
main['items']=[v for p in rows.items() for v in p]
(root/'StorableSidebar.2026-01-02.json').write_text(json.dumps(sample))
a['customInfo']['iconType']={'icon':'unmapped-space-02'}
b['customInfo']['iconType']={'icon':'flash'}
b['customInfo']['windowTheme']={'background':{'unsupported':True}}
(root/'fallbacks.json').write_text(json.dumps(sample))
FIXTURE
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
  sed -e '/^# The slowest tests/,$d' -e 's@Tests/StoreTests.swift@Tests/PiRestoreSourcesTests.swift "$home/Portable.swift"@' scripts/test-store.sh >"$home/compile.sh"
  source "$home/compile.sh"
  mkdir -p "$home/preview"
  for mode in begin restore edit; do
    CRA_DATA_DIR="$home/preview" PI_DATA_DIR="$home/preview" "$TEST_DIR/store-tests" "$home/fixture" "$mode"
  done
)
