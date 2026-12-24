import AppKit

/// AppKit can offer Undo or formatted Paste when the source reports a lowercase letter
/// even though Shift was down. Normalize only the event used to match the menu. The
/// underlying event, page input, text composition and recorded bindings stay unchanged.
@MainActor final class PiEditMenu: NSMenu {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .option, .shift, .control, .function]) == [.command, .shift],
              let letter = event.charactersIgnoringModifiers, letter == "v" || letter == "z",
              let typed = event.characters, typed.lowercased() == letter,
              let match = NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow,
                  modifierFlags: event.modifierFlags, timestamp: event.timestamp, windowNumber: event.windowNumber,
                  context: nil, characters: typed, charactersIgnoringModifiers: letter.uppercased(),
                  isARepeat: event.isARepeat, keyCode: event.keyCode)
        else { return super.performKeyEquivalent(with: event) }
        return super.performKeyEquivalent(with: match)
    }
}
