#!/bin/bash
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
sandbox="$(mktemp -d "$out/homes.XXXXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/arc" CRA_DIA_DIR="$sandbox/dia"
mkdir -p "$HOME" "$CRA_ARC_DIR" "$CRA_DIA_DIR" "$sandbox/fresh" "$sandbox/old"
plist=build/Pi.app/Contents/Info.plist
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = local.pi.desktop
test "$(plutil -extract CFBundleExecutable raw "$plist")" = Pi
test "$(plutil -extract CFBundleName raw "$plist")" = Pi
grep -q 'CRA_BUNDLE_ID=local.pi.desktop' build-local.sh
grep -q 'case "local.pi.desktop": folder = "Pi"' Sources/Cra/Services/Persistence.swift
echo 'PASS local identity, executable, bundle and Pi data folder'
{
cat <<'EOF'
import Foundation
@main @MainActor final class LaunchCheck {
    let store = SidebarStore()
    let bundle: Bundle
    init(_ bundle: Bundle) { self.bundle = bundle }
    var opened = 0, welcome = 0
    var main: LaunchCheck? { self }
    func presentLaunchWindows() { opened += 1 }
    func restoreArcSidebar(firstRun: Bool) { precondition(firstRun); welcome += 1 }
EOF
sed -n '/^    var needsOnboarding: Bool {/,/^    }/p' Sources/Cra/App/AppDelegate.swift
echo '    func run() {'
sed -n '/^        if needsOnboarding, Bundle.main.bundleIdentifier == "local.pi.desktop" {/,/^        } else if needsOnboarding {/p' Sources/Cra/App/AppDelegate.swift | sed '$d; s/Bundle.main.bundleIdentifier/bundle.bundleIdentifier/'
cat <<'EOF'
        }
    }
    static func main() async {
        let mode = CommandLine.arguments[1]
        let app = LaunchCheck(Bundle(path: "build/Pi.app")!)
        precondition(app.bundle.bundleIdentifier == "local.pi.desktop")
        if mode == "seed" {
            app.store.settings.hasSeenImportPrompt = true
            _ = app.store.createTab(url: "https://fixture.invalid/kept")
            app.store.flushSaves()
            return
        }
        let fresh = mode == "fresh"
        precondition(app.needsOnboarding == fresh)
        app.run()
        try? await Task.sleep(nanoseconds: 100_000_000)
        precondition(app.opened == (fresh ? 1 : 0) && app.welcome == (fresh ? 1 : 0))
        precondition(!app.needsOnboarding)
        if mode == "upgrade" {
            precondition(app.store.allTabs().count == 1)
            precondition(app.store.settings.hasSeenImportPrompt)
        }
        app.store.flushSaves()
        print("PASS", mode, "opened", app.opened, "restore prompt", app.welcome, "tabs", app.store.allTabs().count)
    }
}
EOF
} >"$sandbox/LaunchCheck.swift"
source scripts/harness-cracore.sh
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/LaunchCheck.swift"@' > "$sandbox/compile.sh"
source "$sandbox/compile.sh"
for phase in fresh next; do CRA_DATA_DIR="$sandbox/fresh" "$sandbox/store-tests" "$phase"; done
CRA_DATA_DIR="$sandbox/old" "$sandbox/store-tests" seed
python3 -IS - "$sandbox/old/settings.json" <<'PY'
import json,sys
data=json.load(open(sys.argv[1]))
assert data["hasSeenImportPrompt"] is True
with open(sys.argv[1],"w") as f: json.dump({"hasSeenImportPrompt":True},f)
PY
CRA_DATA_DIR="$sandbox/old" "$sandbox/store-tests" upgrade
