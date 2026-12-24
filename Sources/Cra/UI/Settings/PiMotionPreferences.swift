import SwiftUI
import AppKit

@MainActor
enum PiMotionPreferences {
    private static var panel: NSWindow?
    static func present() {
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentViewController: NSHostingController(rootView: PiMotionPicker()))
        window.title = "Motion Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        panel = window
        window.makeKeyAndOrderFront(nil)
    }
}

private struct PiMotionPicker: View {
    @AppStorage("PiReducedMotion") private var still = false
    @AppStorage("PiStillSidebar") private var sidebar = false
    @AppStorage("PiStillLibrary") private var library = false
    @AppStorage("PiStillOverlays") private var overlays = false
    @Environment(\.accessibilityReduceMotion) var system
    @State private var active = false

    func control(_ name: String, _ detail: String, _ key: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(get: { !key.wrappedValue && !still && !system }, set: { key.wrappedValue = !$0 })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }.disabled(still || system)
    }
    var body: some View {
        VStack(spacing: 0) {
            Button {
                active.toggle()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sidebar.left").foregroundStyle(.secondary)
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 9).fill(.quaternary)
                        RoundedRectangle(cornerRadius: 9).fill(Color.accentColor.opacity(0.17))
                            .frame(width: 105).offset(x: active ? 105 : 0)
                            .animation(system || still || sidebar ? nil : .spring(response: 0.25, dampingFraction: 0.81), value: active)
                        HStack(spacing: 0) {
                            Label("Studio", systemImage: "paintbrush").frame(width: 105)
                            Label("Home", systemImage: "house").frame(width: 105)
                        }
                    }.frame(width: 210, height: 34)
                    Image(systemName: "books.vertical").rotationEffect(.degrees(active && !library && !still && !system ? -12 : 0))
                        .animation(system || still || library ? nil : .spring(response: 0.30), value: active)
                    Image(systemName: "rectangle.on.rectangle").offset(y: active && !overlays && !still && !system ? -4 : 0)
                        .animation(system || still || overlays ? nil : .spring(response: 0.24), value: active)
                }.padding(16).background(.background, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).accessibilityLabel("Preview motion").padding(.top, 20)
            Text("Click to preview").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            Form {
                Section {
                    Toggle("Reduce motion in Pi", isOn: $still)
                } footer: {
                    Text(system ? "macOS Reduce Motion is on. System settings take precedence." : "Applies to supported Pi controls. Websites manage their own animations.")
                }
                Section("Animations") {
                    control("Sidebar", "Row presses, hover feedback and tab movement", $sidebar)
                    control("Library", "Library icons, list transitions and media previews", $library)
                    control("Overlays", "Peek, folder previews, captures and themes", $overlays)
                }
            }.formStyle(.grouped).toggleStyle(.switch)
            HStack {
                Button("Use Defaults") { still = false; sidebar = false; library = false; overlays = false }
                Spacer()
                Button("Done") { NSApp.keyWindow?.close() }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.bottom, 17)
        }.frame(width: 448, height: 488).background(Color(nsColor: .windowBackgroundColor))
    }
}
