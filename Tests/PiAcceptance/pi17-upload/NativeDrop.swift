import AppKit
import UniformTypeIdentifiers

enum CraLog {
    static func note(_ text: String) { print(text) }
}

@MainActor enum EmbeddedPages {
    static func webContentsView(in view: NSView) -> NSView? { view }
}

/// Real NSDraggingDestination methods on hidden views. Only the test recipient
/// changes. PageFileDrop, NSFilePromiseProvider, the board and lazy data are real.
final class Recipient: NSView {
    var accept = true
    var started = 0, finished = 0
    var received: [Data] = []
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let board = sender.draggingPasteboard
        precondition(board.name != .general && board.name != .drag)
        precondition(board.types?.contains(DragPasteboardPromises.promiseID) == true)
        precondition(board.types?.contains(.fileURL) == false)
        let receivers = board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
        precondition(receivers?.count == 1 && receivers?.first?.fileTypes == [UTType.png.identifier])
        started += 1
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accept }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        guard let data = board.data(forType: .png) else { return false }
        received.append(data)
        return true
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { finished += 1 }
}

@main @MainActor enum NativeDrop {
    private final class PromiseSource: NSObject, NSFilePromiseProviderDelegate {
        let marker: String
        init(_ marker: String) { self.marker = marker }

        @objc func pasteboard(_ sender: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
            guard type == .png else { return }
            precondition(marker != "Rejected", "A rejected drop requested the bytes")
            // Distinct one-pixel PNGs, blue and orange.
            let pixel = marker == "North"
                ? "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNg6PgPAAITAYhlp1sPAAAAAElFTkSuQmCC"
                : "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP438EAAAQRAYhxoDirAAAAAElFTkSuQmCC"
            guard let bytes = Data(base64Encoded: pixel) else { return }
            if sender.setData(bytes, forType: type) { CraLog.note("dropPromise: supplied \(marker) PNG") }
        }

        func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String { "Pi.png" }
        func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                 completionHandler: @escaping (Error?) -> Void) {
            // The test must never write an external file.
            completionHandler(CocoaError(.userCancelled))
        }
    }

    static func main() {
        guard ProcessInfo.processInfo.environment["CRA_COMMAND_FILE"] != nil else { exit(2) }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let windows = (0..<3).map { _ in
            NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 640, height: 480),
                     styleMask: .borderless, backing: .buffered, defer: false)
        }
        let views = windows.map { window in
            window.isReleasedWhenClosed = false
            let recipient = Recipient(frame: window.contentView!.bounds)
            window.contentView = recipient
            return recipient
        }
        defer { windows.forEach { $0.close() } }
        views[2].accept = false
        let sources = ["North", "South", "Rejected"].map(PromiseSource.init)
        defer { withExtendedLifetime(sources) {} } // The promise delegate is weak.
        for (view, source) in zip(views, sources) {
            PageFileDrop.simulate(on: view) { board in
                let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: source)
                guard board.writeObjects([provider]) else { return false }
                board.addTypes([.png], owner: source)
                return true
            }
        }
        precondition(views.allSatisfy { $0.started == 1 && $0.received.isEmpty })
        let timeout = Date().addingTimeInterval(3)
        while views.contains(where: { $0.finished == 0 }) && Date() < timeout {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        precondition(views.allSatisfy { $0.finished == 1 })
        for i in [0, 1] {
            precondition(views[i].received.count == 1)
            let image = NSBitmapImageRep(data: views[i].received[0])!
            precondition(image.pixelsWide == 1 && image.pixelsHigh == 1)
            let pixel = image.colorAt(x: 0, y: 0)!.usingColorSpace(.sRGB)!
            precondition(i == 0 ? pixel.blueComponent > 0.9 : pixel.redComponent > 0.9)
        }
        precondition(views[2].received.isEmpty)
        print("PASS concurrent private promises delivered distinct bytes to two targets and skipped a rejected drop")
        precondition(DragPasteboardPromises.leaveStalePromise())
        precondition(DragPasteboardPromises.dropBeforeQuit())
        precondition(!DragPasteboardPromises.dropBeforeQuit())
        print("PASS stale provider cleared exactly once on the isolated default board")
    }
}
