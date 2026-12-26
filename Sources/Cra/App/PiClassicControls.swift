import AppKit
import SwiftUI
import Observation

/// The indicators are Pi-local options. Nothing about the visited tab is written here.
/// The original Arc release notes describe a subtle favicon highlight and a right-edge
/// Split button but give no dimensions, so Pi uses its own contrast and sizing.
@MainActor @Observable
final class PiClassicControls {
    static let shared = PiClassicControls()
    private let defaults: UserDefaults
    private static let indicatorKey = "piClassicRecentIndicator"
    private static let splitKey = "piClassicEdgeSplit"
    var recent: Bool { didSet { defaults.set(recent, forKey: Self.indicatorKey) } }
    var edgeSplit: Bool { didSet { defaults.set(edgeSplit, forKey: Self.splitKey) } }
    private(set) var highContrast = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recent = defaults.bool(forKey: Self.indicatorKey)
        edgeSplit = defaults.bool(forKey: Self.splitKey)
        highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(contrastChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @objc private func contrastChanged() {
        highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    /// The window's first previously shown tab is the only candidate. Do not silently
    /// skip past an archived tab, an inactive Space or a tab from another window.
    func previous(_ recentIDs: @autoclosure () -> [UUID], current: UUID?, inFocusedSpace: Bool) -> UUID? {
        guard recent, inFocusedSpace, let current, let id = recentIDs().first, id != current else { return nil }
        return id
    }

    enum Mark: Equatable { case off, regular, strong }
    func mark(_ id: UUID, previous: UUID?) -> Mark {
        guard previous == id else { return .off }
        return highContrast ? .strong : .regular
    }

    private static let names: [String: [String]] = [
            "recentTab": ["tab switcher forward", "previously visited tab", "recent tab indicator", "last visited tab", "previous tab icon"],
            "addSplitView": ["new split", "split screen", "right edge split", "classic split"],
            "piNewWindowChooser": ["classic window chooser", "new window menu"],
            "newLittleWindow": ["little arc", "new little arc window"],
            "closeTab": ["archive tab"], "editURL": ["address bar"], "copyURL": ["copy current url"],
            "settings": ["preferences"], "showArchive": ["archived tabs"], "openLibrary": ["view library"],
            "piShortcutImport": ["shortcut import", "restore keyboard shortcuts", "link gestures", "arc gestures",
                                 "shift click", "option command click", "peek preferences", "storablekeybindings"],
            "piNewNoteSplit": ["new note in split", "new note (in split)"],
            "revealTab": ["reveal current tab"], "clearToday": ["clear unpinned tabs"],
            "recentTabBackward": ["tab switcher backward"], "newBlankWindow": ["new blank window"],
            "newIncognitoWindow": ["new private window"], "toggleSidebar": ["show/hide sidebar"],
            "toggleToolbar": ["show/hide toolbar"]
    ]

    /// The Find step / Group chord has a context-specific dispatcher. Hide the warning
    /// only while that pair is the complete owner set. A third owner is a real conflict.
    static func conflicts(_ actions: [KeyAction]) -> ShortcutConflicts {
        var owners: [KeyChord: Set<String>] = [:]
        for action in actions {
            for chord in action.shortcuts { owners[chord, default: []].insert(action.id) }
        }
        let contextIDs = SharedShortcut.findStepActions.union(["newGroupWithTab"])
        return ShortcutConflicts(actions.map { action in
            let keys = action.shortcuts.filter { chord in
                guard let ids = owners[chord], ids.count == 2, ids.contains("newGroupWithTab") else { return true }
                return !ids.isSubset(of: contextIDs)
            }
            return (action.id, L10n.lookup(action.name), keys)
        })
    }

    static func matches(_ query: String, action: KeyAction) -> Bool {
        if ShortcutSearch.matches(query, name: action.name, shortcuts: action.shortcuts) { return true }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if action.triggers.contains(where: { $0.localizedCaseInsensitiveContains(q) }) { return true }
        if names[action.id]?.contains(where: { $0.contains(q) }) == true { return true }
        return PiShortcutFile.aliases.contains { alias, target in
            target == action.id && alias.localizedCaseInsensitiveContains(q)
        }
    }
}

/// A non-interactive ring outside the favicon. The icon, its current tint, and any
/// ongoing agent or unread indicators remain independent. No extra hit-test surface.
@MainActor
final class PiClassicIconRing: CALayer {
    override init() {
        super.init()
        cornerCurve = .continuous
        masksToBounds = false
        zPosition = 3
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    func display(_ mark: PiClassicControls.Mark, dark: Bool, bounds: CGRect) {
        let strong = mark == .strong
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ink = dark ? NSColor.white : .black
        frame = bounds.insetBy(dx: -3, dy: -3)
        cornerRadius = min(7, frame.height * 0.3)
        borderWidth = strong ? 2 : 1.5
        borderColor = ink.withAlphaComponent(strong ? 0.95 : dark ? 0.57 : 0.4).cgColor
        shadowOpacity = strong ? 1 : 0
        shadowColor = (dark ? NSColor.black : NSColor.white).cgColor
        shadowOffset = .zero
        shadowRadius = 1
        CATransaction.commit()
    }
}

/// Uses the same local split action as the sidebar + menu. No mouse monitor, global
/// shortcut or key-view change. Only enabled windows add a visible control.
@MainActor
final class PiClassicSplitButton: NSButton {
    private let controls: PiClassicControls
    private var allowed: () -> Bool = { false }
    private var open: () -> Void = {}
    private var available = false
    private var fullscreen = false

    init(controls: PiClassicControls, allowed: @escaping () -> Bool, open: @escaping () -> Void) {
        self.controls = controls
        super.init(frame: .zero)
        self.allowed = allowed
        self.open = open
        isHidden = true
        bezelStyle = .circular
        let splitLabel = L10n.tr("New Split")
        image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: splitLabel)
        imagePosition = .imageOnly
        imageScaling = .scaleProportionallyDown
        controlSize = .regular
        toolTip = splitLabel
        setAccessibilityLabel(splitLabel)
        target = self
        action = #selector(createSplit)
        observe()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func observe() {
        available = withObservationTracking {
            controls.edgeSplit && allowed()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        isHidden = !available || fullscreen
        superview?.needsLayout = true
    }

    @objc private func createSplit() {
        guard controls.edgeSplit, !fullscreen, allowed() else { return }
        open()
    }

    static func placement(in bounds: CGRect) -> CGRect {
        CGRect(x: max(bounds.minX, bounds.maxX - 33), y: (bounds.midY - 15).rounded(), width: 30, height: 30)
    }

    func place(in bounds: NSRect, fullscreen: Bool) {
        self.fullscreen = fullscreen
        isHidden = !available || fullscreen
        guard !isHidden else { return }
        let next = Self.placement(in: bounds)
        if frame != next { frame = next }
    }
}

@MainActor
struct PiClassicControlsPanel: View {
    @Bindable var controls = PiClassicControls.shared
    private let bindings = KeyBindingRegistry.shared
    private func keys(_ action: String) -> String {
        let all = bindings.action(action)?.shortcuts.map(\.display) ?? []
        return all.isEmpty ? "No shortcut" : all.joined(separator: " or ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Classic sidebar controls").font(.headline)
            Toggle("Highlight the last visited tab’s icon", isOn: $controls.recent)
            Text("Switch to a Recent Tab · \(keys("recentTab"))")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            Toggle("Show New Split on the right edge", isOn: $controls.edgeSplit)
            Text("Add Split View · \(keys("addSplitView"))")
                .font(.callout).foregroundStyle(.secondary)
            Text("You can also choose New Split from the sidebar’s + menu.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
        }.padding(16).frame(width: 336, alignment: .leading)
    }
}
