import AppKit

// Standalone shell for type-checking the AppKit panel. No browser or user profile.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var mainWindows: [SampleWindow] = []
    let store = SampleStore()
    func openNewWindow(space: UUID?, prompt: Bool) -> SampleWindow {
        precondition(!prompt)
        let window = SampleWindow()
        window.focusedSpaceID = space!
        mainWindows.append(window)
        return window
    }
}
@MainActor final class SampleWindow {
    var window: NSWindow?
    var isStandalone = false
    var selectedTabID: UUID?
    var windowID = UUID()
    var focusedSpaceID = UUID()
}
struct SampleSpace {
    var id = UUID(), title = "Sample", profileID: UUID?
    var favoritesContainerID = UUID(), pinnedContainerID = UUID(), todayContainerID = UUID()
}
struct SampleProfile { let name = "Test" }
struct SampleTab { var url: String, savedURL: String }
struct SampleItem { var id = UUID(), displayTitle = "Example", tab: SampleTab? }

@MainActor final class SampleStore {
    var orderedSpaces: [SampleSpace] = []
    func space(_ id: UUID) -> SampleSpace? { orderedSpaces.first { $0.id == id } }
    func isStandalone(space: UUID?) -> Bool { false }
    func isInSpace(_ id: UUID, _ sid: UUID) -> Bool { true }
    func item(_ id: UUID) -> SampleItem? { nil }
    func isPinned(_ id: UUID) -> Bool { false }
    func profile(_ id: UUID?) -> SampleProfile? { nil }
    func tabs(under id: UUID) -> [SampleItem] { [] }
    func selectTab(_ tab: UUID?, in sid: UUID, window: UUID?) {}
}

@main enum PiWindowRecoveryTests {
    typealias File = PiWorkspaceFile
    static func main() throws {
        let home = UUID(), work = UUID(), pin = UUID(), article = UUID()
        let keyA = File.matchKey("https://a.example/path?one=1")
        let keyB = File.matchKey("https://b.example/reading")
        precondition(keyA?.count == 64 && keyA != keyB)
        for unsupported in ["https://user:pass@example.org", "chrome://settings", "file:///test", "about:blank"] {
            precondition(File.matchKey(unsupported) == nil)
        }
        let a = File.Page(id: pin, title: "Test A", key: keyA)
        let b = File.Page(id: article, title: "Test B", key: keyB)
        let spaces: [File.Destination] = [
            .init(id: home, name: "Home", profile: nil, pages: [a]),
            .init(id: work, name: "Office", profile: "Work", pages: [b])
        ]
        let exported = File(windows: [
            .init(spaceID: home, spaceTitle: "Home", tabID: pin, tabMatch: keyA),
            .init(spaceID: work, spaceTitle: "Office", profile: "Work", tabID: article, tabMatch: keyB),
            .init(spaceID: UUID(), spaceTitle: "Missing"),
            .init(kind: "private", spaceTitle: "excluded"), .init(kind: "blank"),
            .init(spaceID: home, tabID: article, tabMatch: keyB),
            .init(spaceID: UUID(), spaceTitle: "Office", profile: "Work", tabID: UUID(), tabMatch: keyB),
            .init(spaceID: home, spaceTitle: "Home"),
            .init(spaceID: UUID(), spaceTitle: "Office", profile: "Wrong")
        ])
        let data = try JSONEncoder().encode(exported)
        let text = String(decoding: data, as: UTF8.self)
        precondition(!text.contains("https://") && !text.contains("Test A"))
        let file = try File.decode(data)
        let rows = file.preview(spaces)
        precondition(rows.map(\.status) == [.ready, .ready, .missingSpace, .excludedPrivate, .excludedBlank,
                                            .missingTab, .confirm, .ready, .missingSpace])
        precondition(rows[0].space == home && rows[0].tab == pin)
        precondition(rows[1].space == work && rows[1].tab == article)
        precondition(rows[6].space == work && rows[6].tab == article)
        precondition(rows[7].tab == nil && rows[7].canOpen)
        precondition(rows.filter(\.canOpen).count == 4)
        precondition(file.windows[3].spaceTitle == nil)
        let again = File.Destination(id: UUID(), name: "Office", profile: "Work", pages: [b])
        precondition(file.preview(spaces + [again])[6].status == .ambiguousSpace)
        let twins = File.Destination(id: work, name: "Office", profile: "Work", pages: [b, .init(id: UUID(), title: "Other", key: keyB)])
        precondition(file.preview([twins])[6].status == .ambiguousTab)
        let unknown = try File.decode(Data(#"{"piWorkspaceFormat":1,"windows":[{"kind":"regular","url":"https://unexpected.test"},{"kind":"incognito","unknown":true}]}"#.utf8))
        precondition(unknown.preview(spaces).map(\.status) == [.unsupported, .excludedPrivate])
        for bad in ["[]", "{}", #"{"piWorkspaceFormat":1,"windows":[]}"#, #"{"piWorkspaceFormat":2,"windows":[{}]}"#,
                    #"{"piWorkspaceFormat":true,"windows":[{}]}"#] {
            precondition((try? File.decode(Data(bad.utf8))) == nil)
        }
        print("Pi workspace checks passed for ordinary windows, missing and ambiguous matches, private and blank exclusions, portable IDs and invalid files")
    }
}
