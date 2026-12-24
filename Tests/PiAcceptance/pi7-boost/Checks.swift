import Foundation
import JavaScriptCore
import CraCore

@main @MainActor enum Check {
    static let named=UUID(uuidString:"70000000-0000-0000-0000-000000000001")!
    static let site="fixture.invalid", url="https://fixture.invalid/start"
    static let marker="window.marker = (window.marker || 0) + 1"
    static func testScript(_ js:String) {
        for (host,proto,frame,hit) in [(site,"https:",false,true),(site,"http:",false,true),
            ("other.invalid","https:",false,false),("badfixture.invalid","https:",false,false),
            ("fixture.invalid.other","https:",false,false),(site,"https:",true,false),(site,"ftp:",false,false)] {
            let context=JSContext()!
            context.evaluateScript("var window=this; window.top=" + (frame ? "{}":"window") + "; var location={hostname:'\(host)',protocol:'\(proto)'}")
            context.evaluateScript(js)
            precondition(context.objectForKeyedSubscript("marker").toInt32()==(hit ? 1:0))
        }
    }
    static func main() throws {
        defer {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.6));waitForPersistenceWrites()}
        let app=NSApp.delegate as! AppDelegate
        app.install()
        let home=BoostStore.shared, work=BoostStore.profile(named)
        let parent=CraBrowser(), browser=CraBrowser(), hidden=CraBrowser(), container=CraBrowser(), unknown=CraBrowser()
        browser.profilePath="fixture-profile"; container.profilePath="fixture-container"
        hidden.isIncognito=true; unknown.profilePath="unknown"
        precondition(app.store.boosts(for:parent) === home && app.store.boosts(for:browser) === work)
        precondition(app.store.boosts(for:container) === work && app.store.boosts(for:hidden)==nil && app.store.boosts(for:unknown)==nil)
        let personal=BuiltInBoosts.saved(home.boosts)
        let namedItems=BuiltInBoosts.saved(work.boosts)
        let builtin=BuiltInBoosts.all.first!.id
        let tab=PageStyle(), peek=PageStyle()
        switch CommandLine.arguments[1] {
        case "add":
            precondition(personal.isEmpty && namedItems.isEmpty)
            var one=Boost(host:site,name:"Home")
            one.css="#home{color: red}"; one.textScale=1.1
            var two=Boost(host:site,name:"Work")
            two.css="#work{color: blue}";two.zapped=[".ad"];two.js=marker;two.textScale=1.25
            home.add(one);work.add(two)
            home.setEnabled(builtin,false)
            var notifications=0
            BoostStore.scopedChanged={_,_,_ in notifications+=1}
            try exerciseRecovery(two)
            precondition(notifications==0 && BuiltInBoosts.saved(home.boosts).count==1)
            precondition(work.editorBoost(for:url,id:one.id)==nil)
            precondition(BuiltInBoosts.saved(work.boosts).count==2)
            print("PASS separate storage, two profile destinations, removed profile refused, retry without duplication, visual fields and inert source")
        case "inspect":
            precondition(personal.count==1 && namedItems.count==2)
            precondition(home.boost(builtin)?.enabled==false && work.boost(builtin)?.enabled==true)
            let current=namedItems.first{$0.enabled}!, staged=namedItems.first{!$0.enabled}!
            precondition(staged.pendingSource?.js==marker && staged.js.isEmpty && staged.zapped.isEmpty && staged.css.isEmpty)
            tab.applyBoost(to:parent);peek.applyBoost(to:browser)
            precondition(parent.styles.last?.contains("#home")==true && browser.styles.last?.contains("#work")==true)
            precondition(parent.size==1.1 && browser.size==1.25)
            precondition(parent.scripts.isEmpty && browser.scripts.count==1)
            testScript(browser.scripts[0])
            let expanded=peek
            expanded.reapplyBoost(to:browser,host:site)
            precondition(browser.scripts.count==1)
            for denied in [hidden,unknown] {
                PageStyle().applyBoost(to:denied)
                precondition(denied.styles.isEmpty && denied.scripts.isEmpty && denied.tint==nil && denied.size==nil)
            }
            precondition(work.editorBoost(for:"https://sub.fixture.invalid/",id:current.id)==current)
            precondition(work.editorBoost(for:"https://notfixture.invalid/",id:current.id)==nil)
            precondition(Boost.onSite(of:"file://fixture.invalid/data",from:[current]).isEmpty)
            let m=Model(boost:current,source:work)
            BoostEditorController.editing=m
            work.editorOpened(current.id)
            let tools=Tools()
            tools.active=browser;precondition(tools.permitted)
            tools.active=parent;precondition(!tools.permitted)
            tools.active=hidden;precondition(!tools.permitted)
            tools.active=browser;browser.currentURL="https://other.invalid/"
            precondition(!tools.permitted)
            expanded.applyBoost(to:browser)
            precondition(browser.styles.last=="" && browser.scripts.count==1)
            browser.currentURL=url
            precondition(tools.permitted)
            expanded.applyBoost(to:browser)
            precondition(browser.scripts.count==2)
            m.change{$0.brightness=73;$0.saturation=10;$0.invert=true;$0.strength=0.65;$0.contrast=25}
            expanded.reapplyBoost(to:browser,host:site)
            precondition(browser.scripts.count==2 && home.boost(personal[0].id)==personal[0])
            let visual=m.boost
            try JSONEncoder().encode(["css":visual.stylesheet, "script":browser.scripts[0],"adopt":browser.adoptions[0]])
                .write(to:AppPaths.supportDir.appendingPathComponent("media.json"))
            m.resetAll()
            precondition(m.boost.isUntouched && m.boost.id==current.id && work.boost(current.id)==m.boost)
            m.undo();precondition(m.boost==visual)
            work.editorClosed(current.id)
            let other=work.editorBoost(for:url,id:nil)!
            precondition(other.id != current.id && work.boost(current.id)?.enabled==false)
            work.editorClosed(other.id)
            precondition(work.boost(other.id)==nil && work.boost(current.id)?.enabled==true)
            work.setEnabled(current.id,false)
            expanded.reapplyBoost(to:browser,host:site)
            precondition(browser.styles.last=="" && browser.tint==nil && home.boost(personal[0].id)?.enabled==true)
            print("PASS reload, built-ins, sizes, private and container scope, subdomains, frames, redirects, editor reset, undo, transient creation and live page handoff")
        case "remove":
            precondition(personal.count==1 && namedItems.count==2 && namedItems.allSatisfy{!$0.enabled})
            for b in namedItems { work.delete(b.id) }
            print("PASS independent toggles and removal")
        default:
            precondition(personal.count==1 && namedItems.isEmpty)
            print("PASS restart after deletion")
        }
    }
}
