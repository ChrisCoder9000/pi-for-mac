"""Use Pi's dispatch functions verbatim, excluding framework and device bindings."""
from pathlib import Path
suite = Path(__file__).parent
cra = Path("Sources/Cra")
manager = (cra/"Services/BrowserManager.swift").read_text()
peek = (cra/"UI/Windows/LittleWindowController+Permissions.swift").read_text()
webkit = (cra/"Services/WebKit/WebKitBrowser.swift").read_text()
windows = (cra/"UI/Windows/MainWindowController+PageWindows.swift").read_text()
actions = (cra/"UI/Windows/MainWindowController+Extensions.swift").read_text()
sharing = (cra/"UI/Sidebar/PiTabSharing.swift").read_text()

def block(source, key, indent="    "):
    """Match complete uniquely named functions or types. Fail on source drift."""
    start = indent + key
    assert source.count(start) == 1, start
    begin = source.index(start)
    end = "\n" + indent + "}\n"
    return source[begin:source.index(end, begin) + len(end)]

functions = [
    "private func site(_ url:", "func tabID(of browser:",
    "func browser(_ browser: CraBrowser, requestsPermissionForOrigin",
    "func browserWithdrewPermissionRequest(",
    "private func askPermission(", "private func stepAsideIfHidden(",
    "private func askNextPermission(", "private func handOffPermissions(",
    "private func dropPermissions(", "func unload(_ tabID:",
    "func browserDidClose(", "func browser(_ browser: CraBrowser, didChangeMediaCapture",
    "private func followCall(", "func browserDidChangeTabSharing(",
]
assert "        stepAsideIfHidden()\n        askNextPermission()" in manager
assert "        handOffPermissions(of: tabID, browser: rt.browser)" in block(manager, "func release(_ tabID:")
swift = (suite/"Recorders.in").read_text()
swift = swift.replace("// REQUEST", block(manager, "private struct PermissionRequest {", ""))
swift = swift.replace("// MANAGER", "".join(block(manager, key) for key in functions))
swift = swift.replace("// WEBKIT", block(webkit, "func webView(_ webView: WKWebView, requestMediaCapturePermissionFor"))
swift = swift.replace("// SHARING", block(sharing, "struct PiSharingSnapshot {", ""))
swift = swift.replace("// CONTROLLER", "".join(block(windows, key) for key in
    ["private func currentTabSharing(", "func syncTabSharing(", "func shareTabInstead("]))
swift = swift.replace("// SETTINGS", block(actions, "actions.siteSettings = { [weak self] in", "        "))
swift += peek[peek.index("extension LittleWindowController {"):]
swift += (suite/"Checks.in").read_text()
# Never import AppKit, AVFoundation, WebKit, or the real browser engine.
for line in swift.splitlines():
    if "import " in line and not line.strip().startswith("//"):
        assert line in ("import Foundation", "import CraCore"), line
print(swift)
