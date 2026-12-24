#!/bin/bash
# Static registration/consent checks and in-memory handoff tests. No LaunchServices
# calls, default edits, live system prompts or external applications.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
TEST_DIR="$(mktemp -d "$PWD/build/pi-handoff-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
BUNDLE=build/Pi.app
if [ "$#" -gt 0 ]; then BUNDLE="$1"; fi
/usr/bin/python3 -I - "$BUNDLE" <<'PY'
from pathlib import Path
import plistlib, re, sys

def require(test, label):
    if not test:
        raise SystemExit("Failed Pi registration/consent check · " + label)
    passed.append(label)

passed = []
for manifest in [Path("resources/Info.plist"), Path(sys.argv[1]) / "Contents" / "Info.plist"]:
    require(manifest.is_file(), f"Missing {manifest}")
    info = plistlib.loads(manifest.read_bytes())
    require(info["CFBundleIdentifier"] == "local.pi.desktop", "Pi identity")
    handlers = info["CFBundleURLTypes"]
    schemes = [s.lower() for row in handlers for s in row["CFBundleURLSchemes"]]
    require(sorted(schemes) == ["http", "https"], "Only ordinary browser schemes")
    require(all(row["CFBundleTypeRole"] == "Viewer" for row in handlers), "Viewer URL handlers")
    require(info["NSUserActivityTypes"] == ["NSUserActivityTypeBrowsingWeb"], "Web Handoff")
    documents = info["CFBundleDocumentTypes"]
    viewers = {t for row in documents if row["CFBundleTypeRole"] == "Viewer" for t in row["LSItemContentTypes"]}
    require({"public.html", "public.xhtml", "com.adobe.pdf"} <= viewers, "Document viewer registrations")
    require(not any(row.get("LSHandlerRank") == "Owner" for row in documents), "No document ownership claim")

sources = Path("Sources/Cra")
def source(path):
    return (sources / path).read_text()

flow = source("UI/Onboarding/ImportFlow.swift")
views = source("UI/Onboarding/ImportFlowViews.swift")
require("var setAsDefault = false" in flow and "var launchAtLogin = LoginItemChoice()" in flow, "Untouched defaults")
require("model.setAsDefault.toggle()" in views and "model.launchAtLogin.toggle(" in views, "Explicit opt-ins")
require("model.continueFromDefaultBrowser(applying: false)" in views, "Skip bypasses changes")
require("if applying && systemError == nil" in flow, "No automatic retries after refusal")
require("if setAsDefault && !system.isDefaultBrowser { await system.makeDefaultBrowser() }" in flow,
        "Default browser requires a selection")
require("if let on = launchAtLogin.change(current: system.launchesAtLogin)" in flow, "Login change requires selection")

app = source("App/AppDelegate.swift")
require("if bootstrapped { openExternalURL(u.absoluteString) } else { pendingURLs.append(u.absoluteString) }" in app,
        "Early external links are queued")
require('case "setDefaultBrowser": Task { await SystemIntegration.shared.makeDefaultBrowser() }' in app,
        "Explicit default browser menu action")
settings = source("UI/Settings/GeneralPage.swift")
require('L10n.tr("Make Default")) {' in settings and "await system.makeDefaultBrowser()" in settings,
        "Explicit settings button")
require("set: { error = system.setLaunchAtLogin($0) }" in settings, "Login toggle")
require("DefaultBrowserBanner(prompting: system.isPromptingDefault) {" in source("UI/Settings/MemberCardView.swift"),
        "Default browser banner")
home = source("UI/Windows/MainWindowController+HomePage.swift")
for action in ["setDefault", "tryDefault", "switchBack"]:
    block = home.split(f"case .{action}:", 1)[-1].split("case .", 1)[0]
    require("SystemIntegration.shared.makeDefaultBrowser(" in block, f"Home page action {action}")

# If another setting write path appears, fail until it has been checked for user consent.
sites = {}
for path in sources.rglob("*.swift"):
    code = re.sub(r"(?m)^\s*//.*$", "", path.read_text())
    hits = re.findall(r"\.(?:makeDefaultBrowser|setLaunchAtLogin|setDefaultApplication)\(|SMAppService\.mainApp\.(?:register|unregister)\(", code)
    if hits:
        sites[str(path.relative_to(sources))] = len(hits)
require(sites == {"App/AppDelegate.swift": 1, "UI/Onboarding/ImportFlow.swift": 2,
                  "UI/Settings/GeneralPage.swift": 2, "UI/Settings/MemberCardView.swift": 1,
                  "UI/Windows/MainWindowController+HomePage.swift": 3, "Services/SystemIntegration.swift": 6},
        "Review changed system setting call sites " + repr(sites))
print(f"Pi registration and source · {len(passed)} checks passed")
PY
CORE=Packages/CraCore/Sources/CraCore
xcrun swiftc -swift-version 5 -parse-as-library \
    "$CORE/SerializedURL.swift" "$CORE/HandoffPage.swift" "$CORE/LoginItemChoice.swift" \
    Sources/Cra/App/AppDelegate+Handoff.swift Sources/Cra/Services/HandoffPublisher.swift \
    Tests/PiHandoffTests.swift -o "$TEST_DIR/run"
HOME="$TEST_DIR" CFFIXED_USER_HOME="$TEST_DIR" CRA_DATA_DIR="$TEST_DIR" \
    "$TEST_DIR/run" "$PWD/Tests/Fixtures/Pages/page.html"
