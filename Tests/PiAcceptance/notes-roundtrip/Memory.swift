import Foundation

// Local stand-ins shadow the AppKit responder and pasteboard so the unmodified
// paste method cannot read or modify a live clipboard. No app, window or
// navigation engine is created. UndoManager stores edits in memory.
enum InputType { case rtf, html, string }
final class NSPasteboard {
    static let general = NSPasteboard()
    var rich: Data?
    var plain: String?
    var types: [InputType]? = nil
    func data(forType: InputType) -> Data? { rich }
    func string(forType: InputType) -> String? { plain }
}
class NSTextView: NSObject {
    private let manager = UndoManager()
    var undoManager: UndoManager? { manager }
    var changed: () -> Void = {}
    var string = ""
    var range = NSRange(location:0,length:0)
    func selectedRange() -> NSRange { range }
    func setSelectedRange(_ value: NSRange) { range = value }
    func breakUndoCoalescing() {}
    func paste(_ sender: Any?) {}
    func insertText(_ value: String, replacementRange: NSRange) {
        let previous = string, old = range
        let text = (string as NSString).replacingCharacters(in:replacementRange,with:value)
        apply(text, .init(location:replacementRange.location + value.utf16.count, length:0), before:previous, selection:old)
    }
    private func apply(_ value:String,_ after:NSRange,before:String,selection:NSRange) {
        manager.registerUndo(withTarget:self) { target in target.apply(before,selection,before:value,selection:after) }
        string = value
        range = after
        changed()
    }
    func step(_ change:() -> Void) {
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        change()
        manager.endUndoGrouping()
    }
}
final class NSButton:NSObject { let tag:Int; init(tag:Int){self.tag=tag; super.init()} }
final class Main {
    var isIncognito = false
    let focusedSpaceID = UUID(), windowID = UUID()
}
final class AppDelegate {
    var main: Main? = Main()
    let store = Store()
    final class Store {
        var current: UUID?
        var requests: [(String, UUID)] = []
        func profileID(space: UUID) -> UUID? { current }
        func createTab(url: String, window: UUID) -> Bool { requests.append((url,window)); return true }
    }
}
final class Editor: NSObject {
    let store: PiNoteStore
    var note: PiNote
    var title: (stringValue: String, reserved: Bool)
    let bodyView = PiNoteTextView()
    var dirty = false, failed = false, recovered = false
    var saveTimer: Timer?
    var reportTitle: ((String)->Void)?
    var visit: ((String)->Void)?
    var notice = ""
    init(_ store:PiNoteStore, _ note:PiNote) {
        self.store = store
        self.note = note
        self.title = (note.title,false)
        super.init()
        bodyView.string = note.body
        bodyView.changed = { [weak self] in self?.dirty = true }
        bodyView.pasteNotice = { [weak self] in self?.notice = $0 }
    }
    func message(_ text:String,warning:Bool = false) { precondition(!warning,text) }
    func reloadIfChanged() { fatalError("unexpected concurrent edit") }
    func showSource() {}
}
