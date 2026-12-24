import Foundation
enum AppPaths { static let supportDir = URL(fileURLWithPath:ProcessInfo.processInfo.environment["PI_DATA_DIR"]!) }
class PiNoteBrowser { func refreshLibrary() {} }
class MainWindowController {
    var isIncognito = false, selectedTabID:UUID? = UUID()
    let focusedSpaceID = UUID(), windowID = UUID()
    var currentBrowser: Any? = nil
    var notices = [String]()
    func showToast(_ value:String) { notices.append(value) }
    func refresh() {}
}
class AppDelegate {
    var main: MainWindowController? = MainWindowController()
    var store = Store()
}
class Store {
    struct Tab {
        struct Content { let url:String }
        let tab: Content?
        let id = UUID()
    }
    let splitPaneLimit = 4
    var rows = [Tab]()
    var anchor: UUID?
    var count = 1
    var selected: UUID?
    func profileID(space: UUID) -> UUID? { nil }
    func profilePath(item: UUID) -> String? { nil }
    func profilePath(space: UUID) -> String? { nil }
    func visibleTabs(in space:UUID) -> [Tab] { rows }
    func selectTab(_ id:UUID,window:UUID) { selected = id }
    func paneTabIDs(for id:UUID) -> [UUID] { Array(repeating:id,count:count) }
    func addEmptyPane(nextTo id:UUID,url:String,title:String,window:UUID) -> Tab? {
        anchor = id
        return createTab(url:url,title:title,select:true,window:window)
    }
    func createTab(url:String,title:String,select:Bool,window:UUID) -> Tab {
        let row = Tab(tab:.init(url:url))
        rows.append(row)
        if select { selected = row.id }
        return row
    }
}
@main enum SplitCheck {
    static func main() throws {
        let app = AppDelegate()
        PiNotes.application = app
        let store = PiNoteStore(root:AppPaths.supportDir,profile:nil)
        let main = app.main!
        if CommandLine.arguments.last == "create" {
            for id in ["piNewNote","piNewNoteSplit"] {
                main.selectedTabID = UUID()
                let page = main.selectedTabID
                PiNotes.send(id)
                let row = app.store.rows.last!
                precondition(app.store.anchor == (id == "piNewNoteSplit" ? page : nil))
                let note = try store.load(PiNote.id(at:row.tab!.url)!).note
                _ = try store.save(note,title:id,body:id + " persisted")
                main.selectedTabID = nil
                app.store.rows = []
            }
            main.selectedTabID = UUID()
            app.store.count = 4
            PiNotes.send("piNewNoteSplit")
            precondition(main.notices.last == "Cannot Add New Pane")
            main.isIncognito = true
            PiNotes.send("piNewNote")
            precondition(main.notices.last == "Open Notes in a regular window")
            print("PASS C03 — production standalone and split creation dispatcher, correct anchor, full and private guards")
        } else {
            let reopened = try store.index().entries
            precondition(reopened.count == 2)
            for note in reopened {
                precondition(note.body == note.title + " persisted")
                PiNotes.reopen(note)
                let row = app.store.rows.last!
                PiNotes.reopen(note)
                precondition(app.store.selected == row.id && row.tab?.url == note.url)
            }
            precondition(app.store.rows.count == 2)
            print("PASS C03 — both notes reopened once each after process restart with no original page and unchanged text")
        }
    }
}
