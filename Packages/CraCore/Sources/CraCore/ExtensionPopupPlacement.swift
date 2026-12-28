import CoreGraphics
import Foundation

/// How long Cra watches for an extension popup's window to frame it under its button (ExtensionActions,
/// Arc's BrowserExtensionWindow). Chrome shows a popup only once its page has loaded, and until Cra finds that
/// window it isn't framed: found too late, it stays where Chrome put it, under a toolbar nobody sees.
public enum ExtensionPopupPlacement {
    /// There is one presenter. A timer or a trigger reply from an old request
    /// must never consume the window or clear the state of a newer one.
    public struct Watch {
        public enum Owner: Equatable {
            case toolbar(Int)
            case automatic(String)
        }

        public private(set) var owner: Owner?
        public private(set) var target: String?
        private var extensionID: String?

        public init() {}

        public mutating func begin(action: Int, extensionID: String) {
            owner = .toolbar(action)
            self.extensionID = extensionID
            target = nil
        }

        /// Pair a target with its own toolbar press only. An unrelated popup
        /// uses its normal shortcut anchor, never the toolbar press's anchor.
        public mutating func attach(target: String, extensionID: String) -> Bool {
            guard case .toolbar = owner, self.extensionID == extensionID, self.target == nil else { return false }
            self.target = target
            return true
        }

        public mutating func beginAutomatic(target: String) {
            owner = .automatic(target)
            self.target = target
            extensionID = nil
        }

        @discardableResult
        public mutating func finish(_ request: Owner) -> Bool {
            guard owner == request else { return false }
            self = Self()
            return true
        }

        public mutating func closed(target: String) -> Bool {
            guard let owner, self.target == target else { return false }
            return finish(owner)
        }
    }

    /// No popup page yet: an action without a popup (chrome.action.onClicked) never shows one, so Cra stops
    /// looking soon, and a popup from another extension's shortcut can be placed again.
    public static let withoutPage: TimeInterval = 3
    /// A popup page that is still loading: 1Password's, opened by chrome.action.openPopup() as its app unlocks,
    /// loads the vault it just unlocked first, and showed after the 3 s were up. 1Password waits 30 s for the unlock.
    public static let whilePageLoads: TimeInterval = 30

    /// Whether to keep looking `elapsed` seconds after the action ran or the popup's page appeared. `pageLoading`:
    /// a page for the popup exists, not shown yet and not closed.
    public static func keepsLooking(elapsed: TimeInterval, pageLoading: Bool) -> Bool {
        elapsed < (pageLoading ? whilePageLoads : withoutPage)
    }

    /// Whether the browser window `frame` (screen points) is the one a popup's `anchor` hangs from, its edges
    /// included. The anchor is the page card's top right; in full screen with the sidebar and the toolbar hidden the
    /// card reaches the window's top edge, which `CGRect.contains` leaves out, and the popup was never framed (#1582).
    public static func window(_ frame: CGRect, holds anchor: CGPoint) -> Bool {
        anchor.x >= frame.minX && anchor.x <= frame.maxX && anchor.y >= frame.minY && anchor.y <= frame.maxY
    }

    /// Whether the page's window or one it floats over holds `anchor`: `frames` is the page's own window first, then
    /// each parent in turn. A Peek's card is a window over its browser window, and a pin in the sidebar's address field
    /// runs on the Peek's page with its popup under the pin, outside the card: checked against the card alone, the
    /// popup was never framed and stayed where Chrome put it, over the card, until a click elsewhere left it behind (#1975).
    public static func windows(_ frames: [CGRect], hold anchor: CGPoint) -> Bool {
        frames.contains { window($0, holds: anchor) }
    }
}
