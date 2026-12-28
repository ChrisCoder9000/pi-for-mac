#!/bin/bash
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
app="${CRA_APP:-$out/../../../build/Pi.app}"
export CRA_APP="$(cd "$app" && pwd -P)"
cd "$out/../../.."
sandbox="$(mktemp -d "${TMPDIR:-/tmp}/pi-launch.XXXXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/arc" CRA_DIA_DIR="$sandbox/dia"
export CRA_SYNC_ICLOUD_DIR="$sandbox/cloud"
unset CRA_SYNC_DEVICE CRA_SYNC_CLOUDKIT CRA_SYNC_CLOUDKIT_ZONE
mkdir -p "$HOME" "$CRA_ARC_DIR" "$CRA_DIA_DIR" "$sandbox/old"
plist="$CRA_APP/Contents/Info.plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = local.pi.desktop
test "$(plutil -extract CFBundleExecutable raw "$plist")" = Pi
test "$(plutil -extract CFBundleName raw "$plist")" = Pi
grep -q 'CRA_BUNDLE_ID=local.pi.desktop' build-local.sh
grep -q 'case "local.pi.desktop": folder = "Pi"' Sources/Cra/Services/Persistence.swift
echo 'PASS local identity, executable, bundle and Pi data folder'
{
cat <<'EOF'
import Foundation
enum PiFirstLaunch {
EOF
sed -n '/^    enum Choice {/,/^    }/p' Sources/Cra/App/PiFirstLaunch.swift
cat <<'EOF'
}
@main @MainActor final class LaunchCheck {
    let store = SidebarStore()
    let bundle: Bundle
    init(_ bundle: Bundle) { self.bundle = bundle }
    var events = [String]()
    var expectedRevision: Data?
    var main: LaunchCheck? { self }
    func presentLaunchWindows() { events.append("windows") }
    func restoreArcSidebar(firstRun: Bool) { precondition(firstRun); events.append("welcome") }
    func showImport() { events.append("browsers") }
    func commitSidebarPreview(_ plan: ImportPlan, expected: Data?) {
        precondition(plan.source == "Synthetic Sidebar" && plan.piNames == ["A": "Fixture"])
        precondition(expected == expectedRevision)
        events.append("sidebar")
    }
EOF
sed -n '/^    var firstLaunchChoice:/p' Sources/Cra/App/AppDelegate.swift
sed -n '/^    var needsOnboarding: Bool {/,/^    }/p' Sources/Cra/App/AppDelegate.swift
echo '    func run() {'
sed -n '/^        if needsOnboarding, Bundle.main.bundleIdentifier == "local.pi.desktop" {/,/^        } else if needsOnboarding {/p' Sources/Cra/App/AppDelegate.swift | sed '$d; s/Bundle.main.bundleIdentifier/bundle.bundleIdentifier/'
cat <<'EOF'
        }
    }
    static func main() async {
        let mode = CommandLine.arguments[1]
        let app = LaunchCheck(Bundle(path: ProcessInfo.processInfo.environment["CRA_APP"]!)!)
        precondition(app.bundle.bundleIdentifier == "local.pi.desktop")
        if mode == "seed" {
            app.store.settings.hasSeenImportPrompt = true
            _ = app.store.createTab(url: "https://fixture.invalid/kept")
            app.store.flushSaves()
            return
        }
        let expected: [String]
        switch mode {
        case "fresh":
            expected = ["windows", "welcome"]
        case "empty":
            app.firstLaunchChoice = .empty
            expected = ["windows"]
        case "browsers":
            app.firstLaunchChoice = .browsers
            expected = ["windows", "browsers"]
        case "sidebar", "sidebar-new":
            var plan = ImportPlan(source: "Synthetic Sidebar")
            plan.piNames = ["A": "Fixture"]
            app.expectedRevision = mode == "sidebar" ? Data([1, 0, 3]) : nil
            app.firstLaunchChoice = .sidebar(plan, app.expectedRevision)
            expected = ["windows", "sidebar"]
        case "next", "upgrade":
            expected = []
        default: fatalError("Unknown fixture")
        }
        let fresh = !expected.isEmpty
        precondition(app.needsOnboarding == fresh)
        app.run()
        precondition(app.firstLaunchChoice == nil && !app.needsOnboarding)
        // A second pass before the queued presentation must not open another
        // window, present the fallback, or replay a consumed sidebar import.
        app.run()
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        precondition(app.events == expected, "Unexpected first-run dispatch: \(app.events)")
        if mode == "upgrade" {
            precondition(app.store.allTabs().count == 1)
            precondition(app.store.settings.hasSeenImportPrompt)
        }
        app.store.flushSaves()
        print("PASS", mode, "events", app.events, "tabs", app.store.allTabs().count)
    }
}
EOF
} >"$sandbox/LaunchCheck.swift"
source scripts/harness-cracore.sh
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/LaunchCheck.swift"@' > "$sandbox/compile.sh"
source "$sandbox/compile.sh"
for choice in fresh empty browsers sidebar sidebar-new; do
    mkdir -p "$sandbox/$choice"
    for phase in "$choice" next; do
        CRA_DATA_DIR="$sandbox/$choice" PI_DATA_DIR="$sandbox/$choice" "$sandbox/store-tests" "$phase"
    done
done
CRA_DATA_DIR="$sandbox/old" PI_DATA_DIR="$sandbox/old" "$sandbox/store-tests" seed
python3 -IS - "$sandbox/old/settings.json" <<'PY'
import json,sys
data=json.load(open(sys.argv[1]))
assert data["hasSeenImportPrompt"] is True
with open(sys.argv[1],"w") as f: json.dump({"hasSeenImportPrompt":True},f)
PY
CRA_DATA_DIR="$sandbox/old" PI_DATA_DIR="$sandbox/old" "$sandbox/store-tests" upgrade
