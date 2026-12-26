"""Inject synthetic sources at the OS, Chromium and modal boundaries."""
from pathlib import Path
import sys

tmp = Path(sys.argv[1])
src = Path("Sources/Cra")
s = (src / "Services/Diagnostics.swift").read_text()
s = s[s.index("    private static func save("):].replace("private static func save(", "static func save(")
s = s[:s.index("        let info = Bundle.main.infoDictionary")] + """
        let info: [String: Any]? = Fixture.info
        let os = Fixture.os
        let model = "Fixture Mac".utf8CString
        let displays = [DisplayDiagnostics(width: 1280, height: 900, scale: 2, maximumHz: 120, minimumHz: 60, builtIn: true, main: true)]
        let stageManager = false
""" + s[s.index("        var lines = [", s.index("    private static func summary(")):]
for old, new in [
    ('String(cString: model)', 'String(cString: Array(model))'),
    ('Bundle.main.bundleURL', 'Fixture.installation'),
    ('ProcessInfo.processInfo', 'Fixture'),
    ('NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency', 'false'),
    ('NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast', 'true'),
    ('NSRunningApplication.current.launchDate', 'Fixture.launch'),
    ('NSWorkspace.shared.activateFileViewerSelecting([destination])', 'Fixture.revealed += 1'),
    ('let panel = NSSavePanel()', 'let panel = Fixture.Panel()'),
    ('NSApp.activate()', ''),
    ('alert.runModal() == .alertSecondButtonReturn', 'Fixture.review(alert) == .alertSecondButtonReturn'),
    ('fm.temporaryDirectory', 'Fixture.staging'),
    ('fm.homeDirectoryForCurrentUser', 'Fixture.home'),
]:
    assert old in s, old
    s = s.replace(old, new)
assert not any(item in s for item in ["NSWorkspace.", "NSScreen.", "UserDefaults.", "NSPasteboard.", "sysctlbyname"])
app = (src / "App/AppDelegate.swift").read_text()
info = app[app.index("    private func appInfo()"):].split("\n    }", 1)[0] + "\n    }"
info = info.replace("private func appInfo", "static func appInfo").replace("ProcessInfo.processInfo.operatingSystemVersion", "Fixture.os")
help_text = (src / "App/PiHelp.swift").read_text().split("    var title: String", 1)[0] + "}"
help_text = help_text.replace("Bundle.main.infoDictionary ?? [:]", "Fixture.info").replace("L10n.language", '"en"')
(tmp / 'Diagnostics.swift').write_text("""
import AppKit
import UniformTypeIdentifiers
import CraCore
""" + help_text + "\n@MainActor enum Diagnostics {\n" + info + "\n" + s)

# These command bodies run against synthetic Chrome pages and a recorder
# whose data sources do not read process tables or real Chromium folders.
task = app[app.index("    private func openTaskManager()"):].split("\n    }", 1)[0] + "\n    }"
perf = (src / "Perf/PerfRecorder.swift").read_text()
export = perf[perf.index("    static func exportFiles("):]
export = export[:export.index("\n    }", export.index("private static func sites(in"))] + "\n    }"
(tmp / 'Commands.swift').write_text("""
import Foundation
import CraCore
extension TaskRoute {
""" + task.replace("private func", "func") + """
}
extension Trace {
""" + export + """
}
""")
