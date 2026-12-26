import AppKit
import SwiftUI

/// The picker receives exactly the reviewed content. No caption, link metadata
/// or invitation is added. Cancelling leaves the review open for another try.
struct PiReviewedShareButton: NSViewRepresentable {
    enum Item: Equatable {
        case image(NSImage)
        case text(String)

        var value: Any {
            switch self {
            case .image(let image): return image
            case .text(let text): return text
            }
        }
    }

    let title: String
    let item: Item

    func makeNSView(context: Context) -> Control {
        let button = Control(title: title, target: nil, action: #selector(Control.share))
        button.target = button
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.imageScaling = .scaleProportionallyDown
        return button
    }

    func updateNSView(_ button: Control, context: Context) {
        button.title = title
        if button.item != item {
            button.dismiss()
            button.item = item
        }
    }

    static func dismantleNSView(_ button: Control, coordinator: ()) {
        button.dismiss()
    }

    final class Control: NSButton, NSSharingServicePickerDelegate {
        var item: Item?
        private(set) var picker: NSSharingServicePicker?

        @objc func share() {
            guard let item, window?.isVisible == true, picker == nil else { return }
            let picker = NSSharingServicePicker(items: [item.value])
            self.picker = picker
            picker.delegate = self
            picker.show(relativeTo: bounds, of: self, preferredEdge: isFlipped ? .maxY : .minY)
        }

        func dismiss() {
            picker?.close()
            picker = nil
        }

        func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
            if self.picker === picker { self.picker = nil }
        }
    }
}
