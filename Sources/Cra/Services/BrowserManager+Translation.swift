import AppKit
import CraEngine

/// Page translation (#310): Chromium detects the language and Cra keeps its state per page for Arc's
/// translate button and popover, and runs their actions through Cra.* methods
/// (engine/chromium/patches/translate-ui.patch, freezing-vote.patch). On macOS 15 and later the words are
/// translated on the Mac by Apple's Translation framework (#1201, OnDeviceTranslation); Chromium (Google)
/// translates on macOS 14 and for a pair of languages Apple can't.
extension BrowserManager {
    /// Without a Google key Chromium still detects the language, but it doesn't
    /// send its offer event. Read the detector's state once it has settled.
    /// No text is extracted and no model is downloaded just to show the button.
    func probeLocalTranslation(_ rt: TabRuntime) {
        guard #available(macOS 15, *), !(rt.browser is NativePage), !(rt.browser is WebKitBrowser),
              !store.settings.translateWithGoogle,
              ProcessInfo.processInfo.environment["GOOGLE_API_KEY"]?.isEmpty != false,
              (Bundle.main.object(forInfoDictionaryKey: "CraGoogleAPIKey") as? String)?.isEmpty != false,
              let scheme = URL(string: rt.browser.currentURL)?.scheme,
              scheme == "http" || scheme == "https" else { return }
        let address = rt.browser.currentURL
        let navigation = rt.browser.navigationStarts
        let request = rt.translationRequest
        let current = { [weak self, weak rt] in
            guard let self, let rt else { return false }
            return self.runtimes[rt.tabID] === rt && !rt.browser.isClosed
                && rt.browser.currentURL == address && rt.browser.navigationStarts == navigation
                && rt.translationRequest == request && rt.translation?.offersTranslation != true
                && rt.chromiumTranslation?.neverSite != true && !self.store.settings.translateWithGoogle
        }
        rt.localTranslationProbe = clock.after(1.2) { [weak self, weak rt] in
            guard let rt, current() else { return }
            rt.browser.sendDevToolsMethod("Cra.getTranslateState", params: "{}") { [weak self, weak rt] result, _ in
                DispatchQueue.main.async {
                    guard let rt, current(), let result, let state = PageTranslation(json: result),
                          state.url == address, !state.neverSite, !state.offersTranslation,
                          !state.target.isEmpty, !state.source.isEmpty, state.source != state.target,
                          state.source == state.current else { return }
                    OnDeviceTranslator.availability(from: state.source, to: state.target) { [weak self, weak rt] availability in
                        guard let self, let rt, current(),
                              availability == .installed || availability == .supported else { return }
                        var offer = state
                        offer.available = true
                        rt.chromiumTranslation = offer
                        CraLog.note("local translate: offer \(state.source)→\(state.target)")
                        self.delegate?.browserManagerDidUpdate(rt.tabID)
                    }
                }
            }
        }
    }

    func browser(_ browser: CraBrowser, didChangeTranslateState state: String) {
        guard let id = tabID(of: browser), let rt = runtimes[id], let t = PageTranslation(json: state) else { return }
        // Cra.getTranslateState's languages stay: the pushed state doesn't carry them.
        var next = t
        if next.languages.isEmpty { next.languages = rt.chromiumTranslation?.languages ?? [] }
        let old = rt.translation
        rt.chromiumTranslation = next
        let shown = rt.translation ?? next
        if old?.offersTranslation != shown.offersTranslation || next.step != nil {
            CraLog.note("page \(browser.isIncognito ? "(incognito)" : CraLog.host(next.url)) translate: \(next.step?.rawValue ?? "state") "
                        + "\(next.source)→\(next.translated ? next.current : next.translateTarget)\(shown.offersTranslation ? "" : ", none")")
        }
        if let toast = next.toast { delegate?.browserManagerTranslationToast(id, text: toast) }
        delegate?.browserManagerDidUpdate(id)
    }

    /// The page's state with the languages Chromium translates to, for the popover's menu.
    func refreshTranslation(_ id: UUID, then done: (() -> Void)? = nil) {
        runTranslation(id, "Cra.getTranslateState", params: "{}", then: done)
    }

    /// Ask before a local request falls back to Google. A different page, even a
    /// reload at the same address, must never inherit an earlier confirmation.
    func translatePage(_ id: UUID, to target: String? = nil) {
        guard let rt = runtimes[id], rt.translationConsent == nil, !rt.browser.isClosed else { return }
        let request = UUID()
        rt.translationRequest = request
        let navigation = rt.browser.navigationStarts
        let address = rt.browser.currentURL
        let focus = askOnPageFocusRevision
        let current = { [weak self, weak rt] in
            guard let self, let rt else { return false }
            return self.runtimes[id] === rt && !rt.browser.isClosed && rt.translationRequest == request
                && rt.browser.navigationStarts == navigation && rt.browser.currentURL == address
                && self.askOnPageFocusRevision == focus && self.visibleTabIDs.contains(id)
        }
        guard current() else { return }
        let state = rt.chromiumTranslation ?? PageTranslation(url: address)
        let to = target ?? state.translateTarget
        OnDeviceTranslator.availability(from: state.source, to: to) { [weak self, weak rt] availability in
            guard let self, let rt, current() else { return }
            let engine = OnDeviceTranslation.engine(macOS: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                                                    source: state.source, target: to, availability: availability,
                                                    chromiumTranslated: state.translated, google: self.store.settings.translateWithGoogle)
            let label = rt.browser.isIncognito ? "(incognito)" : CraLog.host(state.url)
            if engine == .onDevice {
                CraLog.note("page \(label) translate: on the Mac \(state.source)→\(to)")
                return self.translateOnDevice(rt, from: state.source, to: to, availability: availability)
            }
            let send = { [weak self] in
                guard let self, current() else { return }
                CraLog.note("page \(label) translate: by Chromium \(state.source)→\(to)")
                self.translateWithChromium(id, to: target)
            }
            let start = { [weak self, weak rt] in
                guard let self, let rt, current() else { return }
                guard rt.onDeviceTranslation != nil else { return send() }
                rt.onDeviceTranslation = nil
                self.evaluateForTranslation(rt, MobileTranslate.restoreScript) { _ in send() }
            }
            if self.store.settings.translateWithGoogle && !rt.browser.isIncognito { return start() }
            guard let window = rt.browser.containerView.window, window.attachedSheet == nil else { return }
            let alert = NSAlert()
            alert.messageText = L10n.tr("Translate this page with Google?")
            alert.informativeText = L10n.tr("This will send the page’s text to Google for translation. Allow this once?")
            alert.addButton(withTitle: L10n.tr("Cancel")).keyEquivalent = "\r"
            alert.addButton(withTitle: L10n.tr("Translate Once")).keyEquivalent = ""
            rt.translationConsent = alert.window
            CraLog.note("translate: asking before sending page text to Google")
            alert.beginSheetModal(for: window) { [weak rt, weak window] response in
                guard let rt, let window, rt.translationRequest == request else { return }
                rt.translationConsent = nil
                guard response == .alertSecondButtonReturn, rt.browser.containerView.window === window else {
                    CraLog.note("translate: canceled before sending page text")
                    return
                }
                start()
            }
        }
    }

    private func translateWithChromium(_ id: UUID, to target: String?) {
        let payload = target.map { ["target": $0] } ?? [:]
        guard let data = try? JSONEncoder().encode(payload), let params = String(data: data, encoding: .utf8) else { return }
        runTranslation(id, "Cra.translatePage", params: params)
    }

    /// The page menu's "Translate to <language>" (#1201): the engine hands it over, so it translates as the
    /// popover's Translate does, on the Mac when Apple can.
    func browserRequestsPageTranslation(_ browser: CraBrowser) {
        guard let id = tabID(of: browser) else { return }
        translatePage(id)
    }

    /// The page menu's "Translate “…”" on selected text: translated on the Mac by Apple's framework and shown in Cra's
    /// own popover at the selection (SelectionTranslator, #2131). Nothing leaves the Mac.
    func browser(_ browser: CraBrowser, requestsTranslationOfText text: String, at rect: NSRect) {
        guard tabID(of: browser) != nil else { return }
        SelectionTranslator.shared.present(text: text, atPageRect: rect, in: browser.containerView)
    }

    /// Arc's Show Original.
    func revertTranslation(_ id: UUID) {
        runtimes[id]?.cancelTranslationRequest()
        guard let rt = runtimes[id], let source = rt.translation, source.translated || source.pending else { return }
        if rt.onDeviceTranslation != nil {
            rt.onDeviceTranslation = nil
            delegate?.browserManagerDidUpdate(id)
            return evaluateForTranslation(rt, MobileTranslate.restoreScript) { [weak self] _ in
                CraLog.note("page \(rt.browser.isIncognito ? "(incognito)" : CraLog.host(source.url)) translate: original on the Mac")
                self?.delegate?.browserManagerTranslationToast(id, text: source.revertedToast)
            }
        }
        runTranslation(id, "Cra.revertTranslation", params: "{}") { [weak self] in
            self?.delegate?.browserManagerTranslationToast(id, text: source.revertedToast)
        }
    }

    /// Arc's Never Translate This Site: the host goes on the profile's never-translate list.
    func neverTranslateSite(_ id: UUID, _ never: Bool = true) {
        if never { runtimes[id]?.cancelTranslationRequest() }
        runTranslation(id, "Cra.neverTranslateSite", params: #"{"never":\#(never)}"#)
    }

    /// The page's text, translated on the Mac and written back in place (MobileTranslate's scripts, which keep
    /// the originals on the page for Show Original). The page's words never leave the Mac.
    private func translateOnDevice(_ rt: TabRuntime, from source: String, to target: String,
                                   availability: OnDeviceTranslation.Availability?) {
        guard let url = rt.chromiumTranslation?.url else { return }
        let page = OnDeviceTranslation.Page(url: url, target: target, pending: true)
        let request = rt.translationRequest
        rt.onDeviceTranslation = page
        delegate?.browserManagerDidUpdate(rt.tabID)
        let current = { [weak self, weak rt] () -> Bool in
            guard let self, let rt else { return false }
            return self.runtimes[rt.tabID] === rt && rt.translationRequest == request && rt.onDeviceTranslation == page
        }
        evaluateForTranslation(rt, "JSON.stringify(\(MobileTranslate.collectScript))") { [weak self, weak rt] json in
            guard let self, let rt, current() else { return }
            let texts = json.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
            guard !texts.isEmpty else { return self.finishOnDevice(rt, page, succeeded: false) }
            // Each part is written as it comes, so the top of the page reads translated while the rest is still
            // being translated (#1311); the end writes them all once more, in case a part's write was lost.
            var parts = 0
            OnDeviceTranslator.translate(texts, from: source, to: target, availability: availability, in: rt.browser.containerView.window?.contentView,
                                         progress: { [weak self, weak rt] part in
                guard let self, let rt, current() else { return }
                parts += 1
                if parts == 1 { CraLog.note("page \(rt.browser.isIncognito ? "(incognito)" : CraLog.host(page.url)) translate: first part \(part.count) of \(texts.count) on the Mac") }
                self.evaluateForTranslation(rt, MobileTranslate.applyScript(updates: part)) { _ in }
            }) { [weak self, weak rt] out in
                guard let self, let rt, current() else { return }
                guard let out, out.count == texts.count else {
                    // Parts already written go back to the page's own words: a failed translation leaves no half page.
                    guard parts > 0 else { return self.finishOnDevice(rt, page, succeeded: false) }
                    return self.evaluateForTranslation(rt, MobileTranslate.restoreScript) { [weak self, weak rt] _ in
                        guard let self, let rt, current() else { return }
                        self.finishOnDevice(rt, page, succeeded: false)
                    }
                }
                self.evaluateForTranslation(rt, MobileTranslate.applyScript(out)) { [weak self, weak rt] _ in
                    guard let self, let rt, current() else { return }
                    self.finishOnDevice(rt, page, succeeded: true)
                }
            }
        }
    }

    private func finishOnDevice(_ rt: TabRuntime, _ page: OnDeviceTranslation.Page, succeeded: Bool) {
        guard let chromium = rt.chromiumTranslation else { return }
        let state = OnDeviceTranslation.finished(chromium, page: page, succeeded: succeeded)
        rt.onDeviceTranslation = succeeded ? OnDeviceTranslation.Page(url: page.url, target: page.target, pending: false) : nil
        CraLog.note("page \(rt.browser.isIncognito ? "(incognito)" : CraLog.host(page.url)) translate: "
                    + "\(succeeded ? "translated" : "error") \(chromium.source)→\(page.target) on the Mac")
        if let toast = state.toast { delegate?.browserManagerTranslationToast(rt.tabID, text: toast) }
        delegate?.browserManagerDidUpdate(rt.tabID)
    }

    /// Runs `js` in Cra's isolated world of the page (where the originals stay between scripts); the
    /// completion gets its string result, on the main queue.
    private func evaluateForTranslation(_ rt: TabRuntime, _ js: String, then done: @escaping (String?) -> Void) {
        let request: [String: Any] = ["expression": js, "returnByValue": true, "userGesture": false]
        guard let data = try? JSONSerialization.data(withJSONObject: request), let params = String(data: data, encoding: .utf8) else { return done(nil) }
        rt.browser.evaluate(inIsolatedWorld: PageScript.world, params: params) { result, _ in
            let value = result.flatMap { $0.data(using: .utf8) }
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                .flatMap { ($0["result"] as? [String: Any])?["value"] }
            DispatchQueue.main.async { done((value as? String) ?? (value as? NSNumber)?.stringValue) }
        }
    }

    private func runTranslation(_ id: UUID, _ method: String, params: String, then done: (() -> Void)? = nil) {
        guard let rt = runtimes[id] else { return }
        let navigation = rt.browser.navigationStarts
        let request = rt.translationRequest
        rt.browser.sendDevToolsMethod(method, params: params) { [weak self, weak rt] result, error in
            DispatchQueue.main.async {
                guard let self, let rt, self.runtimes[id] === rt, rt.browser.navigationStarts == navigation,
                      rt.translationRequest == request, !rt.browser.isClosed else { return }
                if let error { CraLog.note("\(method) failed: \(error)") }
                if let result, var t = PageTranslation(json: result) {
                    if t.languages.isEmpty { t.languages = rt.chromiumTranslation?.languages ?? [] }
                    rt.chromiumTranslation = t
                    self.delegate?.browserManagerDidUpdate(id)
                }
                done?()
            }
        }
    }
}
