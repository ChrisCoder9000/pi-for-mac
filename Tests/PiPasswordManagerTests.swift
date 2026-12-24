import Foundation
import CoreGraphics

// Stand-ins for the AppKit boundaries. The production manager only sees app
// identifiers, the user's explicit choice, and a launch callback.
@MainActor private enum Fixture {
    static var installed: Set<String> = []
    static var accept = false
    static var selection = 0
    static var choices: [String] = []
    static var actions: [String] = []
    static var notices: [String] = []
    static var opened: [URL] = []
    static func reset(_ names: [String], _ yes: Bool, _ index: Int = 0) {
        installed = Set(names)
        accept = yes
        selection = index
        choices = []
        actions = []
        notices = []
        opened = []
    }
}
@MainActor private final class NSWorkspace {
    static let shared = NSWorkspace()
    struct OpenConfiguration {}
    func urlForApplication(withBundleIdentifier id: String) -> URL? {
        guard Fixture.installed.contains(id) else { return nil }
        return URL(fileURLWithPath: "/Fixture/" + id + ".app")
    }
    func openApplication(at url: URL, configuration: OpenConfiguration,
                         completionHandler: (Any?, Error?) -> Void) {
        Fixture.opened.append(url)
        completionHandler("Opened", nil)
    }
}
@MainActor private final class NSPopUpButton {
    init(frame: NSRect, pullsDown: Bool) { precondition(!pullsDown) }
    func addItems(withTitles values: [String]) { Fixture.choices = values }
    var indexOfSelectedItem: Int { Fixture.selection }
}
@MainActor private final class NSAlert {
    enum Response { case alertFirstButtonReturn, cancel }
    var messageText = "", informativeText = ""
    var accessoryView: NSPopUpButton?
    func addButton(withTitle title: String) { Fixture.actions.append(title) }
    @discardableResult func runModal() -> Response {
        Fixture.notices.append(messageText + " " + informativeText)
        return Fixture.accept ? .alertFirstButtonReturn : .cancel
    }
}
private enum NSApp {
    static func presentError(_ e: Error) { preconditionFailure("Mock launch failed") }
}
@main private struct PiManagerTest {
    @MainActor static func main() throws {
        let path = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CRA_DATA_DIR"]!)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let file = path.appendingPathComponent("sidebar.json")
        let bytes = Data("fixture without account material".utf8)
        try bytes.write(to: file)
        let all = ["com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop"]
        func checkState() throws {
            let entries = try FileManager.default.contentsOfDirectory(atPath: path.path)
            let current = try Data(contentsOf: file)
            precondition(entries == ["sidebar.json"] && current == bytes)
            precondition(Fixture.notices.count == 1)
        }
        Fixture.reset([], true)
        PiPasswordManager.present()
        try checkState()
        precondition(Fixture.opened.isEmpty && Fixture.notices[0].contains("No supported") && Fixture.notices[0].contains("sign-in"))
        print("PASS  Unavailable manager showed a sign-in warning without opening an app")
        for mask in 1...7 {
            let ids = all.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            for pick in -1...ids.count {
                for approved in [false, true] {
                    Fixture.reset(ids, approved, pick)
                    PiPasswordManager.present()
                    try checkState()
                    precondition(Fixture.choices.count == ids.count)
                    precondition(Fixture.actions == ["Open Manager", "Cancel"])
                    for text in ["Import command", "without sending passwords or files", "sign in again", "undo changes made in another app"] {
                        precondition(Fixture.notices[0].contains(text))
                    }
                    let urls: [URL] = approved && ids.indices.contains(pick)
                        ? [URL(fileURLWithPath: "/Fixture/" + ids[pick] + ".app")] : []
                    precondition(Fixture.opened == urls)
                }
            }
        }
        print("PASS  Seven installation combinations, valid and invalid selections, cancellation and simulated launch")
        print("PASS  The selected app URL was the only payload. The isolated destination and its file list stayed unchanged")
    }
}
