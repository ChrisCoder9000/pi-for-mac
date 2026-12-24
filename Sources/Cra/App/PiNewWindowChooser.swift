import AppKit
import SwiftUI

/// The historical chooser is optional. Its order is device-local and independent of shortcut remapping.
enum PiWindowChoice: String, CaseIterable, Identifiable {
    case regular, blank, incognito, little
    var id: String { rawValue }
    static let enabledKey = "piClassicNewWindow"
    static let orderKey = "piClassicWindowOrder"

    var action: String {
        switch self {
        case .regular: return "piDirectWindow"
        case .blank: return "newBlankWindow"
        case .incognito: return "newIncognitoWindow"
        case .little: return "newLittleWindow"
        }
    }

    var name: String {
        switch self {
        case .regular: return "New Window"
        case .blank: return "Blank Window"
        case .incognito: return "Incognito Window"
        case .little: return "Little Window"
        }
    }

    var detail: String {
        switch self {
        case .regular: return "Share your existing Spaces and sidebar."
        case .blank: return "Start with an independent sidebar."
        case .incognito: return "Browse in a private session."
        case .little: return "Open a compact window for one page."
        }
    }

    var symbol: String {
        switch self {
        case .regular: return "sidebar.left"
        case .blank: return "macwindow"
        case .incognito: return "eyeglasses"
        case .little: return "rectangle.inset.filled"
        }
    }

    static func ordered(_ ids: [String]) -> [Self] {
        var seen = Set<Self>()
        return (ids.compactMap(Self.init(rawValue:)) + allCases).filter { seen.insert($0).inserted }
    }

    static func moving(_ item: Self, by offset: Int, in current: [Self]) -> [Self] {
        guard let old = current.firstIndex(of: item), current.indices.contains(old + offset) else { return current }
        var result = current
        result.swapAt(old, old + offset)
        return result
    }
}

@MainActor
final class PiNewWindowChooser: NSPanel {
    private static var existing: PiNewWindowChooser?
    static var enabled: Bool { UserDefaults.standard.bool(forKey: PiWindowChoice.enabledKey) }

    static func present() {
        if let existing { existing.makeKeyAndOrderFront(nil); return }
        let panel = PiNewWindowChooser(contentRect: NSRect(x: 0, y: 0, width: 496, height: 416),
                                       styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "New Window"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.contentView = NSHostingView(rootView: PiWindowPicker(model: panel.model, panel: panel))
        panel.center()
        existing = panel
        panel.makeKeyAndOrderFront(nil)
    }

    @MainActor final class Model: ObservableObject {
        @Published var order = PiWindowChoice.ordered(UserDefaults.standard.stringArray(forKey: PiWindowChoice.orderKey) ?? [])
        @Published var index = 0

        func move(_ item: PiWindowChoice, by offset: Int) {
            order = PiWindowChoice.moving(item, by: offset, in: order)
            index = order.firstIndex(of: item) ?? 0
            UserDefaults.standard.set(order.map(\.id), forKey: PiWindowChoice.orderKey)
        }
    }
    private let model = Model()

    override var canBecomeKey: Bool { true }
    override func close() {
        Self.existing = nil
        super.close()
    }

    fileprivate func pick(_ choice: PiWindowChoice) {
        close()
        (NSApp.delegate as? AppDelegate)?.perform(choice.action)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            let count = model.order.count
            switch event.keyCode {
            case 53: close(); return
            case 36, 76: pick(model.order[model.index]); return
            case 125, 126:
                model.index = (model.index + (event.keyCode == 125 ? 1 : count - 1)) % count
                return
            default:
                if let key = event.charactersIgnoringModifiers, let n = Int(key), (1...count).contains(n) {
                    pick(model.order[n - 1]); return
                }
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
private struct PiWindowPicker: View {
    @ObservedObject var model: PiNewWindowChooser.Model
    weak var panel: PiNewWindowChooser?
    @AppStorage(PiWindowChoice.enabledKey) private var enabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a window").font(.title2.bold())
            Text("Use ↑ and ↓, then Return, or press a number. Use the arrows on the right to change the order.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                ForEach(Array(model.order.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 6) {
                        Button { panel?.pick(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol).frame(width: 26).font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name).fontWeight(.semibold)
                                    Text(item.detail).font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(model.index == index ? "Selected" : "")
                        moveButton(item, by: -1).disabled(index == 0)
                        moveButton(item, by: 1).disabled(index == model.order.count - 1)
                    }
                    .padding(.horizontal, 12).frame(height: 55)
                    .background(model.index == index ? Color.accentColor.opacity(0.15) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(model.index == index ? Color.accentColor : .clear))
                }
            }
            Divider()
            HStack {
                Toggle("Always show this chooser for New Window", isOn: $enabled)
                Spacer()
                Button("Cancel") { panel?.close() }
            }
        }.padding(20)
    }

    private func moveButton(_ item: PiWindowChoice, by offset: Int) -> some View {
        Button { model.move(item, by: offset) } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Move \(item.name) \(offset < 0 ? "up" : "down")")
    }
}
