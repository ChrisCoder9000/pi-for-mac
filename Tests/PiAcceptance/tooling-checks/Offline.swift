import Foundation
import CraCore

@main @MainActor private enum Offline {
    static func main() async throws {
        let mode = CommandLine.arguments[1]
        let home = URL(fileURLWithPath: CommandLine.arguments[2])
        guard home.path.contains("/tooling-checks/isolated."), AppPaths.supportDir.path.contains("/tooling-checks/isolated.") else { exit(3) }
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        store.waitForSecondaryLoad()
        let first = store.orderedSpaces.first!
        func page(_ path: String, pin: Bool = false) -> UUID {
            store.createTab(url: "https://example.org/" + path, title: "Page " + String(path.prefix(while: { $0 != "?" })), in: first.id, pinned: pin, select: false).id
        }
        func folder(_ title: String, _ parent: UUID) -> UUID { store.createFolder(named: title, in: parent).id }
        func split(_ parent: UUID) -> UUID {
            let one = page("alpha?secret=hidden", pin: true), two = page("beta", pin: true)
            let pair = store.createSplit(with: [one,two], inPlace: true)!.id
            if store.item(pair)?.split?.orientation != .vertical { store.flipSplitOrientation(pair) }
            store.setSplitWidthFactors(pair, [one:0.35,two:0.65])
            store.moveItem(pair,to:parent,index:0)
            return pair
        }
        switch mode {
        case "sender":
            let profile = store.createProfile(name: "PRIVATE PROFILE")
            store.setProfile(profile.id,forSpace:first.id)
            let outer = folder("Research",first.pinnedContainerID)
            let inner = folder("Reference",outer)
            _ = split(inner)
            let omit = page("OMITTED",pin:true)
            store.rename(omit,to:"Omit this")
            let fav = page("PRIVATE-FAVORITE")
            store.addToFavorites(fav,in:first.id)
            _ = page("PRIVATE-TODAY")
            _ = store.createTab(url:"pinote:///" + UUID().uuidString,title:"PRIVATE",in:first.id)
            _ = store.createTab(url:"file:///fixture/PRIVATE",in:first.id)
            precondition(store.integrityProblems().isEmpty)
            let data = try JSONEncoder().encode(PiSpaceFile(store.document))
            try data.write(to: home.appendingPathComponent("input.json"))
            print("PASS S13 Native sender generated a nested vertical split, Favorite, Today tab and removable pin")
        case "recipient":
            let file = try JSONDecoder().decode(PiSpaceFile.self, from: Data(contentsOf: home.appendingPathComponent("out.json")))
            var plan = try file.plan()
            precondition(plan.spaces.count == 1 && plan.spaces[0].profile == nil && plan.tabCount == 2)
            let destination = store.createProfile(name:"Receiver")
            plan.spaces[0].profile = ImportedProfile(folder:"Receiver",name:"Receiver")
            plan.piDestinations = ["Receiver":.existing(destination.directoryName)]
            let result = store.apply(plan,includeArchive:false,includeSettings:false)
            precondition(result.spaces == 1 && result.tabs == 2 && store.space(result.spaceIDs[0])?.profileID == destination.id)
            store.flushSaves()
            let legacy = FolderShareLink.folder(from: versionOneLink)
            precondition(legacy?.title == "Trip" && legacy?.linkCount == 4)
            print("PASS S13 Clean second profile accepted the selected copy and decoded an existing version-one folder link with four addresses")
        case "reopen":
            let received = store.orderedSpaces.first { $0.profileID != nil }!
            let outer = store.children(of: received.pinnedContainerID)
            let inner = store.children(of: outer[0].id)
            let split = store.children(of: inner[0].id)
            precondition(outer.count == 1 && outer[0].displayTitle == "Research")
            precondition(inner.count == 1 && inner[0].displayTitle == "Reference")
            precondition(split.count == 1 && split[0].split?.orientation == .vertical)
            let rows = store.children(of: split[0].id)
            precondition(rows.map(\.tab?.url) == ["https://example.org/alpha","https://example.org/beta"])
            precondition(rows.map { split[0].split?.widthFactors[$0.id] } == [0.35,0.65])
            precondition(store.allTabs().count == 2 && store.integrityProblems().isEmpty)
            print("PASS S13 Restart preserved nesting, vertical panes in order and 35/65 weights. Only two approved URLs survived")
        case "group":
            store.settings.tidyTabs = true
            let sid = first.id
            let pin = page("fixed",pin:true)
            let manual = folder("Manual", first.pinnedContainerID)
            let nested = page("in-folder",pin:true)
            store.moveItem(nested,to:manual,index:0)
            let pair = split(manual)
            let panes = store.children(of: pair).map(\.id)
            let peer = store.createSpace(title:"Other",emoji:"",focus:false)
            store.setProfile(store.createProfile(name:"Second").id,forSpace:peer.id)
            let other = store.createTab(url:"https://other.invalid/private",in:peer.id,select:false).id
            let five = (0..<5).map { page(String($0)) }
            precondition(!store.canTidy(sid))
            let sixth = page("sixth")
            precondition(store.canTidy(sid))
            let loose = store.looseTodayTabs(sid).map(\.id)
            precondition(Set(loose) == Set(five + [sixth]))
            let service = TidyTabsService(generate: { request in
                precondition(request.tabIDs == loose && store.tidyingSpaces.contains(sid))
                store.archiveTab(sixth,reason:.manual)
                return .init(request: request, proposals: [.init(name:"Group",tabs:Array(0..<6))])
            },name:{_ in "Group"},modelAvailable:{true})
            let task = service.tidy(sid,store:store)!
            await task.value
            clock.advance(by:5)
            precondition(store.tabGroups(in:sid).count == 1 && Set(store.tabGroups(in:sid)[0].children) == Set(five))
            precondition(store.archive.contains{$0.item.id == sixth} && store.item(sixth) == nil)
            precondition(store.item(pin)?.parentID == first.pinnedContainerID && store.item(nested)?.parentID == manual && store.item(pair)?.parentID == manual)
            precondition(store.children(of:pair).map(\.id) == panes)
            precondition(store.spaceID(ofItem:other) == peer.id && store.undoTidy())
            precondition(store.item(first.todayContainerID)?.children == loose.filter { $0 != sixth })
            precondition(store.integrityProblems().isEmpty)
            print("PASS S25 Five loose tabs did not qualify, six did. Closure during generation preserved five remaining tabs, pin, manual folder, split and second profile. Undo restored order")
        case "title":
            store.settings.tidyTabTitles = true
            var request = 0
            let a = page("one")
            let b = page("two")
            for id in [a,b] { store.updateTab(id, title:"An extremely long original page title for an article") }
            let titles = TidyTitlesService(titleLayout: { _,_ in nil },generate:{ _,url,_ in
                request += 1
                if url.hasSuffix("/one") { store.rename(a,to:"My manual name") }
                return .init(filtered:"Brief",rewritten:"Brief")
            },modelAvailable:{true})
            store.tabPinned = { id in titles.tabPinned(id,store:store) }
            store.pinTab(a); store.pinTab(b)
            for _ in 0..<100 where request < 2 { await Task.yield() }
            precondition(request == 2)
            clock.advance(by:4)
            precondition(store.item(a)?.title == "My manual name" && store.item(b)?.title == "Brief")
            store.flushSaves()
            print("PASS S26 Explicit manual rename during a delayed title request prevailed. The other pin took the local short title")
        case "verify-title","undo-title":
            let a = store.allTabs().first { $0.tab?.savedURL == "https://example.org/one" }!
            let b = store.allTabs().first { $0.tab?.savedURL == "https://example.org/two" }!
            precondition(a.title == "My manual name" && store.isPinned(a.id) && store.isPinned(b.id))
            if mode == "verify-title" {
                precondition(b.title == "Brief")
                store.rename(b.id,to:nil)
                store.flushSaves()
                print("PASS S26 First restart preserved both names and both addresses. Used the same reset as Use Page Title")
            } else {
                precondition(b.title == nil && b.displayTitle.contains("original"))
                print("PASS S26 Second restart preserved the manual pin and reverted the generated title to the original")
            }
        case "merge":
            let parent = folder("Before",first.pinnedContainerID)
            let destination = folder("Move here",first.pinnedContainerID)
            let pair = split(parent)
            let archived = page("close")
            let p = store.createProfile(name:"Work")
            store.setProfile(p.id, forSpace:first.id)
            let duplicate = store.createSpace(title:"Work",emoji:"",focus:false)
            store.setProfile(store.createProfile(name:"Work").id,forSpace:duplicate.id)
            var one = store.space(first.id)!
            one.title = "Work"
            store.updateSpace(one)
            let base = store.document
            store.moveItem(pair,to:destination,index:0)
            let left = store.document
            store.replace(document:base)
            store.rename(parent,to:"After")
            store.archiveTab(archived,reason:.manual)
            let right = store.document
            for (a,b) in [(left,right),(right,left)] {
                let merged = SidebarMerge.merge(base:base,local:a,remote:b)
                store.replace(document:merged)
                precondition(store.item(pair)?.parentID == destination && store.item(parent)?.title == "After")
                precondition(store.item(archived) == nil && store.item(pair)?.children.count == 2)
                precondition(store.space(first.id)?.profileID == p.id && store.space(duplicate.id)?.profileID != p.id)
                precondition(store.integrityProblems().isEmpty)
            }
            print("PASS S05 Both orderings preserved distinct Work identities, split move, independent rename and archive. No concurrent deletion conflict copy tested")
        default: exit(4)
        }
    }
}
