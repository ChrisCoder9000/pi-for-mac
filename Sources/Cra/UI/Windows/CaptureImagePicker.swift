import AppKit

/// An individual capture owns the picker through dismissal or the chosen
/// service's callback. Share the selected pixels in memory, without staging
/// files or including page addresses, the full screenshot or the clipboard.
@MainActor
final class CaptureImagePicker: NSObject, NSSharingServicePickerDelegate, NSSharingServiceDelegate {
    private weak var window: NSWindow?
    private var picker: NSSharingServicePicker?
    private var completion: ((Bool) -> Void)?

    func present(_ png: Data, over window: NSWindow, done: @escaping (Bool) -> Void) {
        guard completion == nil, window.isVisible, let view = window.contentView,
              let image = NSImage(data: png), image.isValid else { done(false); return }
        let picker = NSSharingServicePicker(items: [image])
        self.window = window
        self.picker = picker
        completion = done
        picker.delegate = self
        let button = view.viewWithIdentifier("pi.capture.share")
        let anchor = button.map { view.convert($0.bounds, from: $0) } ??
            NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
    }

    /// The capture can be closed while its picker is still open.
    func close() { finish(true, dismiss: true) }

    private func finish(_ ok: Bool, dismiss: Bool = false) {
        guard let done = completion else { return }
        completion = nil
        picker?.delegate = nil
        if dismiss { picker?.close() }
        picker = nil
        window = nil
        done(ok)
    }

    nonisolated func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if service == nil { MainActor.assumeIsolated { finish(true) } }
    }

    nonisolated func sharingServicePicker(_ picker: NSSharingServicePicker,
                                          delegateFor service: NSSharingService) -> (any NSSharingServiceDelegate)? {
        self
    }

    nonisolated func sharingService(_ service: NSSharingService, sourceWindowForShareItems items: [Any],
                                    sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
        MainActor.assumeIsolated { window }
    }

    nonisolated func sharingService(_ service: NSSharingService, didShareItems items: [Any]) {
        MainActor.assumeIsolated { finish(true) }
    }

    nonisolated func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let cancelled = (error as NSError).domain == NSCocoaErrorDomain &&
            (error as NSError).code == NSUserCancelledError
        MainActor.assumeIsolated { finish(cancelled) }
    }
}

private extension NSView {
    func viewWithIdentifier(_ name: String) -> NSView? {
        if identifier?.rawValue == name { return self }
        for child in subviews {
            if let found = child.viewWithIdentifier(name) { return found }
        }
        return nil
    }
}
