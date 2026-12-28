import Foundation
import CraCore

// Production storage, archive reader and page payload builder on a synthetic website.
@main @MainActor enum Check {
    static let site = "fixture.invalid"
    static let url = "https://fixture.invalid/page"
    static let css = "#sample { color: rgb(1, 23, 45) !important; }"
    static let selector = ".dismissed"
    static let script = "document.body.dataset.reviewed = 'yes'"
    static let root = AppPaths.supportDir
    static let store = BoostStore.shared
    static var copies: [Boost] { BuiltInBoosts.saved(store.boosts) }
    static func payload(_ label: String) throws {
        let options = Boost.onPage(at: url, from: store.boosts,
                                   previewing: store.previewing, engineTints: false)
        let result = ["css": options?.css ?? "", "js": options?.js ?? ""]
        try JSONEncoder().encode(result).write(to: root.appendingPathComponent(label + ".json"))
    }

    static func main() throws {
        let stage = CommandLine.arguments[1]
        var events = [(String,Bool)]()
        BoostStore.changed = { events.append(($0,$1)) }
        defer {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.8))
            waitForPersistenceWrites()
        }
        switch stage {
        case "create":
            precondition(copies.isEmpty)
            var style = Boost(host: site, name: "Sample")
            style.css = css; style.js = script; style.zapped = [selector]
            style.font = 9; style.brightness = 55
            let data = try PiDocumentArchive(boosts: [style]).encoded()
            let source = root.appendingPathComponent("private.json")
            try data.write(to: source)
            let gallery = root.appendingPathComponent("look.json")
            try JSONEncoder().encode(SharedBoost(style)).write(to: gallery)
            let bad = root.appendingPathComponent("unsupported.json")
            try Data(#"{"host":"invalid/host","css":".a {color:red}"}"#.utf8).write(to: bad)
            let batch = PiDocumentReader.read([source, gallery, bad])
            let recovered = batch.documents.boosts
            precondition(recovered.count == 2 && !batch.issues.isEmpty && recovered.first == style)
            precondition(recovered[1].css == css && recovered[1].js.isEmpty && recovered[1].font == 9)
            precondition(copies.isEmpty && events.isEmpty)
            try store.recoverAppearance(recovered[1])
            let temp = copies[0]
            precondition(!temp.enabled && temp.pendingSource?.css == css && temp.pendingSource?.js == "")
            store.delete(temp.id)
            precondition(copies.isEmpty && events.isEmpty)
            try payload("rollback")
            try store.recoverAppearance(style)
            let inert = copies[0]
            precondition(inert.id != style.id && !inert.enabled && events.isEmpty)
            // The Code view is native. Restricted pages are rejected before creating
            // an editor, including a non-web URL with an otherwise matching site.
            let previous = store.boosts
            for blocked in ["pi://settings", "chrome://chrome-urls", "about:blank",
                            "file://fixture.invalid/document", "chrome://fixture.invalid", "pi://fixture.invalid"] {
                precondition(!BoostStore.canBoost(blocked))
                precondition(store.editorBoost(for: blocked, id: nil) == nil)
                precondition(store.editorBoost(for: blocked, id: inert.id) == nil)
            }
            precondition(store.boosts == previous && events.isEmpty)
            precondition(store.editorBoost(for: url, id: inert.id) == inert)
            print("PASS restricted URL guard for new and existing Boosts, matching HTTPS site accepted")
            precondition(inert.css.isEmpty && inert.js.isEmpty && inert.zapped.isEmpty)
            precondition(inert.pendingSource?.css == css && inert.pendingSource?.js == script)
            precondition(inert.pendingSource?.zapped == [selector] && inert.brightness == 55)
            let publicCopy = try PiDocumentArchive.disabledAppearance(inert)
            precondition(publicCopy.pendingSource == nil && publicCopy.js.isEmpty)
            let shared = SharedBoost(inert).boost()
            precondition(shared.pendingSource == nil && shared.css.isEmpty && shared.js.isEmpty && shared.zapped.isEmpty)
            let privateData = try PiDocumentArchive(boosts: [inert]).encoded()
            let backup = try JSONDecoder().decode(PiDocumentArchive.self, from: privateData)
            precondition(backup.boosts == [inert])
            let unchanged = try Data(contentsOf: source)
            precondition(unchanged == data)
            try payload("imported")
            print("PASS M28 private backup, visual share, invalid site, silent rollback, fresh disabled ID, source retained only in private copy")
        case "check":
            precondition(copies.count == 1)
            var b = copies[0]
            precondition(b.pendingSource?.js == script && !b.enabled)
            store.editorOpened(b.id)
            try payload("locked")
            store.editorClosed(b.id)
            store.setEnabled(b.id, true)
            var active = copies[0]
            precondition(!active.finishReview(script: true) && !active.finishReview(script: false))
            try payload("lockedOn")
            store.setEnabled(b.id, false)
            var blocked = b
            blocked.pendingSource?.css = "div { background:url(https://no-network.invalid/test) }"
            precondition(!blocked.finishReview(script: false))
            blocked.pendingSource?.css = css
            blocked.pendingSource?.zapped = ["{}"]
            precondition(!blocked.finishReview(script: false))
            precondition(blocked.finishReview(script: false, discard: true) && blocked.pendingSource?.js == script)
            precondition(blocked.finishReview(script: true, discard: true) && blocked.pendingSource == nil)
            precondition(blocked.js.isEmpty && blocked.css.isEmpty)
            precondition(b.finishReview(script: false) && !b.enabled && b.pendingSource?.js == script)
            precondition(b.css == css && b.zapped == [selector] && b.js.isEmpty)
            store.edit(b)
            try payload("style")
            store.editorClosed(b.id)
            print("PASS C21 restart, locked editor and switch, blocked remote style and invalid selector, independent discard, visual-only approval")
        case "approve":
            var b = copies[0]
            precondition(b.pendingSource?.js == script && b.css == css && !b.enabled)
            precondition(b.finishReview(script: true) && !b.enabled && b.pendingSource == nil)
            store.edit(b)
            try payload("approvedOff")
            store.editorClosed(b.id)
            precondition(events.allSatisfy { !$0.1 })
            print("PASS C21 explicit JavaScript approval alone leaves the switch off and editor preview script-free")
        case "reload":
            let b = copies[0]
            precondition(b.css == css && b.js == script && b.zapped == [selector] && !b.enabled)
            store.setEnabled(b.id, true)
            try payload("approvedOn")
            precondition(Boost.onPage(at: "https://unrelated.invalid", from: copies, previewing: nil, engineTints: false) == nil)
            store.setEnabled(b.id, false)
            try payload("disabled")
            store.delete(b.id)
            precondition(copies.isEmpty)
            print("PASS C21 approved source round-trip, unrelated site isolated, switch off and delete")
        case "panel":
            precondition(copies.isEmpty)
            var style = Boost(host: site, name: "Panel")
            style.css = css; style.js = script; style.zapped = [selector]
            try store.recoverAppearance(style)
            PanelCheck.run(copies[0])
        case "remove":
            precondition(copies.isEmpty && events.isEmpty)
            print("PASS M28 removed copy remains absent after process restart")
        default: fatalError("Unknown stage")
        }
    }
}
