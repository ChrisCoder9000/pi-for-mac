import PDFKit

// Inspect the in-memory print output, without sending anything to a printer.
let log = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let tag = "Cra cdp Page.printToPDF → "
let replies = log.components(separatedBy: "\n").compactMap { line -> String? in
    guard let start = line.range(of: tag) else { return nil }
    return String(line[start.upperBound...])
}
precondition(replies.count == 2, "one PDF per pane")
let checkPanel = CommandLine.arguments.dropFirst(2).first == "--cancel"
if checkPanel {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
}
for (i, title) in ["Left", "Right"].enumerated() {
    let response = try JSONDecoder().decode([String: String].self, from: Data(replies[i].utf8))
    guard let data = response["data"].flatMap({ Data(base64Encoded: $0) }),
          let document = PDFDocument(data: data) else { fatalError("missing PDF for \(title)") }
    precondition(document.pageCount == i + 2)
    for index in 0..<document.pageCount {
        guard let page = document.page(at: index), let text = page.string else { fatalError("missing page") }
        let size = page.bounds(for: .mediaBox).size
        let labels = text.components(separatedBy: .newlines).filter { $0.contains("sheet") }
        precondition(labels == ["\(title) sheet \(index + 1)"], "wrong page or cross-pane content")
        precondition(abs(size.width - 420) < 3 && abs(size.height - 595) < 3, "expected A5")
    }
    print("PASS \(title) exported \(document.pageCount) ordered A5 sheets, \(data.count) bytes")
    if checkPanel {
        // A separate AppKit integration check. Exercise only the native
        // panel, never run the operation or submit a job.
        let settings = NSPrintInfo()
        settings.jobDisposition = .cancel
        guard let operation = document.printOperation(for: settings, scalingMode: .pageScaleNone, autoRotate: false)
        else { fatalError("cannot construct print operation") }
        var cancelled = false
        let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard NSApp.modalWindow != nil else { return }
                timer.invalidate()
                cancelled = true
                NSApp.stopModal(withCode: .cancel)
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        let result = operation.printPanel.runModal(with: operation.printInfo)
        timer.invalidate()
        precondition(cancelled && result == NSApplication.ModalResponse.cancel.rawValue)
        precondition(NSApp.modalWindow == nil)
        print("PASS standalone \(title) print panel cancelled with no remaining modal")
    }
}
