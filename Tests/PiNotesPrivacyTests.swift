// Minimal in-memory versions of the two Core value types. The test script
// appends the production PiNoteSyncFilter and SidebarDocument.removing methods.
import Foundation

struct SidebarItem: Codable, Equatable {
    struct Tab: Codable, Equatable {
        var url: String
        var savedURL: String
        var title: String
    }
    let id: UUID
    let parentID: UUID?
    var children: [UUID] = []
    let tab: Tab?
}

struct SidebarDocument: Codable {
    var items: [SidebarItem]
}

@main
struct PiNotesPrivacyTests {
    static func main() throws {
        let parent = UUID()
        let current = SidebarItem(id: UUID(), parentID: parent,
                                  tab: .init(url: "pinote:///private", savedURL: "pinote:///private", title: "Hidden title"))
        let home = SidebarItem(id: UUID(), parentID: parent,
                               tab: .init(url: "https://sample.invalid", savedURL: "PiNote:///original", title: "Private pin"))
        let page = SidebarItem(id: UUID(), parentID: parent,
                               tab: .init(url: "https://sample.invalid", savedURL: "https://sample.invalid", title: "Page"))
        let container = SidebarItem(id: parent, parentID: nil, children: [current.id, page.id, home.id], tab: nil)
        let local = SidebarDocument(items: [container, current, page, home])
        let sent = PiNoteSyncFilter.omittingNotes(local)
        let data = String(decoding: try JSONEncoder().encode(sent), as: UTF8.self).lowercased()
        precondition(sent.items.count == 2 && sent.items[0].children == [page.id])
        precondition(!data.contains("pinote") && !data.contains("hidden title") && !data.contains("private pin"))
        let restored = PiNoteSyncFilter.restoringLocalNotes(in: sent, from: local)
        precondition(restored.items.first == container)
        precondition(restored.items.count == 4)
        let incoming = PiNoteSyncFilter.restoringLocalNotes(in: local, from: sent)
        precondition(incoming.items == sent.items)
        print("PASS  Local-only Notes, saved pin addresses, titles, sync input filtering and row restoration")
    }
}
