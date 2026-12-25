import AppKit
import CraCore
import SwiftUI

/// Arc's UpdaterWindowController: a small window without a title that opens for Check for
/// Updates… Measured on Arc 1.170 in its up-to-date state (window capture and AX tree, 26 Oct):
/// 270 × 342, window background, the app icon 64 pt in an 84 pt frame at y 53, the name in
/// 24 pt bold (frame y 147, 30 tall), the version 11 pt (y 175) and the status line 13 pt
/// (y 209) in white 50%, and one 170 × 48 button at y 256, 38 above the bottom, radius 6
/// (continuous, fitted to the corner's anti-aliasing), filled with UpdaterButtonBackgroundColor
/// (white, black in dark mode), with a 13 pt bold label. The other states never showed on this
/// Mac. The offer adds a second column for the changelog.
final class UpdaterWindowController: NSWindowController, NSWindowDelegate {
    private weak var updater: SoftwareUpdater?

    init(updater: SoftwareUpdater) {
        self.updater = updater
        let host = NSHostingController(rootView: UpdaterWindowView(updater: updater))
        host.sizingOptions = [.preferredContentSize]
        // Content runs under the transparent title bar, as in Arc.
        host.safeAreaRegions = []
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.title = L10n.tr("Software Update")
        w.isReleasedWhenClosed = false
        w.standardWindowButton(.zoomButton)?.isEnabled = false
        super.init(window: w)
        w.delegate = self
        w.centerOnTestScreen()
    }

    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated { updater?.windowDidClose() }
    }
}

struct UpdaterWindowView: View {
    let updater: SoftwareUpdater

    /// Keep the installed version under the icon. The notes identify the version on offer.
    private var current: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }

    var body: some View {
        HStack(spacing: 0) {
            controls
            if let release {
                ReleaseNotesView(release: release)
                    .id(release.build)
                    .padding(12)
            }
        }
        .fixedSize()
        .background {
            Color(nsColor: .windowBackgroundColor)
                .overlay(Color.indigo.opacity(release == nil ? 0 : 0.075))
        }
    }

    // Keep the notes open through the download. The user can read them
    // without the window jumping between its compact and expanded sizes.
    private var release: SoftwareUpdater.Release? {
        switch updater.phase {
        case .found(let release, _), .updated(let release): return release
        case .downloading, .extracting, .readyToInstall, .installing:
            return updater.readyRelease ?? updater.offeredRelease
        default: return nil
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
                .padding(10)
                .padding(.top, 53)
            Text("Pi")
                .font(.system(size: 24, weight: .bold))
                .frame(height: 30)
                .padding(.top, 10)
            Text(verbatim: current)
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: .updaterSecondary))
                .frame(height: 16)
                .padding(.top, -2)
            content
        }
        .frame(width: 270)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 38)
    }

    @ViewBuilder private var content: some View {
        switch updater.phase {
        case .idle, .checking:
            status(L10n.tr("Checking for updates…"))
            UpdaterButton(title: L10n.tr("Cancel")) { updater.dismissWindowAction() }
        case .upToDate:
            status(L10n.tr("Your browser is up to date"))
            UpdaterButton(title: L10n.tr("Close")) { updater.dismissWindowAction() }
        case .found(_, let downloaded):
            offer(downloaded: downloaded)
        case .downloading(let received, let expected):
            progress(expected > 0 ? min(1, Double(received) / Double(expected)) : nil,
                     expected > 0 ? L10n.tr("\(Self.bytes(received)) of \(Self.bytes(expected))") : L10n.tr("Downloading…"))
            UpdaterButton(title: L10n.tr("Cancel")) { updater.dismissWindowAction() }
        case .extracting:
            progress(nil, L10n.tr("Preparing update…"))
            UpdaterButton(title: L10n.tr("Install and Relaunch")) {}.disabled(true)
        case .readyToInstall:
            offer(downloaded: true)
        case .installing:
            progress(nil, L10n.tr("Installing update…"))
            UpdaterButton(title: L10n.tr("Install and Relaunch")) {}.disabled(true)
        case .updated:
            status(L10n.tr("Installed on this Mac"))
            UpdaterButton(title: L10n.tr("Done"), emphasized: true) { updater.dismissWindowAction() }
        case .failed(let message):
            ViewThatFits(in: .vertical) {
                status(message)
                ScrollView { status(message).textSelection(.enabled) }.frame(width: 228, height: 128)
            }
            .frame(maxHeight: 128)
            UpdaterButton(title: L10n.tr("Try Again"), emphasized: true) {
                // Acknowledge the previous Sparkle session before starting the next one.
                updater.dismissWindowAction(closeWindow: false)
                DispatchQueue.main.async { updater.checkForUpdates(nil) }
            }
            LaterButton(title: L10n.tr("Close")) { updater.dismissWindowAction() }
        }
    }

    @ViewBuilder private func offer(downloaded: Bool) -> some View {
        status(downloaded ? L10n.tr("An update is ready!") : L10n.tr("A new version is available"))
        UpdaterButton(title: downloaded ? L10n.tr("Install and Relaunch") : L10n.tr("Download"),
                      emphasized: true) { updater.installAndRelaunch() }
        LaterButton(title: L10n.tr("Remind Me Later")) { updater.dismissWindowAction() }
    }

    private func status(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .updaterSecondary))
            .multilineTextAlignment(.center)
            .frame(width: 208)
            .frame(minHeight: 18)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 18)
            .padding(.bottom, 10)
    }

    private func progress(_ value: Double?, _ label: String) -> some View {
        VStack(spacing: 6) {
            if let value { ProgressView(value: value) } else { ProgressView().progressViewStyle(.linear) }
            Text(label).font(.system(size: 11)).foregroundStyle(Color(nsColor: .updaterSecondary)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .controlSize(.small)
        .frame(width: 170)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private static func bytes(_ n: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .file)
    }
}

private struct UpdaterButton: View {
    let title: String
    var emphasized = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(UpdaterButtonStyle(emphasized: emphasized))
            .accessibilityLabel(title)
            .clickTarget(title)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 19)
    }
}

private struct UpdaterButtonStyle: ButtonStyle {
    let emphasized: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: emphasized ? 9 : 6, style: .continuous)
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(emphasized ? Color.white : .primary.opacity(enabled ? 0.94 : 0.4))
            .multilineTextAlignment(.center)
            .frame(width: 158)
            .frame(width: 170, height: 48)
            .background {
                Group {
                    if emphasized {
                        shape.fill(LinearGradient(colors: [Color(red: 0.34, green: 0.3, blue: 0.91),
                                                            Color(red: 0.17, green: 0.31, blue: 0.85)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                    } else {
                        shape.fill(Color(nsColor: .updaterButton))
                    }
                }
                .shadow(color: .black.opacity(0.1), radius: 5, y: 1)
            }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct LaterButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .updaterSecondary))
            .keyboardShortcut(.cancelAction)
            .clickTarget(title)
            .padding(.top, 12)
    }
}

/// Display the signed notes as plain text. One line is one change. Neither
/// links nor embedded media in the feed cause network requests in this view.
private struct ReleaseNotesView: View {
    let release: SoftwareUpdater.Release

    private var changes: [String] {
        (release.notes ?? "").split(whereSeparator: \.isNewline).compactMap { line in
            var text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("- ") || text.hasPrefix("• ") || text.hasPrefix("* ") {
                text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            return text.isEmpty ? nil : text
        }
    }

    private var edition: String {
        let prefix = "0.1.0-pi."
        if release.version.hasPrefix(prefix), let n = Int(release.version.dropFirst(prefix.count)) {
            return L10n.tr("Pi Preview \(n)")
        }
        return "Pi \(release.version)"
    }

    var body: some View {
        let rows = changes
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.title.weight(.medium))
                    .foregroundStyle(Color.indigo)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("What’s New")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(verbatim: edition)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Color(nsColor: .updaterSecondary))
                        .help("\(release.version) (\(release.build))")
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if rows.isEmpty {
                        Text(L10n.tr("Release notes are unavailable."))
                    }
                    ForEach(rows.indices, id: \.self) { index in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("•").foregroundStyle(Color.indigo).accessibilityHidden(true)
                            Text(verbatim: rows[index]).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.body)
                .lineSpacing(3)
                .textSelection(.enabled)
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.leading, 26)
        .padding(.trailing, 16)
        .padding(.vertical, 26)
        .frame(width: 380, height: 368)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
        }
    }
}

private extension NSColor {
    static let updaterSecondary = NSColor(name: nil) { appearance in
        NSColor(white: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.65)
    }
    static let updaterButton = NSColor(name: "UpdaterButtonBackgroundColor") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black : .white
    }
}
