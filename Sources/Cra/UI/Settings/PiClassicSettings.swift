import AppKit
import CraCore
import SwiftUI

/// The order and dimensions come from the 1.172.2 measurements in
/// docs/arc-reverse-engineering.md. Arc 1.177.0 still ships the Preferences
/// symbols and feature bundles, but their presence cannot establish geometry.
enum PiSettingsSection: String, CaseIterable, Identifiable {
    case account, general, profiles, max, links, shortcuts, icon, advanced
    var id: String { rawValue }

    /// Keep a single navigation model. Existing deep links and Settings search
    /// land on the same live controls in either layout.
    var places: [SettingsPlace] {
        switch self {
        case .account: return [.init(.sync)]
        case .general: return [.init(.general), .init(.previews), .init(.addressBar), .init(.sidebar), .init(.pages), .init(.commandBar)]
        case .profiles: return [.init(.profiles), .init(.containers)]
        case .max: return [.init(.max), .init(.agents)]
        case .links: return [.init(.views), .init(.behavior), .init(.newTabs)]
        case .shortcuts: return [.init(.shortcuts)]
        case .icon: return [.init(.appIcon)]
        case .advanced: return [.init(.environment), .init(.about), .init(.privacy), .init(.extensions), .init(.reports)]
        }
    }

    static func containing(_ place: SettingsPlace) -> Self {
        allCases.first { $0.places.contains(place) } ?? .advanced
    }

    func title(name: String) -> String {
        switch self {
        case .account: return name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "Pi"
        case .general: return L10n.tr("General")
        case .profiles: return L10n.tr("Profiles")
        case .max: return L10n.tr("Max")
        case .links: return L10n.tr("Links")
        case .shortcuts: return L10n.tr("Shortcuts")
        case .icon: return L10n.tr("Icon")
        case .advanced: return L10n.tr("Advanced")
        }
    }

    func symbol() -> String {
        switch self {
        case .account: return "person.crop.square.filled.and.at.rectangle"
        case .general: return "switch.2"
        case .profiles: return "person"
        case .max: return "sparkles"
        case .links: return "link"
        case .shortcuts: return "keyboard"
        case .icon: return "app"
        case .advanced: return "slider.horizontal.3"
        }
    }

    var width: CGFloat {
        switch self {
        case .shortcuts: return 63
        case .advanced: return 64
        default: return 55
        }
    }

    func title(for place: SettingsPlace, name: String) -> String {
        guard place != places.first else { return title(name: name) }
        return title(name: name) + " · " + (place.page?.title ?? place.tab.title(fullName: name))
    }

    func moved(_ delta: Int) -> Self {
        let sections = Self.allCases
        let index = sections.firstIndex(of: self) ?? 0
        return sections[(index + delta + sections.count) % sections.count]
    }
}

@MainActor
final class PiSettingsFrame {
    static let key = "PiClassicSettings"
    static func prefersClassic(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) == nil || defaults.bool(forKey: key)
    }

    static let classicSize = CGSize(width: 684, height: 650)
    private let expandedSize: CGSize
    private var expandedHeight: CGFloat
    private let width: NSLayoutConstraint
    private let fixedHeight: NSLayoutConstraint
    private weak var window: NSWindow?

    init(window: NSWindow, host: NSView, expanded: CGSize, classic: Bool) {
        self.window = window
        self.expandedSize = expanded
        self.expandedHeight = expanded.height
        width = host.widthAnchor.constraint(equalToConstant: classic ? Self.classicSize.width : expanded.width)
        fixedHeight = host.heightAnchor.constraint(equalToConstant: Self.classicSize.height)
        let minimum = host.heightAnchor.constraint(greaterThanOrEqualToConstant: expanded.height)
        NSLayoutConstraint.activate([width, minimum])
        fixedHeight.isActive = classic
        if classic { window.styleMask.remove(.resizable) }
        window.setContentSize(classic ? Self.classicSize : expanded)
    }

    /// A width change stays centred on the old window, pinned to its top.
    /// Restore the expanded height if a user had dragged that layout taller.
    func setClassic(_ on: Bool) {
        guard let window, fixedHeight.isActive != on else { return }
        let old = window.frame
        if on { expandedHeight = max(expandedSize.height, old.height) }
        let next = on ? Self.classicSize : CGSize(width: expandedSize.width, height: expandedHeight)
        if !on { window.styleMask.insert(.resizable) }
        width.constant = next.width
        fixedHeight.isActive = on
        if on { window.styleMask.remove(.resizable) }
        var target = CGRect(x: old.midX - next.width / 2, y: old.maxY - next.height, width: next.width, height: next.height)
        if let screen = window.screen {
            let area = screen.visibleFrame
            target.size.height = max(Self.classicSize.height, min(target.height, area.height))
            target.origin.x = max(area.minX, min(target.minX, area.maxX - target.width))
            target.origin.y = max(area.minY, min(old.maxY - target.height, area.maxY - target.height))
        }
        window.setFrame(target, display: true, animate: false)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.recalculateKeyViewLoop()
    }
}

/// Eight compact tabs. Extra Pi pages live in the menu beside the tab group,
/// never in a second set of controls that could diverge from Settings search.
struct PiClassicToolbar: View {
    let place: SettingsPlace
    let name: String
    var focusRequest = 0
    let select: (SettingsPlace) -> Void
    @FocusState private var focused: PiSettingsSection?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var current: PiSettingsSection { .containing(place) }

    static func paper(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(.displayP3, red: 31/255, green: 30/255, blue: 53/255) : .white
    }

    var body: some View {
        HStack(spacing: 1) {
            ForEach(PiSettingsSection.allCases) { section in
                tab(section)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 55, maxHeight: 55)
        .overlay(alignment: .trailing) {
            if current.places.count > 1 {
                Menu {
                    ForEach(current.places, id: \.self) { target in
                        Button {
                            select(target)
                        } label: {
                            let text = target.page?.title ?? target.tab.title(fullName: name)
                            if target == place { Label(text, systemImage: "checkmark") }
                            else { Text(text) }
                        }
                    }
                } label: {
                    Label("Pages", systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("More pages in \(current.title(name: name))")
                .help("Show all pages in this section")
                .padding(.trailing, 16)
            }
        }
        .onChange(of: current) { _, section in
            if focused != nil { focused = section }
        }
        .onChange(of: focusRequest) { _, _ in focused = current }
    }

    private func tab(_ section: PiSettingsSection) -> some View {
        let selected = section == current
        let text = section.title(name: name)
        let dark = scheme == .dark
        let strong = contrast == .increased
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button {
            select(section.places[0])
            focused = section
        } label: {
            VStack(spacing: 2) {
                Image(systemName: section.symbol())
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 24)
                Text(text).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.82)
                    .padding(.horizontal, 2)
            }
            .foregroundStyle(selected ? Color.accentColor : strong ? Color.primary : Color.secondary)
            .frame(width: section.width, height: 47)
            .background {
                if selected {
                    shape.fill(dark ? Color(.displayP3, red: 38/255, green: 37/255, blue: 65/255) : .white)
                        .overlay(shape.strokeBorder(strong ? Color.primary : Color.white.opacity(dark ? 0.12 : 1),
                                                    lineWidth: strong ? 2 : 1))
                        .shadow(color: .black.opacity(dark ? 0 : 0.12), radius: 6, y: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(section == .account ? "\(name) · Local Pi member card and sync" : text)
        .focusable()
        .focused($focused, equals: section)
        .onMoveCommand { direction in
            guard focused == section, direction == .left || direction == .right else { return }
            let target = section.moved(direction == .left ? -1 : 1)
            select(target.places[0])
            focused = target
        }
    }
}

struct PiSettingsLayoutMenu: View {
    let classic: Bool
    let choose: (Bool) -> Void

    var body: some View {
        Menu {
            Button { choose(true) } label: {
                Label("Arc-style · 8 sections", systemImage: classic ? "checkmark" : "rectangle.compress.vertical")
            }
            Button { choose(false) } label: {
                Label("Expanded · 10 sections", systemImage: classic ? "rectangle.expand.vertical" : "checkmark")
            }
        } label: {
            Label("Layout", systemImage: "rectangle.split.3x1")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Choose the layout of Settings")
        .accessibilityValue(classic ? "Arc-style" : "Expanded")
    }
}
