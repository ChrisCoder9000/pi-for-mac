import Foundation

private actor FakePiAI: PiAITransport {
    var requests: [URLRequest] = []
    var status = 200
    func replyStatus(_ code: Int) { status = code }
    func post(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        let json: String
        switch request.url?.host {
        case "api.openai.com":
            json = #"{"output":[{"type":"message","content":[{"type":"output_text","text":"ok"}]}]}"#
        case "api.anthropic.com":
            json = #"{"content":[{"type":"thinking","text":"hidden"},{"type":"text","text":"ok"}]}"#
        case "generativelanguage.googleapis.com":
            json = #"{"candidates":[{"content":{"parts":[{"thought":true,"text":"hidden"},{"text":"ok"}]}}]}"#
        default: fatalError("Unexpected destination")
        }
        return (Data(json.utf8), status)
    }
}

private actor ScenarioProvider: PiAITransport {
    var payload: String
    var status: Int
    var attempts = 0
    var responder: CheckedContinuation<Void, Never>?
    init(_ payload: String, status: Int = 200) { self.payload = payload; self.status = status }
    func resume() { responder?.resume(); responder = nil }
    func post(_ request: URLRequest) async throws -> (Data, Int) {
        attempts += 1
        if payload == "timeout" { throw URLError(.timedOut) }
        if payload == "pause" { await withCheckedContinuation { responder = $0 } }
        return (Data(payload.utf8), status)
    }
}

@main
struct PiAIProviderTests {
    @MainActor static func pageOwnership() async throws {
        let mock = FakePiAI()
        let owner = MainWindowController()
        let browser = owner.currentBrowser!
        func make(_ fromPage: Bool) -> PiAIModel {
            let origin = PiAIOrigin.capture(owner, fromPage: fromPage)!
            let model = PiAIModel(origin: origin, transport: mock)
            precondition(model.provider == .apple && model.excerpt.isEmpty && !model.enabled && model.review == nil)
            model.provider = .openAI
            model.enabled = true
            model.key = "test-key"
            model.model = "test-only"
            model.question = "What does this mean?"
            model.instructions = "Keep the answer concise."
            model.preview()
            precondition(model.review?.text == "What does this mean?\n\nInstructions\nKeep the answer concise.")
            return model
        }
        let noPage = MainWindowController()
        noPage.browsers.page = nil
        precondition(PiAIOrigin.capture(noPage, fromPage: true) == nil)
        let empty = PiAIOrigin.capture(noPage)!
        precondition(empty.readSelection == nil && empty.isCurrent())
        noPage.browsers.page = .init()
        precondition(!empty.isCurrent())
        for fromPage in [true, false] {
            owner.isIncognito = true
            precondition(PiAIOrigin.capture(owner, fromPage: fromPage) == nil)
            owner.isIncognito = false
            owner.store.isPrivate = true
            precondition(PiAIOrigin.capture(owner, fromPage: fromPage) == nil)
            owner.store.isPrivate = false
            owner.browsers.page?.incognito = true
            precondition(PiAIOrigin.capture(owner, fromPage: fromPage) == nil)
            owner.browsers.page?.incognito = false
            for mutation in ["tab","awayAndBack","reload","url","profile","space","private","closed","focus","submitThenChange"] {
                let model = make(fromPage)
                switch mutation {
                case "tab": owner.browsers.page?.tabID = UUID()
                case "awayAndBack": owner.browsers.askOnPageFocusRevision += 2
                case "reload": owner.browsers.page?.navigationRevision += 1
                case "url": owner.browsers.page?.url.append("#new")
                case "profile": owner.store.profile.append("x")
                case "space": owner.focusedSpaceID = UUID()
                case "private": owner.isIncognito = true
                case "closed": owner.window?.isVisible = false
                case "focus": owner.app.main = nil
                case "submitThenChange":
                    model.submit()
                    owner.browsers.askOnPageFocusRevision += 1
                    for _ in 0..<32 { await Task.yield() }
                default: preconditionFailure()
                }
                model.submit()
                precondition(model.retired && model.review == nil && !model.enabled && !model.busy && model.key.isEmpty)
                precondition(model.question.isEmpty && model.excerpt.isEmpty && model.instructions.isEmpty)
                owner.isIncognito = false
                owner.window?.isVisible = true
                owner.app.main = owner
                model.submit()
                precondition(model.retired)
            }
            for mutation in ["provider","model","question","excerpt","instructions","key","disabled","cancel"] {
                let model = make(fromPage)
                switch mutation {
                case "provider": model.provider = .anthropic
                case "model": model.model += "2"
                case "question": model.question += "2"
                case "excerpt": model.excerpt += "2"
                case "instructions": model.instructions += "2"
                case "key": model.key += "2"
                case "disabled": model.enabled = false
                case "cancel": model.invalidate()
                default: preconditionFailure()
                }
                precondition(model.review == nil)
                model.submit()
                precondition(!model.busy)
            }
        }
        precondition(browser.reads == 0)
        let source = make(true)
        owner.store.settings.askOnPage = false
        source.submit()
        precondition(source.retired)
        owner.store.settings.askOnPage = true
        let sentBefore = await mock.requests.count
        precondition(sentBefore == 0)
        print("PASS S30 Two entry points rejected 20 stale browser contexts and 16 changed reviews, including a change between click and dispatch. No reads or sends.")
        let stale = make(true)
        stale.invalidate()
        stale.useSelection()
        owner.browsers.askOnPageFocusRevision += 1
        let selection = #"{"result":{"type":"string","value":"Visible passage"}}"#
        browser.completion?(selection, nil)
        for _ in 0..<20 { await Task.yield() }
        precondition(stale.excerpt.isEmpty && stale.retired)
        let live = make(true)
        live.invalidate()
        live.useSelection()
        live.excerpt = "New edit"
        browser.completion?(selection, nil)
        for _ in 0..<20 { await Task.yield() }
        precondition(live.excerpt == "New edit")
        live.useSelection()
        browser.completion?(selection, nil)
        for _ in 0..<100 where live.excerpt != "Visible passage" { await Task.yield() }
        precondition(live.excerpt == "Visible passage" && browser.reads == 3)
        live.preview()
        let text = live.review!.text
        precondition(text == "What does this mean?\n\nSelected text\nVisible passage\n\nInstructions\nKeep the answer concise.")
        live.submit()
        live.submit()
        for _ in 0..<1000 where live.busy { await Task.yield() }
        precondition(live.answer == "ok" && !live.busy)
        let sent = await mock.requests
        precondition(sent.count == 1)
        let body = try JSONSerialization.jsonObject(with: sent[0].httpBody!) as! [String:Any]
        precondition(body["input"] as? String == text && body.count == 4)
        let raw = String(decoding: sent[0].httpBody!, as: UTF8.self)
        precondition(!raw.contains("hidden-token") && !raw.contains("local-profile") && !raw.contains("test-key"))
        print("PASS S30 Late selection discarded on navigation or edits. Exact question, excerpt and instructions reached the fake provider once, without hidden page or profile fields.")
    }

    @MainActor static func main() async throws {
        try await pageOwnership()
        let mock = FakePiAI()
        let approval = PiAIApproval()
        let key = "test-only"
        let providers: [PiAIProvider] = [.openAI, .anthropic, .gemini]
        for (index, provider) in providers.enumerated() {
            let draft = PiAIRequest(provider: provider, model: "fixture-1.0", question: "Test?", excerpt: "Selected")
            let edited = PiAIRequest(provider: provider, model: draft.model, question: "Another", excerpt: draft.excerpt)
            func refused(_ request: PiAIRequest, enabled: Bool = true) async throws {
                do {
                    _ = try await approval.send(request, enabled: enabled, key: key, transport: mock)
                    fatalError("Missing or stale approval")
                } catch PiAIError.permission {}
            }
            do { try approval.review(draft, enabled: false); fatalError("Disabled") } catch PiAIError.permission {}
            try await refused(draft)
            try approval.review(draft, enabled: true)
            try await refused(edited)
            try approval.review(draft, enabled: true)
            approval.cancel()
            try await refused(draft)
            try approval.review(draft, enabled: true)
            try await refused(draft, enabled: false)
            try approval.review(draft, enabled: true)
            let answer = try await approval.send(draft, enabled: true, key: key, transport: mock)
            precondition(answer == "ok")
            try await refused(draft)
            let calls = await mock.requests
            precondition(calls.count == index + 1)
            let request = calls.last!
            precondition(request.url?.host == provider.host && request.url?.scheme == "https")
            precondition(request.url?.query == nil && !request.httpShouldHandleCookies && request.httpMethod == "POST")
            let object = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            precondition(object["tools"] == nil && object["history"] == nil && !String(decoding: request.httpBody!, as: UTF8.self).contains(key))
            let text: String?
            switch provider {
            case .apple: fatalError()
            case .openAI:
                text = object["input"] as? String
                precondition(object["store"] as? Bool == false && request.value(forHTTPHeaderField: "Authorization") == "Bearer " + key)
            case .anthropic:
                text = (object["messages"] as? [[String: String]])?.first?["content"]
                precondition(request.value(forHTTPHeaderField: "x-api-key") == key)
            case .gemini:
                let entry = (object["contents"] as? [[String: Any]])?.first
                text = (entry?["parts"] as? [[String: String]])?.first?["text"]
                precondition(request.value(forHTTPHeaderField: "x-goog-api-key") == key)
            }
            precondition(text == draft.text)
        }
        let apple = PiAIRequest(provider: .apple, model: "", question: "test", excerpt: "")
        do { try approval.review(apple, enabled: true); fatalError("Local sent to remote") } catch PiAIError.permission {}
        let invalid = PiAIRequest(provider: .gemini, model: "../other", question: "test", excerpt: "")
        do { try approval.review(invalid, enabled: true); fatalError("Invalid model") } catch PiAIError.invalidModel {}
        let valid = PiAIRequest(provider: .anthropic, model: "fixture", question: "test", excerpt: "")
        await mock.replyStatus(429)
        try approval.review(valid, enabled: true)
        do {
            _ = try await approval.send(valid, enabled: true, key: key, transport: mock)
            fatalError("Quota error ignored")
        } catch PiAIError.rateLimit {}
        let count = await mock.requests.count
        precondition(count == 4)
        let gemini = PiAIRequest(provider: .gemini, model: "fixture", question: "Test?", excerpt: "Chosen text")
        let openAI = PiAIRequest(provider: .openAI, model: "fixture", question: "Test?", excerpt: "Chosen text")
        func reject(_ item: PiAIRequest, _ transport: ScenarioProvider, _ expected: PiAIError, _ key: String = "fixture") async throws {
            try approval.review(item, enabled: true)
            do { _ = try await approval.send(item, enabled: true, key: key, transport: transport); fatalError("unexpected answer") }
            catch let reason as PiAIError { precondition(reason == expected) }
            let calls = await transport.attempts
            precondition(calls == (key.isEmpty ? 0 : 1))
        }
        try await reject(openAI, ScenarioProvider(""), .invalidKey, "")
        try await reject(openAI, ScenarioProvider("", status: 429), .rateLimit)
        try await reject(gemini, ScenarioProvider(#"{"promptFeedback":{"blockReason":"SAFETY"}}"#), .blocked)
        try await reject(gemini, ScenarioProvider(#"{"candidates":[{"finishReason":"SAFETY","content":{"parts":[{"text":"do not display"}]}}]}"#), .blocked)
        try await reject(gemini, ScenarioProvider("", status: 404), .modelUnavailable)
        try await reject(gemini, ScenarioProvider("timeout"), .timedOut)
        try await reject(gemini, ScenarioProvider("", status: 504), .timedOut)
        let held = ScenarioProvider("pause")
        try approval.review(valid, enabled: true)
        let inFlight = Task { try await approval.send(valid, enabled: true, key: key, transport: held) }
        while await held.attempts == 0 { await Task.yield() }
        approval.cancel()
        await held.resume()
        do { _ = try await inFlight.value; fatalError("revoked answer") } catch is CancellationError {}
        print("PASS   Provider-specific quota, missing key, blocked candidate, blocked prompt, missing model, timeout and in-flight cancellation")
        print("PASS   Local-only model guard, three API payloads, consent, edits, cancellation, revocation, replay and provider failure. Mock requests only.")
    }
}
