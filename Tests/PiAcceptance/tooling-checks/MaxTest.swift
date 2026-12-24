import Foundation
import CraCore
struct Button {
    let press: () -> Void
    init(_ title: String, _ action: @escaping () -> Void) { press = action }
    func disabled(_ disabled: Bool) { if !disabled { press() } }
}
final class Store {
    var settings: AppSettings
    init(_ settings: AppSettings) { self.settings = settings }
}
struct StatusSource { let status: AppleIntelligenceStatus }
private actor Requests: PiAITransport {
    var count = 0
    func post(_ request: URLRequest) async throws -> (Data, Int) { count += 1; throw PiAIError.offline }
}
@main enum WatchTest {
    @MainActor static func main() async throws {
        let file = AppPaths.file("settings.json")
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(#"{"tidyTabs":false,"unknownPreviousField":1}"#.utf8).write(to:file)
        let old = JSONStore<AppSettings>("settings.json").load { fatalError("Settings did not decode") }
        func noNetwork(_ s:AppSettings) -> Bool { !s.instantLinks && !s.notifyMe && !s.fiveSecondPreviews && !s.chatGPTInCommandBar }
        func switches(_ s: AppSettings) -> [Bool] { [s.askOnPage,s.groupAutoColor,s.groupEmoji,s.tidyTabs,s.tidyDownloads,s.tidyTabTitles,s.responsiveTabTitles,s.tidyGroupNames] }
        precondition(noNetwork(old) && switches(old).allSatisfy{ !$0 })
        let recorder = Requests()
        let f = Fixture()
        f.enabled = old.notifyMe
        f.site.serve(before)
        let profile = UUID()
        let watch = f.watch(profile:profile)
        let store = Store(old)
        let statuses: [AppleIntelligenceStatus] = [.off,.preparing,.needsAppleSilicon,.needsAppleSiliconCopy,.notOfferedToApps,.needsNewerMacOS,.unavailable,.available]
        for state in statuses {
            let enabled = state == .available
            precondition((MaxMasterSwitch.reason(state)?.isEmpty == false) == !enabled)
            press(.init(status:state),store)
            precondition(switches(store.settings).allSatisfy{ $0 == enabled } && noNetwork(store.settings))
            f.enabled = store.settings.notifyMe
            f.model.available = enabled
            await f.advance(PageWatchService.tickInterval*2)
            let approval = PiAIApproval()
            for provider in [PiAIProvider.openAI,.anthropic,.gemini] {
                let question = PiAIRequest(provider:provider,model:"test",question:"Sample",excerpt:"")
                do { _ = try await approval.send(question,enabled:true,key:"fake",transport:recorder); fatalError("No approval provided") }
                catch PiAIError.permission {}
            }
            press(.init(status:state),store)
            precondition(switches(store.settings).allSatisfy{ !$0 } && noNetwork(store.settings))
        }
        let count = await recorder.count
        precondition(count == 0 && f.site.loads.isEmpty)
        let rows = ArcHabitsImport.values(in:["hoverCardsEnabled":true, "instantLinksEnabled":true])
        precondition(rows.count == 2)
        ArcHabitsImport.applyLocal(rows,to:&store.settings)
        precondition(noNetwork(store.settings))
        var external = old
        external.notifyMe = true; external.fiveSecondPreviews = true; external.chatGPTInCommandBar = true; external.instantLinks = true
        precondition(noNetwork(external.forSync()) && noNetwork(old.applyingSynced(external)))
        print("PASS S22 Eight availability states and the real Max switch action. Eight local tools enabled only if available. No network permission granted on toggle, import or sync. No recorded site load or external provider request in 24 unapproved sends.")
        store.settings.notifyMe = true
        f.enabled = store.settings.notifyMe
        f.model.available = false
        await f.advance(3700)
        precondition(f.site.loads.isEmpty && f.center.posted.isEmpty)
        f.model.available = true
        await f.advance(120)
        precondition(f.site.loads.count == 1 && f.current(watch.id)?.snapshot == before)
        precondition(f.site.loads.first?.profilePath == "/profiles/" + profile.uuidString && f.site.loads.first?.url == kettle)
        f.site.serve(after)
        await f.untilDue(watch.id)
        precondition(f.center.posted.count == 1 && f.shown.count == 1 && f.current(watch.id)?.snapshot == after)
        f.site.hold = true
        f.site.serve(before)
        f.service.checkNow(id:watch.id)
        await f.settle()
        precondition(f.site.isHolding && f.site.loads.count == 3)
        f.service.remove(id:watch.id)
        f.site.release()
        f.site.hold = false
        await f.settle()
        f.service.flush(); f.service.stop()
        f.makeService()
        precondition(f.current(watch.id) == nil)
        for avail in [false,true] {
            f.model.available = avail
            f.service.checkNow(id:watch.id)
            await f.advance(86400)
        }
        precondition(f.site.loads.count == 3 && f.center.posted.count == 1 && f.shown.count == 1)
        print("PASS S36 Old settings left new tools and Notify Me off. No loads without a model. Only one selected profile and page checked, one price change delivered. Removal mid-check persisted across restart and two simulated days with no additional load or notification.")
    }
}
