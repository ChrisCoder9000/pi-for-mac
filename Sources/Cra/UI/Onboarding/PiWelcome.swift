import AppKit
import SwiftUI

/// A command sent to a sheet can otherwise reach the main menu before
/// the hosted SwiftUI button. SwiftUI matches the lowercase key equivalent,
/// even when a shifted event reports an uppercase character.
@MainActor
final class PiImportPanel: NSPanel {
    func performImportShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, attachedSheet == nil,
              event.modifierFlags.intersection([.command, .shift, .control, .option, .function]) == [.command, .shift],
              event.charactersIgnoringModifiers?.lowercased() == "i",
              let key = NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow,
                  modifierFlags: event.modifierFlags, timestamp: event.timestamp, windowNumber: windowNumber,
                  context: nil, characters: "i", charactersIgnoringModifiers: "i", isARepeat: false, keyCode: event.keyCode)
        else { return false }
        // Keep SwiftUI responsible for availability and disabled states.
        return event.isARepeat || super.performKeyEquivalent(with: key)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // A hosted SwiftUI button can also match lowercase ⌘I without
        // Shift. Require the exact modifiers for this letter before fallback.
        if event.type == .keyDown, event.charactersIgnoringModifiers?.lowercased() == "i" {
            return performImportShortcut(event)
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// The two halves follow the 1280 × 800 pt Arc 1.177 welcome window.
/// The right side is a drawing of a sample Space. It never loads a URL.
@MainActor
struct PiWelcome<PickerContent: View>: View {
    let sourceAvailable: Bool
    let loading: Bool
    let error: String?
    let reducedMotion: Bool
    let picker: PickerContent
    let preview: () -> Void
    let moreSources: () -> Void
    let startEmpty: () -> Void
    @State private var entered = false
    @State private var scene = 0
    @State private var palette = 0
    @State private var paused = false
    // AppKit owns this window. A bare NSHostingView reports background even
    // while the sheet has keyboard focus. Stop on dismissal, pause, or a motion change.
    private var still: Bool { reducedMotion || paused }

    // The local Arc welcome has a roughly 18-second cycle with a rapid theme
    // scrub and a wide view. Use original vector scenes and an explicit pause.
    private func play() async {
        if reducedMotion { scene = 0; palette = 0 }
        guard !still else { return }
        let sequence: [(Int, Int, Int)] = [
            (0,0,2200), (1,1,1900), (1,2,340), (1,3,340), (1,4,340),
            (1,5,340), (1,6,340), (1,7,340), (1,8,340), (1,1,1550),
            (2,1,6370), (0,0,1880), (3,9,1800)
        ]
        while !Task.isCancelled {
            for (page, color, ms) in sequence {
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: ms < 500 ? 0.32 : 0.40)) {
                    scene = page
                    palette = color
                }
                do { try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000) }
                catch { return }
            }
        }
    }


    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width / 2
            let h = geo.size.height
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("π").font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.19, green: 0.23, blue: 1))
                        .accessibilityHidden(true).frame(height: 52)
                    Text("Welcome to Pi")
                        .font(.system(size: 33, weight: .heavy, design: .rounded))
                        .padding(.top, 9)
                    Text("Bring your tabs, Spaces and Favorites with you.\nChoose what to keep before anything is added.")
                        .font(.system(size: 15)).lineSpacing(5)
                        .padding(.top, 14).padding(.bottom, 28)
                    Button(action: moreSources) {
                        Label("Import from Another Browser…", systemImage: "square.and.arrow.down")
                            .font(.system(size: 14, weight: .medium)).padding(.horizontal, 6).frame(height: 31)
                    }.controlSize(.large).disabled(loading)
                    .keyboardShortcut(sourceAvailable ? KeyboardShortcut("i", modifiers: [.command, .shift]) : .defaultAction)
                    Text("Arc, Dia, Chrome, Safari and more")
                        .font(.callout).foregroundStyle(.secondary).padding(.top, 9)
                    HStack { Divider().frame(height: 1).overlay(.quaternary)
                        Text("Or restore a sidebar").font(.callout.weight(.medium)).fixedSize()
                        Divider().frame(height: 1).overlay(.quaternary)
                    }.frame(maxWidth: 350).padding(.top, h * 0.06).padding(.bottom, 16)
                    picker.frame(maxWidth: 409)
                    if sourceAvailable {
                        Button("Preview Spaces", action: preview)
                            .keyboardShortcut(.defaultAction).controlSize(.large)
                            .disabled(loading).padding(.top, 12)
                    }
                    Group {
                        if loading { ProgressView().controlSize(.small) }
                        else if let error { Text(error).foregroundStyle(.red) }
                        else { Text("Supports sidebar JSON, Arc Markdown and bookmarks HTML.") }
                    }.font(.callout).foregroundStyle(.secondary).frame(maxWidth: 390, minHeight: 34)
                    Spacer(minLength: 4)
                    Button("Start Empty", action: startEmpty).keyboardShortcut(.cancelAction)
                        .buttonStyle(.link).font(.system(size: 14))
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24).padding(.top, h * 0.12).padding(.bottom, h * 0.08)
                .frame(width: side, height: h).background(Color(nsColor: .textBackgroundColor))
                ZStack(alignment: .leading) {
                    LinearGradient(colors: [Color(red: 0.13, green: 0.14, blue: 0.74),
                                            Color(red: 0.29, green: 0.36, blue: 1),
                                            Color(red: 0.36, green: 0.41, blue: 1)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    PiSampleSpace(scene: scene, palette: palette)
                        .shadow(color: .black.opacity(0.30), radius: 32, y: 17)
                        .scaleEffect(h / 800, anchor: .leading)
                        .offset(x: side * 0.15 + (entered || reducedMotion ? 0 : 44))
                        .opacity(entered || reducedMotion ? 1 : 0)
                }
                .frame(width: side, height: h, alignment: .leading).clipped()
                .overlay(alignment: .leading) {
                    Canvas { canvas, size in
                        var path = Path()
                        for y in stride(from: -4.0, through: size.height, by: 16) {
                            path.addEllipse(in: CGRect(x: -4, y: y, width: 8, height: 9))
                        }
                        canvas.fill(path, with: .color(Color(nsColor: .textBackgroundColor)))
                    }.allowsHitTesting(false)
                }.accessibilityHidden(true)
                .overlay(alignment: .bottomTrailing) {
                    if !reducedMotion {
                        Button { paused.toggle() } label: {
                            Image(systemName: paused ? "play.fill" : "pause.fill")
                                .frame(width: 28, height: 28)
                                .foregroundStyle(.white).background(.black.opacity(0.35), in: Circle())
                        }.buttonStyle(.plain)
                         .accessibilityLabel(paused ? "Play welcome animation" : "Pause welcome animation")
                         .padding(18)
                    }
                }
            }
        }
        .task(id: still) { await play() }
        .onAppear {
            withAnimation(reducedMotion ? nil : .spring(response: 0.52, dampingFraction: 0.88)) { entered = true }
        }
    }
}

private struct PiSampleSpace: View {
    let scene: Int
    let palette: Int
    private static let swatches = [
        (0xf4bf43, 0xf56c76), (0xfd99a1, 0xb460a1), (0x9be9de, 0x72e3a9),
        (0xfcbb9f, 0xd18986), (0xd7f79c, 0xe4d95d), (0x9ff4bc, 0xa0e883),
        (0x9adbfa, 0x4ed8c9), (0xc1aafd, 0x749fdd), (0xeb98c5, 0xa271b9),
        (0xcfceff, 0xafaee9)
    ]
    private func tint(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    private var page: Int { scene == 2 ? 1 : scene }
    private var isJournal: Bool { page == 1 }

    private func tab(_ icon: String, _ text: String, picked: Bool = false) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 19)
            Text(text).font(.system(size: 14, weight: .medium))
            Spacer()
        }.padding(.horizontal, 9).frame(height: 36)
            .background(.white.opacity(picked ? 0.89 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) }
                Image(systemName: "sidebar.left").padding(.leading, 6)
                Spacer()
                Image(systemName: "arrow.left")
                Image(systemName: "arrow.right")
                Image(systemName: "arrow.clockwise")
            }.padding(.horizontal, 10).frame(height: 36)
            HStack { Text(isJournal ? "journal.page" : page == 3 ? "field.notes" : "trail.guide").font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: "link")
                Image(systemName: "slider.horizontal.3")
            }.padding(.horizontal, 10).frame(height: 34).background(.black.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 6) {
                ForEach(["envelope.fill", "calendar", "map.fill", "play.rectangle.fill"], id: \.self) { icon in
                    Image(systemName: icon).symbolRenderingMode(.multicolor).font(.system(size: 18))
                        .frame(maxWidth: .infinity, minHeight: 43).background(.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(.vertical, 8)
            Text(isJournal ? "Studio" : page == 3 ? "Work" : "Home").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).opacity(0.65)
            tab("folder.fill", isJournal ? "Inspiration" : "Read Later")
            tab("folder.fill", isJournal ? "Moodboards" : "Shopping")
            tab("folder", "Trip Planning")
            tab("location.circle.fill", "Itinerary").padding(.leading, 14)
            tab("folder.fill", "Travel Docs").padding(.leading, 14)
            Divider().padding(8)
            tab("plus", "New Tab").opacity(0.65)
            tab("mountain.2.fill", "Trail Guide", picked: page == 0)
            tab("newspaper", "Field Notes", picked: page == 3)
            tab("camera.fill", "Photo Journal", picked: isJournal)
            Spacer()
            HStack { Image(systemName: "archivebox.fill"); Spacer()
                Circle().frame(width: 8, height: 8)
                Circle().opacity(0.4).frame(width: 8, height: 8).padding(.leading, 10)
                Spacer(); Image(systemName: "plus")
            }.padding(9)
        }.frame(width: 188).padding(.horizontal, 10).padding(.vertical, 8)
    }
    private var article: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(red: 1, green: 0.58, blue: 0.47), Color(red: 1, green: 0.91, blue: 0.67)], startPoint: .top, endPoint: .bottom)
                Circle().fill(.white.opacity(0.85)).frame(width: 79).offset(x: 142, y: -130)
                Canvas { ctx, s in
                    for i in 0..<4 {
                        var ridge = Path()
                        ridge.move(to: .init(x: 0, y: s.height))
                        for x in stride(from: 0.0, through: s.width + 2, by: 2) {
                            let t = x * 0.014 + Double(i) * 2.4
                            let y = 131 + Double(i) * 34 + 36 * sin(t) + 10 * cos(t * 3) + 2 * sin(t * 19)
                            ridge.addLine(to: .init(x: x, y: y))
                        }
                        ridge.addLine(to: .init(x: s.width, y: s.height))
                        ridge.closeSubpath()
                        let shade = Double(i)
                        ctx.fill(ridge, with: .color(Color(red: 0.73 - shade * 0.21, green: 0.49 - shade * 0.10, blue: 0.5 - shade * 0.08)))
                    }
                }
            }.hueRotation(.degrees(isJournal ? 178 : page == 3 ? 250 : 0)).frame(height: 300).clipShape(RoundedRectangle(cornerRadius: 12))
            Text(isJournal ? "PHOTO JOURNAL     /     02" : page == 3 ? "FIELD NOTES     /     03" : "FIELD NOTES     /     01").font(.system(size: 11, weight: .bold)).tracking(2.4).padding(.top, 36)
            Text(isJournal ? "Studio\nnotebook" : page == 3 ? "Maps of\ntomorrow" : "Above the\nclouds").font(.system(size: 56, weight: .bold, design: .serif)).lineSpacing(-5).padding(.top, 16)
            HStack { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                Text("7.5 km     ·     3 hours     ·     Moderate") }.padding(.top, 20)
            Spacer()
        }.padding(.horizontal, 32).padding(.top, 18).frame(width: 510).background(.white, in: RoundedRectangle(cornerRadius: 11))
    }
    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: scene == 2 ? 0 : 208, alignment: .trailing).clipped()
            HStack(spacing: 0) {
                article
                if scene == 2 {
                    article.frame(width: 208, alignment: .leading).clipped().hueRotation(.degrees(-120))
                }
            }
                .padding(.vertical, 8).padding(.trailing, 8)
        }
            .frame(width: 726, height: 636)
            .background(LinearGradient(colors: [tint(Self.swatches[palette].0), tint(Self.swatches[palette].1)], startPoint: .topLeading, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 13))
            .foregroundStyle(Color(red: 0.12, green: 0.13, blue: 0.2))
            .environment(\.colorScheme, .light)
    }
}
