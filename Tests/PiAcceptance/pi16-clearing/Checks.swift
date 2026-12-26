import Foundation
import CraCore

@main
enum ProfileChecks {
    static func main() throws {
        let home: UUID? = nil, work = UUID(), guest = UUID()
        let url = "https://shared.example.test/profile"
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let older = now.addingTimeInterval(-7200)
        let range = BrowsingDataClear.Range.since(now.addingTimeInterval(-3600))
        var saved = HistoryEntry(url: url, title: "Home", lastVisit: older, visitCount: 6)
        saved.visited(in: home)
        saved.setTypedCount(4, in: home)
        var live = HistoryEntry(url: url, title: "Work", lastVisit: now, visitCount: 1)
        live.visited(in: work)
        live.setTypedCount(2, in: work)
        var sameFirst = saved
        var liveBoth = HistoryEntry(url: url, title: "Home after launch", lastVisit: now, visitCount: 2)
        liveBoth.visited(in: home)
        liveBoth.setTypedCount(3, in: home)
        liveBoth.mergeLiveVisits(live)
        precondition(liveBoth.profiles == ["default", work.uuidString])
        sameFirst.mergeLiveVisits(liveBoth)
        precondition(sameFirst.suggestion(on: home)?.title == "Home after launch")
        precondition(sameFirst.suggestion(on: home)?.visitCount == 8)
        precondition(sameFirst.suggestion(on: home)?.lastVisit == now)
        precondition(sameFirst.typedCount(in: home) == 7 && sameFirst.typedCount(in: work) == 2)
        let active = BrowsingDataClear.clearing(range, profile: home, history: [url: sameFirst],
                                                ranking: RankingData(), ownsTab: { _ in false })
        precondition(active.history[url]?.profiles == [work.uuidString])
        precondition(active.history[url]?.title == "Work" && active.history[url]?.visitCount == 1)
        print("PASS A live visit by the sole saved owner before a second owner survived hydration and cleared on time")

        saved.mergeLiveVisits(live)
        precondition(saved.suggestion(on: home)?.title == "Home")
        precondition(saved.suggestion(on: work)?.title == "Work")
        precondition(saved.suggestion(on: guest) == nil)
        precondition(saved.typedCount(in: home) == 4 && saved.typedCount(in: work) == 2)
        print("PASS Startup hydration kept two titles and independent typed counts for one URL")

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(HistoryEntry.self, from: encoder.encode(saved))
        let projection = restored.attributedSuggestion(on: home)!
        precondition(projection.profiles == ["default"] && projection.typedCount == 4)
        precondition(projection.title == "Home" && projection.lastVisit == older && projection.visitCount == 6)
        let restricted = try String(decoding: encoder.encode(projection), as: UTF8.self)
        precondition(!restricted.contains("Work") && !restricted.contains(work.uuidString))
        precondition(restored.attributedSuggestion(on: guest) == nil)
        print("PASS Strict history projection exposes only the selected owner's metadata and typed count")
        let homeTab = UUID(), workTab = UUID()
        var ranking = RankingData()
        ranking.recentlySwitchedToTabs = [homeTab: [older, now], workTab: [older, now]]
        ranking.queriesToSelected = ["share": url, "separate": "https://other.example.test/"]
        let untouched = BrowsingDataClear.clearing(range, profile: home, history: [url: restored],
                                                   ranking: ranking, ownsTab: { $0 == homeTab })
        precondition(untouched.history[url] == restored)
        precondition(untouched.ranking.recentlySwitchedToTabs[homeTab] == [older])
        precondition(untouched.ranking.recentlySwitchedToTabs[workTab] == [older, now])
        print("PASS Work's newer visit did not remove the older Home entry or its own tab switches")

        let cleared = BrowsingDataClear.clearing(range, profile: work, history: untouched.history,
                                                 ranking: untouched.ranking, ownsTab: { $0 == workTab })
        let left = cleared.history[url]!
        precondition(left.profiles == ["default"] && left.lastVisit == older)
        precondition(left.title == "Home" && left.visitCount == 6)
        precondition(left.typedCount(in: home) == 4 && left.typedCount(in: work) == 0)
        precondition(cleared.ranking.recentlySwitchedToTabs[workTab] == [older])
        precondition(cleared.ranking.queriesToSelected == ranking.queriesToSelected)
        let disk = try String(decoding: encoder.encode(left), as: UTF8.self)
        precondition(!disk.contains("Work") && !disk.contains(work.uuidString))
        print("PASS Clearing Work kept Home metadata and left no Work title or profile reference in the row")

        let expired = BrowsingDataClear.clearing(.before(now), profile: home,
                                                 history: [url: restored], ranking: ranking, ownsTab: { _ in false })
        precondition(expired.history[url]?.profiles == [work.uuidString])
        precondition(expired.history[url]?.title == "Work")
        let all = BrowsingDataClear.clearing(.allTime, profile: home, history: cleared.history,
                                             ranking: cleared.ranking, ownsTab: { _ in true })
        precondition(all.history.isEmpty && all.ranking.recentlySwitchedToTabs.isEmpty)
        precondition(all.ranking.queriesToSelected == ["separate": "https://other.example.test/"])
        print("PASS Older-than and all-time ranges removed only the selected profile and orphaned picks")

        let row = ImportedTypedHistory.Row(url: url, title: "Guest", typedCount: 5, visitCount: 7, lastVisit: now)
        let imported = ImportedTypedHistory.merging([row], into: [url: restored], profile: guest)[0]
        precondition(imported.suggestion(on: guest)?.title == "Guest")
        precondition(imported.suggestion(on: home)?.lastVisit == older)
        precondition(ImportedTypedHistory.merging([row], into: [url: imported], profile: guest).isEmpty)
        let deleted = SuggestionDeletion.deleting(url, profile: guest, history: [url: imported], ranking: ranking)
        let remaining = deleted.history[url]!
        precondition(remaining.suggestion(on: guest) == nil)
        precondition(remaining.suggestion(on: work)?.title == "Work" && remaining.suggestion(on: home)?.title == "Home")
        let encoded = try String(decoding: encoder.encode(remaining), as: UTF8.self)
        precondition(!encoded.contains("Guest") && !encoded.contains(guest.uuidString))
        print("PASS Same-URL import is idempotent and deleting one suggestion preserves both other owners")

        let old = HistoryEntry(url: url, title: "Legacy", lastVisit: now, visitCount: 1)
        let legacy = BrowsingDataClear.clearing(range, profile: work, history: [url: old], ranking: ranking,
                                                ownsTab: { _ in false })
        precondition(legacy.history[url] == nil)
        var shared = old
        shared.profiles = ["default", work.uuidString]
        let kept = BrowsingDataClear.clearing(range, profile: work, history: [url: shared], ranking: ranking,
                                              ownsTab: { _ in false })
        precondition(kept.history[url]?.profiles == ["default"])
        print("PASS Unattributed legacy rows followed their previous clearing policy and attributed owners survived")
        precondition(old.attributedSuggestion(on: home) == nil)
        precondition(kept.history[url]?.attributedSuggestion(on: home) == nil)
        shared.recordProfileVisit(in: work, title: "Work update", at: now)
        precondition(shared.attributedSuggestion(on: work)?.title == "Work update")
        precondition(shared.attributedSuggestion(on: home) == nil)
        precondition(shared.suggestion(on: home)?.title == "" && shared.suggestion(on: home)?.url == url)
        precondition(shared.suggestion(on: work)?.title == "Work update")
        let tri = UUID()
        var three = shared
        three.profiles?.append(tri.uuidString)
        let two = SuggestionDeletion.deleting(url, profile: work, history: [url: three], ranking: ranking)
        precondition(two.history[url]?.title == "")
        precondition(two.history[url]?.suggestion(on: tri)?.title == "")
        let keptURLs = try String(decoding: encoder.encode(two.history[url]!), as: UTF8.self)
        precondition(!keptURLs.contains("Work update"))
        print("PASS Legacy owners see their URL without an unrelated title before and after a third owner clears")
        let after = SuggestionDeletion.deleting(url, profile: work, history: [url: shared], ranking: ranking)
        precondition(after.history[url]?.attributedSuggestion(on: home) == nil)
        var surviving = after.history[url]!
        surviving.recordProfileVisit(in: home, title: "New Home Visit", at: now)
        precondition(surviving.attributedSuggestion(on: home)?.title == "New Home Visit")
        print("PASS Legacy titles stay private through a second visit, owner removal and a fresh scoped visit")
    }
}
