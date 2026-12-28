import AppKit
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Only the question editor can read a selection, on an explicit click.
/// The browser checks the page identity locally. It never enters the request.
@MainActor
struct PiAIOrigin {
    var label: String
    var isCurrent: @MainActor () -> Bool
    var readSelection: ((@escaping (String?) -> Void) -> Void)?
}


@MainActor
final class PiAI: NSObject, NSWindowDelegate {
    private static var current: PiAI?
    private let model: PiAIModel
    private var watch: Task<Void, Never>?

    private init(origin: PiAIOrigin) {
        model = PiAIModel(origin: origin)
        super.init()
    }
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 610),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)

    static func present() {
        present(origin: PiAIOrigin.current(), question: nil)
    }

    static func present(origin: PiAIOrigin?, question: String?) {
        guard let origin, origin.isCurrent() else {
            current?.window.close()
            let alert = NSAlert()
            alert.messageText = "Open a regular Pi window to ask a question."
            alert.informativeText = "Private windows and Little Windows cannot start an Ask Pi request."
            if let window = NSApp.keyWindow, window.attachedSheet == nil {
                alert.beginSheetModal(for: window)
            }
            return
        }
        if let current, question == nil, current.model.checkSource() {
            current.window.makeKeyAndOrderFront(nil)
            return
        }
        current?.window.close()
        let controller = PiAI(origin: origin)
        controller.model.question = question ?? ""
        current = controller
        let window = controller.window
        window.title = "Ask Pi"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = controller
        window.contentView = NSHostingView(rootView: PiAIQuestion(model: controller.model))
        window.contentMinSize = NSSize(width: 550, height: 480)
        window.setContentSize(NSSize(width: 620, height: 650))
        window.center()
        window.sharingType = .none
        window.makeKeyAndOrderFront(nil)
        controller.watch = Task { [weak controller] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, controller?.model.checkSource() == true else { return }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        watch?.cancel()
        model.retire()
        window.contentView = nil
        if Self.current === self { Self.current = nil }
    }
}

@MainActor
final class PiAIModel: ObservableObject {
    let origin: PiAIOrigin
    private let transport: any PiAITransport
    @Published private(set) var retired = false
    init(origin: PiAIOrigin, transport: any PiAITransport = PiAIHTTPS()) {
        self.origin = origin
        self.transport = transport
    }

    func retire() {
        guard !retired else { return }
        retired = true
        reset()
    }

    func checkSource() -> Bool {
        guard !retired, origin.isCurrent() else { retire(); return false }
        return true
    }

    func useSelection() {
        guard checkSource(), !busy, review == nil, let read = origin.readSelection else { return }
        invalidate()
        let version = generation
        read { [weak self] text in
            guard let self, self.generation == version, self.checkSource() else { return }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.message = "Select visible text outside editable fields on the original page."
                return
            }
            guard text.utf8.count <= 32_000 else {
                self.message = "Choose a shorter excerpt of under 32 KB."
                return
            }
            self.excerpt = text
        }
    }

    @Published var provider = PiAIProvider.apple {
        didSet {
            if oldValue != provider { clearAccess() }
        }
    }
    @Published var model = "" { didSet { invalidate() } }
    @Published var question = "" { didSet { invalidate() } }
    @Published var excerpt = "" { didSet { invalidate() } }
    @Published var instructions = "" { didSet { invalidate() } }
    @Published var enabled = false {
        didSet {
            invalidate()
            if !enabled { key = "" }
        }
    }
    @Published var key = "" { didSet { invalidate() } }
    @Published var review: PiAIRequest?
    @Published var answer = ""
    @Published var message = ""
    @Published var busy = false
    private var running: Task<Void, Never>?
    private var generation = 0
    private let approval = PiAIApproval()

    var draft: PiAIRequest { PiAIRequest(provider: provider, model: model, question: question, excerpt: excerpt, instructions: instructions) }

    func invalidate() {
        generation += 1
        running?.cancel()
        running = nil
        approval.cancel()
        busy = false
        review = nil
        answer = ""
        message = ""
    }

    func clearAccess() {
        enabled = false
        key = ""
        model = ""
    }

    func reset() {
        clearAccess()
        question = ""
        excerpt = ""
        instructions = ""
        provider = .apple
    }

    func keyAction(_ action: String) {
        guard checkSource(), provider != .apple else { return }
        invalidate()
        do {
            switch action {
            case "Load":
                guard enabled else { return }
                // A failed reload must not leave the previous account's key active.
                key = ""
                key = try PiAIKeys.load(provider)
                message = "Loaded this provider’s key for this window."
            case "Save":
                guard enabled else { return }
                try PiAIKeys.save(key, for: provider)
                message = "Saved to the device-only Keychain. Loading still requires your approval."
            case "Forget":
                enabled = false
                try PiAIKeys.remove(provider)
                message = "Removed this provider’s key from this Mac."
            default: break
            }
        } catch { message = error.localizedDescription }
    }

    func preview() {
        guard checkSource() else { return }
        invalidate()
        do {
            let snapshot = draft
            try provider.validateKey(key)
            try approval.review(snapshot, enabled: enabled)
            review = snapshot
        } catch { message = error.localizedDescription }
    }

    func submit() {
        guard !busy, checkSource() else { return }
        let snapshot = draft
        if provider == .apple {
            invalidate()
        } else {
            guard enabled, review == snapshot else { invalidate(); return }
            review = nil
        }
        do { try snapshot.validate() } catch { message = error.localizedDescription; return }
        let version = generation
        busy = true
        running = Task { [weak self] in
            guard let self, self.generation == version, self.checkSource() else { return }
            do {
                let text: String
                if snapshot.provider == .apple {
                    text = try await Self.localAnswer(snapshot.text)
                } else {
                    text = try await approval.send(snapshot, enabled: enabled, key: key, transport: transport)
                }
                guard generation == version, !Task.isCancelled else { return }
                guard checkSource() else { return }
                answer = text
            } catch {
                guard generation == version, !Task.isCancelled else { return }
                guard checkSource() else { return }
                // Do not display transport diagnostics, which can include request details.
                message = ((error as? PiAIError) ?? (snapshot.provider == .apple ? .unavailable : .offline)).localizedDescription
            }
            busy = false
            running = nil
        }
    }

    static func localAnswer(_ prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let session = LanguageModelSession()
            return try await session.respond(to: prompt).content
        }
        #endif
        throw PiAIError.unavailable
    }
}

@MainActor
private struct PiAIQuestion: View {
    @ObservedObject var model: PiAIModel

    var body: some View {
        if model.retired {
            VStack(spacing: 12) {
                Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(.secondary)
                Text("The original page changed").font(.title2.bold())
                Text("Pi cleared the draft and canceled the review. Open Ask Pi again from the tab you want to use.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 340)
            }.padding(24)
        } else {
            editor
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                Text("π").font(.system(size: 32, weight: .semibold, design: .rounded)).foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ask Pi").font(.title2.bold())
                    Text(verbatim: model.origin.label).foregroundStyle(.secondary)
                    Text("Switching tabs or navigating clears this draft.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Clear") { model.reset() }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Answer with", selection: $model.provider) {
                        ForEach(PiAIProvider.allCases) { provider in Text(provider.rawValue).tag(provider) }
                    }.pickerStyle(.menu)
                    if model.provider == .apple {
                        Text("Runs on this Mac when Apple Intelligence is available. If it cannot answer, nothing is sent elsewhere.")
                            .foregroundStyle(.secondary)
                    } else { external }
                    if let review = model.review {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Review the exact text").font(.headline)
                            Text(verbatim: review.provider.host + "  ·  " + review.model).font(.callout.monospaced())
                            Text(verbatim: review.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            Text("Only this text and model settings will accompany the API credential. The provider may retain the request and charge your account.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(14).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        input("Question", text: $model.question, height: 80)
                        input("Optional excerpt", text: $model.excerpt, height: 95)
                        if model.origin.readSelection != nil {
                            Button(model.excerpt.isEmpty ? "Use Selected Text" : "Replace with Selected Text") { model.useSelection() }
                                .disabled(model.busy)
                        }
                        input("Optional instructions", text: $model.instructions, height: 64)
                        Text("Only the text you include here goes to the model. Pi never includes browsing history, hidden page context or previous answers.")
                            .foregroundStyle(.secondary).font(.callout)
                    }
                    if !model.message.isEmpty {
                        Text(verbatim: model.message).foregroundStyle(.secondary)
                    }
                    if !model.answer.isEmpty {
                        Divider()
                        Text("Answer").font(.headline)
                        Text(verbatim: model.answer).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Text(model.provider.host).foregroundStyle(.secondary)
                Spacer()
                if model.busy {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.invalidate() }
                } else if model.provider == .apple {
                    Button("Ask on This Mac") { model.submit() }.buttonStyle(.borderedProminent)
                } else if model.review != nil {
                    Button("Back to Edit") { model.invalidate() }
                    Button("Send Once to " + model.provider.rawValue) { model.submit() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Review Request") { model.preview() }
                        .buttonStyle(.borderedProminent).disabled(!model.enabled || model.key.isEmpty)
                }
            }.controlSize(.large)
        }
        .padding(22)
    }

    private func input(_ label: String, text: Binding<String>, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.headline)
            TextEditor(text: text)
                .font(.body).disableAutocorrection(true).scrollContentBackground(.hidden)
                .accessibilityLabel(label)
                .padding(8).frame(height: height)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.tertiary))
        }
    }

    @ViewBuilder private var external: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Allow " + model.provider.rawValue + " in this window", isOn: $model.enabled)
            Text("Requires separate API access. A chat subscription may not cover API charges. Each request needs your review. Changing providers or closing this window turns access off.")
                .font(.callout).foregroundStyle(.secondary)
            if model.enabled && model.review == nil {
                TextField("Model ID from your provider", text: $model.model)
                SecureField("API key for this window", text: $model.key)
                if PiAIKeys.canPersist {
                    HStack {
                        Button("Load from Keychain") { model.keyAction("Load") }
                        Button("Save to Keychain") { model.keyAction("Save") }.disabled(model.key.isEmpty)
                        Button("Forget Saved Key") { model.keyAction("Forget") }
                    }
                    .controlSize(.small)
                    .disabled(model.busy)
                } else {
                    Text("This build keeps API keys in memory for this window only. Turning off access, switching providers or closing the window clears the key.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else if !model.enabled && PiAIKeys.canPersist {
                Button("Forget Saved Key") { model.keyAction("Forget") }.controlSize(.small)
            }
        }.padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
    }
}
