import AppKit
import SwiftUI
import CraCore

/// Native Settings controls with a fixed, fictitious member and synthetic toggles.
private struct SampleSettings: View {
    let section: PiSettingsSection
    let scheme: ColorScheme
    private let name = "Mira Sample"
    var body: some View {
        VStack(spacing: 0) {
            Text(section.title(name: name)).font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                .overlay(alignment: .trailing) {
                    PiSettingsLayoutMenu(classic: true) { _ in }.padding(.trailing, 43)
                }
            PiClassicToolbar(place: section.places[0], name: name) { _ in }
            Rectangle().fill(Color(nsColor: SettingsPalette.tabLine)).frame(height: 1)
            if section == .account {
                HStack(alignment: .top, spacing: 34) {
                    MemberCardFace(card: MemberCard(fullName: name, since: Date(timeIntervalSince1970: 1704096000),
                                                    now: Date(timeIntervalSince1970: 1784116800)))
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    VStack(alignment: .leading, spacing: 15) {
                        SettingsHeader("Sync")
                        SettingsCard {
                            SettingsTileRow("Sync with iCloud", symbol: "icloud.fill", tile: .blue, isOn: .constant(false))
                        }
                        SettingsFootnote("Synthetic preview. No account is connected.")
                    }
                }.padding(.horizontal, 34).padding(.top, 28)
            } else {
                SettingsCard {
                    SettingsTileRow("Play Pi sound effects", symbol: "speaker.wave.2.fill", tile: .blue, isOn: .constant(true))
                    SettingsCardDivider()
                    SettingsTileRow("Show launch animation", symbol: "sparkles", tile: .blue, isOn: .constant(false))
                    SettingsCardDivider()
                    SettingsTileRow("Haptic feedback when reordering tabs", symbol: "hand.tap.fill", tile: .blue, isOn: .constant(true))
                }.padding(.horizontal, SettingsMetrics.paneInset).padding(.top, SettingsMetrics.paneTop)
            }
            Spacer(minLength: 0)
            Text("Pi   ·   Synthetic Settings preview").font(.caption).foregroundStyle(.secondary).padding(20)
        }.frame(width: 684, height: 650).background(PiClassicToolbar.paper(scheme))
         .environment(\.colorScheme, scheme)
    }
}

@main
struct PiClassicSettingsTests {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let defaults = UserDefaults(suiteName: "synthetic-pi-" + UUID().uuidString)!
        precondition(PiSettingsFrame.prefersClassic(in: defaults))
        defaults.set(false, forKey: PiSettingsFrame.key)
        precondition(!PiSettingsFrame.prefersClassic(in: defaults))
        defaults.set(true, forKey: PiSettingsFrame.key)
        precondition(PiSettingsFrame.prefersClassic(in: defaults))
        defaults.removeObject(forKey: PiSettingsFrame.key)
        let sections = PiSettingsSection.allCases
        let actual = sections.flatMap(\.places)
        let expected = SettingsTab.allCases.flatMap { tab in
            tab.pages.isEmpty ? [SettingsPlace(tab)] : tab.pages.map { SettingsPlace($0) }
        }
        precondition(sections.map(\.rawValue) == ["account","general","profiles","max","links","shortcuts","icon","advanced"])
        precondition(Set(actual) == Set(expected) && actual.count == expected.count)
        for section in sections {
            precondition(!section.places.isEmpty && section.moved(1).moved(-1) == section)
            precondition(NSImage(systemSymbolName: section.symbol(), accessibilityDescription: nil) != nil)
            for place in section.places { precondition(PiSettingsSection.containing(place) == section) }
        }
        precondition(PiSettingsSection.account.title(name: "  Mira Sample") == "Mira")
        precondition(PiSettingsSection.account.title(name: "") == "Pi")
        print("PASS 8 sections, \(actual.count) unique destinations, navigation, symbols, defaults")
        let expanded = SettingsMetrics.windowSize
        let win = NSWindow(contentRect: CGRect(origin: .zero, size: expanded),
                           styleMask: [.titled,.closable,.resizable,.fullSizeContentView], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: Color.clear)
        host.sizingOptions = []
        win.contentViewController = host
        let layout = PiSettingsFrame(window: win, host: host.view, expanded: expanded, classic: true)
        for classic in [true,false,true,false] {
            layout.setClassic(classic)
            win.layoutIfNeeded()
            precondition(win.frame.size == (classic ? PiSettingsFrame.classicSize : expanded), "Unexpected \(win.frame)")
            precondition(win.styleMask.contains(.resizable) != classic)
        }
        print("PASS native 684 × 650 fixed and 864 × 650 resizable, round trip")
        for (section, scheme) in [(PiSettingsSection.account, ColorScheme.light), (.advanced, .dark)] {
            let frame = CGRect(origin: .zero, size: PiSettingsFrame.classicSize)
            let sample = SampleSettings(section: section, scheme: scheme)
            let view = NSHostingView(rootView: sample)
            let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            precondition(view.bounds.size == frame.size)
            let file = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(section.rawValue + ".png")
            try bitmap.representation(using: .png, properties: [:])!.write(to: file)
            print("PASS synthetic \(section.rawValue) offscreen render \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
        }
    }
}
