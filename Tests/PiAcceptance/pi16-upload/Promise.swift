import AppKit

enum CraLog {
    static func note(_ text: String) { print(text) }
}

@main
struct Check {
    @MainActor static func main() {
        _ = NSApplication.shared
        // Never use the system drag board. This tests Pi's cleanup of a stale
        // NSFilePromiseProvider after a drop independently of Finder delivery.
        let board = NSPasteboard(name: .init("local.pi.synthetic.upload." + UUID().uuidString))
        defer { board.releaseGlobally() }
        guard DragPasteboardPromises.leaveStalePromise(board),
              DragPasteboardPromises.dropBeforeQuit(board),
              !DragPasteboardPromises.dropBeforeQuit(board) else { exit(5) }
        board.clearContents()
        board.setString("ordinary text", forType: .string)
        guard !DragPasteboardPromises.dropBeforeQuit(board),
              board.string(forType: .string) == "ordinary text" else { exit(6) }
        print("PASS Pi cleared a stale NSFilePromiseProvider once and kept other private pasteboard content")
    }
}
