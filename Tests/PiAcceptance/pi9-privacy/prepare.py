"""Use temporary Swift copies to isolate OS storage and network boundaries."""
from pathlib import Path
import sys

dst = Path(sys.argv[1])
src = Path("Sources/Cra/Services")
assert dst.name.startswith("pi-privacy-") and dst.is_dir()
provider = (src / "PiAIProvider.swift").read_text()
for method, fake in [("Add", "add"), ("Update", "update"), ("CopyMatching", "lookup"), ("Delete", "remove")]:
    token = "SecItem" + method + "("
    assert provider.count(token) == 1
    provider = provider.replace(token, "Fixture." + fake + "(")
provider = (provider[:provider.index("struct PiAIHTTPS:")] +
            "typealias PiAIHTTPS = FailOnSend\n" +
            provider[provider.index("/// One in-memory approval"):])
assert "SecItem" not in provider.replace("errSecItemNotFound", "") and "URLSession" not in provider
(dst / "Provider.swift").write_text(provider)
for name in ["SafeStorage.swift", "Import/CredentialImport.swift"]:
    code = (src / name).read_text().replace("SecItemCopyMatching(", "TrapStorage.read(").replace("SecItemAdd(", "TrapStorage.add(")
    assert "TrapStorage." in code
    (dst / name).write_text(code)
with (dst / "Vault.swift").open("a") as out:
    out.write("""
enum TrapStorage {
    static func read(_ q: CFDictionary, _ result: inout CFTypeRef?) -> OSStatus { fatalError("unexpected storage read") }
    static func add(_ q: CFDictionary, _ result: Any?) -> OSStatus { fatalError("unexpected storage write") }
}
""")

# Keep the real file writers, archive filters, redactors, site set and settings
# summary. The inputs replace live Chromium, installed extensions and displays.
code = (src / "Diagnostics.swift").read_text()
def section(start, end):
    return code[code.index(start):code.index(end, code.index(start))]
save = section("    private static func save(", "        CraLog.note(\"diagnostics exported").replace("private static func save(", "static func save(")
known = section("    private static func knownSites(", "    private static func saveFailed(")
known = "\n".join(line for line in known.splitlines() if "ExtensionStore.shared" not in line)
settings = section("        // Sites the user listed", "        // Extensions with webRequest")
(dst / "Diagnostics.swift").write_text("""import Foundation
import CraCore
@MainActor enum Diagnostics {
    static func saveFailed() { fatalError("archive failure") }
    static func askWhere(_ file: String, folder: URL, files: [String], hidden: Bool) -> URL? { nil }
""" + save + """
        precondition(ditto.terminationStatus == 0 && fm.fileExists(atPath: destination.path))
    }
""" + known + """
    static func summary(store: SidebarStore, extensions: [String]) -> String {
        var lines = ["Test summary"] + extensions
""" + settings + """
        return lines.joined(separator: "\\n")
    }
}
""")
target = dst / "Diagnostics.swift"
diag = target.read_text().replace("fm.temporaryDirectory", 'URL(fileURLWithPath: NSHomeDirectory())')
target.write_text(diag)

# Exercise the guards with forced sends. Instrument the disabled posting stub.
reporter = (src / "SharingService.swift").read_text()
assert "var mayReport: Bool { false }" in reporter
assert "URLSession" not in reporter and "URLRequest" not in reporter
assert reporter.count("done(false)") == 1
ui = reporter.index("    private func ask(")
post = reporter.index("    private func post(")
reporter = (reporter[:ui].replace("ExtensionStore.shared.entries.count", "0") + """
    var attempts = 0
    private func ask(_ reports: [(name: String, data: Data)]) { fatalError("unexpected crash report") }
""" + reporter[post:].replace("done(false)", "attempts += 1; done(false)"))
(dst / "Reporter.swift").write_text(reporter)
