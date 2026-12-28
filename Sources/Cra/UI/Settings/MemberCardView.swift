import AppKit
import SwiftUI

/// Settings' first tab, laid out as Arc 1.172.2's Account tab (Victor, 12 Nov 2026): the default-browser banner over
/// the window, the member card on the left with Share, Save and Copy under it, and on the right the cards: Sync where
/// Arc has the account and Sync Sidebar, then "Share Cra with a Friend" where Arc has "Gift Arc to a Friend".
struct SyncPane: View {
    @Bindable var nav: SettingsNavigation
    let actions: SettingsActions
    private let system = SystemIntegration.shared

    var body: some View {
        SettingsScrollView {
            VStack(spacing: 0) {
                if !system.isDefaultBrowser {
                    DefaultBrowserBanner(prompting: system.isPromptingDefault) {
                        Task { await system.makeDefaultBrowser() }
                    }
                    .padding(.top, 14)
                }
                HStack(alignment: .top, spacing: 34) {
                    MemberCardColumn()
                        .frame(width: MemberCardFace.size.width)
                    VStack(alignment: .leading, spacing: 0) {
                        SyncSection()
                        ShareCraCard(presented: nav.sharing) { nav.sharing = true }.padding(.top, 20)
                        // Bringing your data in and taking it out, beside sync (Pacct's mockups, 11 Dec 2026; it was at the
                        // foot of Advanced).
                        YourDataSection(actions: actions).padding(.top, 20)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, 34)
            .padding(.bottom, SettingsMetrics.paneBottom)
        }
        .scrollIndicators(.automatic)
        .onAppear { system.refreshSoon() }
        .sheet(isPresented: $nav.sharing) { ShareCraSheet() }
    }
}

/// Your data: import from another browser, and the two exports (bookmarks, and Arc 1.176's Export Data).
private struct YourDataSection: View {
    let actions: SettingsActions
    @Environment(SidebarStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader("Your data")
            SettingsFeatureCard {
                SettingsPlainRow("Import from another browser",
                                 detail: importDetail,
                                 trailing: { Button(L10n.tr("Import…")) { actions.importData() } })
                SettingsCardDivider()
                SettingsPlainRow("Export spaces and pinned tabs",
                                 detail: "Save a bookmarks file.",
                                 trailing: { Button(L10n.tr("Export…")) { SidebarExport.run(store, in: NSApp.keyWindow) } })
                SettingsCardDivider()
                // Arc 1.176's Export Data (GitHub #1200).
                SettingsPlainRow("Export spaces and tabs as text",
                                 detail: "Save all Spaces as Markdown.",
                                 trailing: { Button(L10n.tr("Export Data")) { SidebarExport.runDataExport(store, in: NSApp.keyWindow) } })
            }
        }
    }

    private var importDetail: String {
        L10n.tr("Preview before importing.")
    }
}

/// Arc's "Arc isn't your default browser." pill with its blue "Make Arc your default" button.
private struct DefaultBrowserBanner: View {
    let prompting: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    // MakeDefaultViewBackgroundColor in the Arc 1.177 preferences palette.
    private var background: Color {
        scheme == .dark ? Color(.sRGB, red: 101 / 255, green: 96 / 255, blue: 104 / 255) : .white
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(L10n.tr("Cra isn’t your default browser.")).font(.system(size: 13))
            Button(action: action) {
                Label(prompting ? L10n.tr("Confirm in the Dialog…") : L10n.tr("Make Cra your default"), systemImage: "heart.fill")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color.settingsAccent))
            }
            .buttonStyle(.plain)
            .disabled(prompting)
        }
        .padding(.leading, 16).padding(.trailing, 6).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(background))
    }
}

// MARK: - The card

struct MemberCardSharePreview: View {
    let image: NSImage
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 180, height: 270)
            Text("Anyone with this image can see the displayed name and date. Sharing it does not invite anyone to Pi.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                PiReviewedShareButton(title: "Share image…", item: .image(image))
            }.buttonStyle(.bordered)
        }.frame(width: 270).padding(18)
    }
}

/// The card and Arc's three buttons under it: share it, save it as a picture, copy it. The card turns toward the
/// pointer and lights its art there, as Arc's does (MemberCardTilt); the buttons and the picture they make stay flat.
private struct MemberCardColumn: View {
    @Environment(SidebarStore.self) private var store
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var copied = false
    @State private var showingPreview = false
    @State private var showingNameEditor = false

    private var card: MemberCard {
        let c = MemberCard(fullName: store.memberFullName, since: Self.joined, now: Date())
        MemberCardHover.shared.name = c.name
        return c
    }

    /// The day Cra's data folder was made: the first time Cra ran on this Mac with this profile.
    private static var joined: Date {
        (try? AppPaths.supportDir.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
    }

    var body: some View {
        let card = card
        VStack(spacing: 18) {
            TiltingMemberCard(card: card)
            HStack(spacing: 34) {
                if let image = Self.render(card) {
                    Button { showingPreview = true } label: { Image(systemName: "square.and.arrow.up") }
                        .help("Preview and share your card")
                        .accessibilityLabel("Preview and share your card")
                        .popover(isPresented: $showingPreview) {
                            MemberCardSharePreview(image: image) { showingPreview = false }
                        }
                }
                Button { save(card) } label: { Image(systemName: "square.and.arrow.down") }
                    .help(L10n.tr("Save your card as a picture"))
                    .accessibilityLabel(L10n.tr("Save your card as a picture"))
                Button { copy(card) } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                    .help(L10n.tr("Copy your card"))
                    .accessibilityLabel(L10n.tr("Copy your card"))
                // Discussion #1585: a name of your own for the card, outside the card with the other actions.
                Button { showingNameEditor = true } label: { Image(systemName: "pencil") }
                    .help(L10n.tr("Edit the name on your card"))
                    .accessibilityLabel(L10n.tr("Edit the name on your card"))
                    .popover(isPresented: $showingNameEditor) {
                        MemberNameEditor(name: Binding(get: { store.settings.memberName },
                                                       set: { store.settings.memberName = $0 }),
                                         showing: $showingNameEditor)
                    }
            }
            .buttonStyle(.plain)
            .font(.system(size: 16))
            // Arc uses the same gray for the card actions in both appearances.
            .foregroundStyle(contrast == .increased ? Color.primary : Color(.sRGB, white: 111 / 255))
        }
    }

    @MainActor static func render(_ card: MemberCard) -> NSImage? {
        MemberCardHover.shared.pictures += 1
        let renderer = ImageRenderer(content: MemberCardFace(card: card).environment(\.colorScheme, .light))
        renderer.scale = 2
        return renderer.nsImage
    }

    private func save(_ card: MemberCard) {
        guard let image = Self.render(card), let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "My Pi Card.png"
        panel.allowedContentTypes = [.png]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? png.write(to: url)
    }

    private func copy(_ card: MemberCard) {
        guard let image = Self.render(card) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        copied = true
        Task { try? await Task.sleep(for: .seconds(2)); copied = false }
    }
}

/// A small editor for the name on the card: Done trims it, "Reset" clears it, and an empty name
/// means the macOS name too (Discussion #1585).
private struct MemberNameEditor: View {
    @Binding var name: String?
    @Binding var showing: Bool
    @State private var draft: String
    private let macName = NSFullUserName()

    init(name: Binding<String?>, showing: Binding<Bool>) {
        self._name = name
        self._showing = showing
        _draft = State(initialValue: name.wrappedValue ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.tr("Name on your card")).font(.headline)
            TextField(L10n.tr("Full name"), text: $draft, prompt: Text(macName))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
            HStack {
                Button(L10n.tr("Reset")) { name = nil; showing = false }
                    .help(L10n.tr("Use your macOS full name"))
                Spacer()
                Button(L10n.tr("Cancel")) { showing = false }
                Button(L10n.tr("Done")) {
                    let trimmed = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    name = trimmed.isEmpty ? nil : trimmed
                    showing = false
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 280)
    }
}

/// The card on screen, turned toward the pointer. A view of its own, so a pointer move redraws the card alone: in the
/// column it reran the column's body, which draws the 480 × 720 share picture and reads the data folder's creation
/// date (docs/reviewing.md: nothing expensive per update; `cra://debug?memberCard=` counts the pictures).
private struct TiltingMemberCard: View {
    let card: MemberCard
    /// What the pointer did. It is drawn through Reduce Motion as the setting is now, so a change of the setting shows
    /// with the pointer at rest (MemberCardTilt.drawn).
    @State private var tilt = MemberCardTilt.flat
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    /// The setting, or what a scenario set: `cra://debug?memberCardReduceMotion=` for this card, else
    /// `cra://debug?reduceMotion=` for the app (ReduceMotion). SwiftUI's value is read-only.
    @AppStorage("PiReducedMotion") private var reduceInPi = false
    private var reduceMotion: Bool { MemberCardHover.shared.reduceMotion ?? ReduceMotion.forced ?? (systemReduceMotion || reduceInPi) }

    var body: some View {
        let reach = MemberCardTilt.reach(in: MemberCardFace.size)
        let drawn = tilt.drawn(reduceMotion: reduceMotion)
        MemberCardFace(card: card, hover: drawn)
            .scaleEffect(drawn.scale)
            // SwiftUI turns the left edge (about y) and the bottom edge (about x) of a positive angle toward the
            // viewer, with the eye one card height away, as Arc's card turns.
            .rotation3DEffect(.degrees(-drawn.yaw), axis: (x: 0, y: 1, z: 0))
            .rotation3DEffect(.degrees(-drawn.pitch), axis: (x: 1, y: 0, z: 0))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            // The pointer is read in the flat card's points, so the turn doesn't move what is under it, and as far
            // around it as the grown, turned card reaches, so the card stays up while the pointer is on it near an
            // edge (MemberCardTilt.isOnCard). The padding back out keeps the layout to the flat card.
            .frame(width: MemberCardFace.size.width, height: MemberCardFace.size.height)
            // Where the flat card is in its window, for `cra://debug?memberCardPoint=` (a scripted Cra only).
            .clickTarget(MemberCardHover.target)
            .padding(reach)
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point): hover(at: CGPoint(x: point.x - reach, y: point.y - reach))
                case .ended: leave()
                }
            }
            .padding(-reach)
            .onChange(of: MemberCardHover.shared.point) { _, point in
                if let point { hover(at: point) } else { leave() }
            }
            // A change of the setting redraws the card with the pointer at rest, so the readout follows it too.
            .onChange(of: reduceMotion) { _, now in MemberCardHover.shared.shown = tilt.drawn(reduceMotion: now) }
    }

    private func hover(at point: CGPoint) {
        guard MemberCardTilt.isOnCard(point, in: MemberCardFace.size, hovered: tilt.lightStrength > 0,
                                      reduceMotion: reduceMotion) else { return leave() }
        // Turned as with Reduce Motion off; the body draws it as the setting is.
        let next = MemberCardTilt.hovered(at: point, in: MemberCardFace.size, reduceMotion: false)
        guard next != tilt else { return }
        let coming = tilt.lightStrength == 0
        withAnimation(reduceMotion ? nil : .smooth(duration: coming ? MemberCardTilt.settle : MemberCardTilt.follow)) { tilt = next }
        MemberCardHover.shared.shown = next.drawn(reduceMotion: reduceMotion)
    }

    private func leave() {
        let next = tilt.left
        guard next != tilt else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: MemberCardTilt.settle)) { tilt = next }
        MemberCardHover.shared.shown = next.drawn(reduceMotion: reduceMotion)
    }
}

/// The card itself, 240 × 360 pt like Arc's: a cream card, a picture of Pi's mark on the app icon's sand, the
/// member's name and nickname, the stamps, and a foot with the date they joined.
struct MemberCardFace: View {
    static let size = CGSize(width: 240, height: 360)
    static let cream = Color(.sRGB, red: 1, green: 0.99, blue: 0.92)
    static let blue = Color(.sRGB, red: 0x3f / 255, green: 0x6d / 255, blue: 0xf5 / 255)
    static let coral = Color(.sRGB, red: 0xf0 / 255, green: 0x57 / 255, blue: 0x4f / 255)
    static let green = Color(.sRGB, red: 0x4f / 255, green: 0xbe / 255, blue: 0x7e / 255)
    /// The card's own frame, which places the light over the art.
    fileprivate static let space = "member card"

    let card: MemberCard
    /// The pointer's light over the art, on screen only: nil in the picture Share, Save and Copy make.
    var hover: MemberCardTilt?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            art
            Text(card.name)
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(theme.deep)
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 18)
            Text(card.nickname)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.deep)
                .padding(.top, 2)
            Spacer(minLength: 0)
            HStack(spacing: -6) {
                ForEach(Array(card.stamps.enumerated()), id: \.offset) { i, stamp in
                    // Older stamps fade, as Arc's first anniversary is paler than its second.
                    MemberStamp(stamp: stamp, color: theme.deep.opacity(i == card.stamps.count - 1 ? 1 : 0.5))
                        .rotationEffect(.degrees(i % 2 == 0 ? -8 : 6))
                }
            }
            .padding(.bottom, 10)
            HStack(alignment: .bottom) {
                HStack(spacing: 0) {
                    Text("π").font(.system(size: 12, weight: .bold, design: .serif)).padding(.horizontal, 6)
                    Hatch().stroke(theme.deep.opacity(0.7), lineWidth: 0.6).frame(width: 12)
                        .clipped()
                        .overlay(Rectangle().stroke(theme.deep, lineWidth: 1))
                    Text(card.since.formatted(.dateTime.day().month(.abbreviated).year().locale(L10n.dateLocale())))
                        .font(.system(size: 8, weight: .bold)).padding(.horizontal, 6)
                }
                .frame(height: 15)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(theme.deep, lineWidth: 1))
                Spacer(minLength: 4)
                Text(L10n.tr("OPEN\nSOURCE")).font(.system(size: 9, weight: .regular, design: .serif))
                    .multilineTextAlignment(.trailing).lineSpacing(-2)
            }
            .foregroundStyle(theme.deep)
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Self.cream))
        .coordinateSpace(.named(Self.space))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pi member card, \(card.name), \(card.nickname)")
        .accessibilityValue("On this Mac since \(card.since.formatted(date: .long, time: .omitted))")
    }

    /// Cut the Pi mark through the member's gradient into the paper below.
    private var art: some View {
        LinearGradient(colors: [theme.light, theme.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { if let hover { ArtLight(hover: hover) } }
            .mask {
                ZStack {
                    Rectangle()
                    Text("π").font(.system(size: 238, weight: .heavy, design: .serif))
                        .fixedSize().offset(x: 12, y: -4).opacity(0.82).blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .frame(height: 192)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
    }

    var theme: MemberCardTheme { MemberCardTheme.all[card.theme % MemberCardTheme.all.count] }
}

/// A member's colours: the gradient behind the π, from its light corner to its deep one, and the deep one for the
/// name and the ink. Pairs of Cra's mark colours (brand/README.md), the light end a tint of the deep one's neighbour.
struct MemberCardTheme {
    let light: Color
    let deep: Color

    private static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }

    /// Coral, blue, green, sunset: MemberCard.themeCount of them.
    static let all = [
        MemberCardTheme(light: rgb(0xf7c2a6), deep: rgb(0xe23d2e)),
        MemberCardTheme(light: rgb(0xb9cbff), deep: rgb(0x2f5be8)),
        MemberCardTheme(light: rgb(0xd3efb9), deep: rgb(0x23945a)),
        MemberCardTheme(light: rgb(0xfbe3a0), deep: rgb(0xe8692a)),
    ]
}

/// A round stamp in the style of Arc's anniversary stamps: two rings and what it stands for in the middle.
private struct MemberStamp: View {
    let stamp: MemberCard.Stamp
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(MemberCardFace.cream)
            Circle().stroke(color, lineWidth: 1.5)
            Circle().inset(by: 4).stroke(color, style: StrokeStyle(lineWidth: 0.8, dash: [2, 1.5]))
            VStack(spacing: 0) {
                switch stamp {
                case .early(let year):
                    Text(L10n.tr("EARLY")).font(.system(size: 6.5, weight: .heavy))
                    Text("’\(year % 100)").font(.system(size: 13, weight: .heavy, design: .rounded))
                case .months(let n):
                    Text("\(n)").font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text(L10n.plural("MONTHS", n)).font(.system(size: 5.5, weight: .heavy))
                case .anniversary(let n):
                    Text("\(n)").font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text(L10n.plural("YEARS", n)).font(.system(size: 5.5, weight: .heavy))
                }
            }
            .foregroundStyle(color)
        }
        .frame(width: 40, height: 40)
    }
}

/// The diagonal lines in the card's date box.
private struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 2.5
        }
        return p
    }
}

/// The pointer's light over the art: white in its middle, fading out over more than the card's width, so it washes
/// the whole art and most on the pointer's side, as Arc's does. Placed by the card's frame, which the art is 16 pt
/// inside of. It comes up quickly and fades slowly.
private struct ArtLight: View {
    let hover: MemberCardTilt

    var body: some View {
        GeometryReader { g in
            let art = g.frame(in: .named(MemberCardFace.space))
            let card = MemberCardFace.size
            RadialGradient(colors: [.white.opacity(MemberCardTilt.lightOpacity), .white.opacity(0)],
                           center: UnitPoint(x: (hover.light.x * card.width - art.minX) / max(art.width, 1),
                                             y: (hover.light.y * card.height - art.minY) / max(art.height, 1)),
                           startRadius: 0, endRadius: MemberCardTilt.lightReach * card.width)
        }
        .opacity(hover.lightStrength)
        .animation(hover.lightStrength == 0 ? .easeOut(duration: MemberCardTilt.lightFade) : .smooth(duration: MemberCardTilt.follow),
                   value: hover.lightStrength)
        .allowsHitTesting(false)
    }
}

/// `cra://debug?memberCardHover=<x>,<y>|off`: the pointer on Settings' member card at that point (in the flat card's
/// points, 240 × 360, past them in the band the grown card reaches) or gone, as a mouse moves it, so a scenario turns
/// the card with no mouse. `memberCard=<label>`:
/// "member card <label>: yaw=… pitch=… scale=… light=<x>,<y> strength=… pictures=<n>", what the card last turned to,
/// and how many share pictures the column drew since the last readout, then none again.
@MainActor
@Observable
final class MemberCardHover {
    static let shared = MemberCardHover()
    var point: CGPoint?
    /// Reduce Motion as a scenario sets it (nil: the system's setting).
    var reduceMotion: Bool?
    @ObservationIgnored var shown = MemberCardTilt.flat
    /// The share pictures MemberCardColumn.render drew since the last readout: none for a pointer move.
    @ObservationIgnored var pictures = 0
    /// The name the card last drew, for the scenario readout (`cra://debug?memberCardName=`).
    @ObservationIgnored var name = ""

    static func move(_ value: String) {
        let xy = value.split(separator: ",").compactMap { Double($0) }
        shared.point = xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
    }

    static func readout(_ label: String) -> String {
        let t = shared.shown, pictures = shared.pictures
        shared.pictures = 0
        func n(_ v: Double) -> String { String(format: "%.2f", v) }
        return "member card \(label): yaw=\(n(t.yaw)) pitch=\(n(t.pitch)) scale=\(n(t.scale)) "
            + "light=\(n(t.light.x)),\(n(t.light.y)) strength=\(n(t.lightStrength)) pictures=\(pictures)"
    }

    /// The flat card's name in DialogClick.frames.
    static let target = "member card"

    /// `cra://debug?memberCardPoint=<x>,<y>`: "member card point: <x> <y>", that point of the flat card (its 240 × 360
    /// points, past them in the band the grown card reaches) in top-left screen points, as `rowPoint` gives a row's:
    /// where scripts/scenario.sh's `click member-card <x>,<y> move` puts the real pointer, so the card's own
    /// `.onContinuousHover` reads it. "none" with no Settings window on the card's tab.
    static func screenPoint(_ value: String, in window: NSWindow?) -> String {
        let xy = value.split(separator: ",").compactMap { Double($0) }
        guard xy.count == 2, let card = DialogClick.frames[target], let window, let root = window.contentView,
              let top = NSScreen.screens.first?.frame.maxY else { return "member card point: none" }
        let x = card.minX + xy[0], y = card.minY + xy[1]
        let p = window.convertPoint(toScreen: root.convert(NSPoint(x: x, y: root.isFlipped ? y : root.bounds.height - y), to: nil))
        return "member card point: \(Int(p.x)) \(Int(top - p.y))"
    }
}

// MARK: - Sharing Cra

/// Arc's "Gift Arc to a Friend" card. Arc unlocks icons for gifts it counts on its server; Cra counts nothing, so the
/// card only asks.
private struct ShareCraCard: View {
    let presented: Bool
    let share: () -> Void

    var body: some View {
        SettingsCard {
            SettingsCardRow {
                Text(L10n.tr("Share Pi Spaces")).font(.system(size: 13))
            } trailing: {
                Button(action: share) { Label(L10n.tr("Open Reader"), systemImage: "gift") }
                    .piSheetFocus(presented: presented)
            }
            SettingsCardDivider()
            Text(L10n.tr("Review an exported Spaces file and choose which links to include in a static copy."))
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, SettingsMetrics.cardRowInset)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ShareCraSheet: View {
    static func readout(_ label: String) -> String {
        "share ticket \(label): offline Pi Space Reader"
    }
    @Environment(\.dismiss) private var dismiss
    var close: (() -> Void)?

    private func leave() {
        if let close { close() } else { dismiss() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                BrandMark(size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("Share Pi Spaces")).font(.title2.bold())
                    Text(L10n.tr("Make a fixed copy that works offline.")).foregroundStyle(.secondary)
                }
            }
            Divider()
            Text(L10n.tr("Choose Pi → Pi Tools → Export Pi Spaces. Your original export contains full URLs and profile names. Keep it private."))
            Text(L10n.tr("Open your file in the reader, choose which pages to keep, then review the addresses. Anyone with the resulting file can read it. You can’t revoke a copy."))
            HStack {
                Button(L10n.tr("Cancel")) { leave() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L10n.tr("Open Space Reader")) {
                    guard let reader = Bundle.main.url(forResource: "Pi-Space-Reader", withExtension: "html"),
                          let app = NSApp.delegate as? AppDelegate else { NSSound.beep(); return }
                    leave()
                    let main = app.useNormalWindow()
                    main.showWindow(nil)
                    app.store.createTab(url: reader.absoluteString, select: true, window: main.windowID)
                    main.refresh()
                }.keyboardShortcut(.defaultAction)
            }.controlSize(.large).padding(.top, 6)
        }.fixedSize(horizontal: false, vertical: true).frame(width: 400).padding(24)
    }
}
