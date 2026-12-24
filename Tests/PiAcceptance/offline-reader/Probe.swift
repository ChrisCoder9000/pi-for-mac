import Foundation
import CraCore
@MainActor final class NSWindow { var attachedSheet: NSWindow? }
@MainActor final class MainWindow {
 let window:NSWindow?=NSWindow()
 func showToast(_ message:String) {}
}
@MainActor final class AppDelegate {
 let main:MainWindow?=MainWindow()
 var target:BoostStore? = .shared
 func boostDestination(for window:NSWindow)->BoostStore? {
    window === main?.window ? target : nil
 }
 var mainWindows:[MainWindow] { [main!] }
 let store=AppComposition(clock:ManualScheduler()).store
}
@MainActor enum NSApp { static let delegate: AnyObject? = AppDelegate() }
struct DialogAction {
 init(_ text:String) {}
 static let cancel=DialogAction("Cancel")
}
enum Response { case alertFirstButtonReturn, cancel }
@MainActor final class AppDialog {
 static var next:Response = .cancel
 static var beforeReply:(()->Void)?
 static var last = "", approvals=0
 let options:[DialogAction]
 init(title:String,message:String,actions:[DialogAction]=[]) {
    Self.last=title+"\n"+message
    options=actions
 }
 func present(over window:NSWindow, completion:(Response)->Void) {
    if !options.isEmpty { Self.approvals += 1 }
    let callback=Self.beforeReply
    Self.beforeReply=nil
    callback?()
    completion(Self.next)
 }
}
@main @MainActor enum Probe {
 static func main() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1])
    let app=NSApp.delegate as! AppDelegate
    for engine in ["chromium","webkit"] {
       let data=try Data(contentsOf:root.appendingPathComponent(engine+".json"))
       let file=try JSONDecoder().decode(PiSpaceFile.self,from:data)
       let plan=try file.plan()
       precondition(plan.spaces.count==1 && plan.tabCount==2)
       precondition(plan.spaces[0].pinned[0].split != nil && plan.spaces[0].profile == nil)
       let result=app.store.apply(plan,includeArchive:false,includeSettings:false)
       precondition(result.tabs==2 && result.spaces==1 && app.store.integrityProblems().isEmpty)
       print("PASS",engine,"saved copy imports into isolated Pi store with one split, two tabs and no profile")
    }
    var record=Boost(host:"example.invalid",name:"Ink")
    record.css = "body { color: #006042; }"
    record.js = "THIS_VALUE_MUST_NEVER_TRAVEL"
    let shared=SharedBoost(record)
    let link=shared.installURL!
    let round=SharedBoost.from(link:link)!
    precondition(round.boost().js.isEmpty && round.boost().css==record.css)
    precondition(SharedBoost.from(link:shared.link!)?.boost().css==record.css)
    print("PASS web and install link formats retain color CSS and omit JavaScript")
    let store=BoostStore.shared
    var events:[String]=[]
    BoostStore.changed={host,_ in events.append(host)}
    app.store.settings.boostsEnabled=false
    let before=store.boosts
    AppDialog.next = .alertFirstButtonReturn
    let other = BoostStore.profile(UUID())
    app.target = nil
    BoostInstall.offer(link,over:nil,from:"private fixture")
    precondition(AppDialog.approvals==0 && store.boosts==before && events.isEmpty)
    app.target = store
    AppDialog.beforeReply = { app.target = other }
    BoostInstall.offer(link,over:nil,from:"changed profile")
    precondition(AppDialog.last.contains("Profile · "+app.store.profileName(nil)))
    precondition(store.boosts==before && events.isEmpty && BuiltInBoosts.saved(other.boosts).isEmpty)
    precondition(!app.store.settings.boostsEnabled)
    print("PASS private destination rejected, changing profiles during approval left both stores untouched")
    app.target = store
    AppDialog.next = .cancel
    BoostInstall.offer(link,over:nil,from:"offline fixture")
    precondition(AppDialog.last.contains(record.host) && AppDialog.last.contains(record.name))
    precondition(AppDialog.last.contains(record.css) && !AppDialog.last.contains(record.js))
    var detailed = shared
    detailed.strength = 0.6
    detailed.hue = 0.25
    detailed.invert = true
    detailed.contrast = 55
    detailed.brightness = 32
    detailed.saturation = 80
    detailed.font = "Georgia"
    detailed.textScale = 1.25
    detailed.textCase = "lower"
    detailed.zapped = [".promo", "#badge"]
    BoostInstall.offer(detailed.installURL!,over:nil,from:"offline fixture")
    for marker in ["Tint", "90°", "60%", "Invert lightness", "Contrast", "Brightness", "Saturation",
                   "Georgia", "125", "Case", ".promo", "#badge", record.css, record.host] {
        precondition(AppDialog.last.contains(marker),marker)
    }
    print("PASS S14 site, tint, advanced colors, text, both Zap rules and literal CSS shown before approval")

    precondition(store.boosts==before && events.isEmpty && !app.store.settings.boostsEnabled)
    print("PASS Cancel left BoostStore unchanged, no reapplication callback or settings change")
    var bad=shared
    bad.css="@font-face { font-family: Exterior; src: url(https://font.invalid/a.woff2); }"
    precondition(!bad.problems.isEmpty && bad.link==nil && bad.installURL==nil)
    AppDialog.next = .alertFirstButtonReturn
    let asks=AppDialog.approvals
    BoostInstall.offer(SharedBoost.installScheme+":"+bad.payload!,over:nil,from:"fixture")
    precondition(AppDialog.approvals==asks && store.boosts==before && events.isEmpty)
    for blocked in ["@import 'https://external.invalid/';", "body {background-image:url(https://external.invalid/)}"] {
        bad.css=blocked
        BoostInstall.offer(SharedBoost.installScheme+":"+bad.payload!,over:nil,from:"fixture")
        precondition(AppDialog.approvals==asks && store.boosts==before && events.isEmpty)
    }
    var scriptOnly=record
    scriptOnly.css=""
    precondition(SharedBoost(scriptOnly).installURL==nil)
    print("PASS remote fonts, imports and images refused before approval, no BoostStore change or script-only link")
    BoostInstall.offer(link,over:nil,from:"fixture")
    let stored=store.boost(forHost:record.host)!
    precondition(events == [record.host] && stored.css==record.css && stored.js.isEmpty && stored.enabled && app.store.settings.boostsEnabled)
    print("PASS approval installed only the visual style and triggered one host callback")
    let rootURL=URL(fileURLWithPath:"boosts",isDirectory:true)
    let dirs=try FileManager.default.contentsOfDirectory(at:rootURL,includingPropertiesForKeys:nil).filter{!$0.lastPathComponent.contains(".")}
    var checked=0
    for d in dirs {
      let raw=try Data(contentsOf:d.appendingPathComponent("boost.json"))
      let g=SharedBoost.from(json:raw)!
      precondition(g.problems.isEmpty && g.boost().js.isEmpty && SharedBoost.from(link:g.installURL!)?.boost().js.isEmpty==true)
      AppDialog.next = .cancel
      let previous=store.boosts
      BoostInstall.offer(g.installURL!,over:nil,from:"gallery")
      precondition(AppDialog.last.contains(BoostInstall.styleReview(g)) && store.boosts == previous && events.count == 1)
      checked += 1
    }
    precondition(checked>=10)
    print("PASS",checked,"bundled gallery records parse with the same visual-only schema")
 }
}
