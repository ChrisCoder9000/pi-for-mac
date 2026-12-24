import AppKit
import CryptoKit
import Foundation
import CraCore

@main @MainActor private enum PiMigrationRecoveryTests {
    typealias H = PiSidebarHistory
    static var checks = 0
    static func check(_ condition: Bool, _ why: String) {
        guard condition else { print("FAIL " + why); exit(1) }
        checks += 1
    }
    static func main() throws {
        guard AppPaths.supportDir.path.contains("/pi-migration-"), AppPaths.supportDir.lastPathComponent == "app" else { exit(3) }
        func fresh() -> SidebarStore { AppComposition(clock: ManualScheduler()).store }
        let store = fresh()
        let original = store.orderedSpaces.first!
        let marker = "DOC-MARKER"
        let url = "https://private.example/" + marker
        let date = Date(timeIntervalSince1970: 1600000000)
        let old = ArchivedItem(archivedAt: date, reason:.manual, sourceSpaceID:nil, wasPinned:false, item:.tab(url, title:"Keep",parent:nil))
        store.appendArchived(old)
        store.touchAfterImport()
        store.flushSaves()
        let file = AppPaths.file("fixture.txt")
        let bytes = Data("Synthetic input only".utf8)
        try bytes.write(to: file)
        var plan = ImportPlan(source: "Mock")
        plan.piSourceFile = file
        plan.piSourceHash = Data(SHA256.hash(data:bytes))
        let item = ImportedItem(pageTitle:marker, url:url)
        plan.spaces = [ImportedSpace(piSourceID: "test.0", title:marker, emoji:"", theme:nil, today:[item, item])]
        plan.archive = [ImportedArchiveEntry(pageTitle:marker, url:url, archivedAt:date.addingTimeInterval(3600), reason:.manual)]
        plan.piReviewedArchive = true
        let revision = H.revision(in: store)
        let summary = H.summary(plan, overflow:7, excluded:1, reversible:true)
        check(!summary.contains(marker) && !summary.contains("example") && !summary.contains("fixture.txt") && !summary.contains("test.0"), "redaction")
        check(summary.contains("2 selected tabs") && summary.contains("7 entries over") && summary.contains("Spaces left out · 1"), "aggregate counts")
        check(!H.available && H.revision(in: store) == revision, "cancel preview without writing")
        do { _ = try H.stage(plan, in:store, expected:revision, freeBytes:0); check(false,"disk space") }
        catch H.Failure.full { check(!H.available,"space failure precedes staging") }
        try Data("Changed".utf8).write(to:file)
        do { _ = try H.commit(plan, in:store, expected:revision); check(false,"stale source") }
        catch H.Failure.stale { check(H.revision(in:store) == revision,"source changed before commit") }
        try bytes.write(to:file)
        var changed = original
        changed.title = "An unrelated rename"
        store.updateSpace(changed)
        do { _ = try H.commit(plan, in:store, expected:revision); check(false,"stale target") }
        catch H.Failure.stale { check(!H.available,"reject newer sidebar") }
        store.updateSpace(original)
        store.flushSaves()
        let initial = H.revision(in:store)
        let pending = AppPaths.file("pi-sidebar-import-pending.json")
        try FileManager.default.createDirectory(at:pending,withIntermediateDirectories:false)
        do { _ = try H.commit(plan,in:store,expected:initial); check(false,"unusable recovery slot accepted") }
        catch { check(store.orderedSpaces.count == 1 && H.revision(in:store) == initial,"unreadable recovery leaves sidebar intact") }
        try FileManager.default.removeItem(at:pending)
        _ = try H.stage(plan, in:store, expected:initial)
        let permissions = try FileManager.default.attributesOfItem(atPath:pending.path)[.posixPermissions] as? NSNumber
        check(permissions?.intValue == 0o600, "private recovery file")
        check(H.hasPending && H.previousSources.isEmpty, "interrupted preflight does not mark sources complete")
        let result = try H.commit(plan, in:store, expected:initial)
        check(result.spaceIDs.count == 1 && result.tabs == 2, "one Space with deliberate duplicate tabs")
        check(store.archive.count == 2 && store.archive.contains { $0.id == old.id }, "same address archived twice")
        check(H.available && !H.hasPending && H.previousSources == ["test.0"], "commit promotes receipt")
        let relaunch = fresh()
        check(relaunch.orderedSpaces.count == 2 && relaunch.archive.count == 2,"relaunch")
        let savedArchive = relaunch.archive
        var editedArchive = savedArchive
        editedArchive[0].item.title = "My archive edit"
        relaunch.takeSyncedArchive(editedArchive)
        do { try H.undo(in:relaunch); check(false,"archive edit lost") }
        catch H.Failure.changed { check(relaunch.archive == editedArchive && H.available,"protect archive edits") }
        relaunch.takeSyncedArchive(savedArchive)
        var added = relaunch.space(result.spaceIDs[0])!
        let title = added.title
        added.title = "Edited after import"
        relaunch.updateSpace(added)
        do { try H.undo(in: relaunch); check(false,"imported edit overwritten") }
        catch H.Failure.changed { check(relaunch.orderedSpaces.count == 2 && H.available,"preserve edit and receipt") }
        added.title = title
        relaunch.updateSpace(added)
        relaunch.updateSpace(changed)
        try H.undo(in:relaunch)
        let after = fresh()
        check(after.orderedSpaces.count == 1 && after.orderedSpaces[0].title == changed.title,"keep unrelated rename across restart")
        check(after.archive.map(\.id) == [old.id],"remove only added archive rows")
        check(!H.available && after.integrityProblems().isEmpty,"clean recovery")
        check(try Data(contentsOf:file) == bytes, "source untouched")
        let recovered = try H.commit(plan, in:after, expected:H.revision(in:after))
        let completed = AppPaths.file("pi-last-sidebar-import.json")
        try FileManager.default.moveItem(at:completed,to:pending)
        let pendingStore = fresh()
        do { _ = try H.commit(plan,in:pendingStore,expected:H.revision(in:pendingStore)); check(false,"repeat interrupted mutation") }
        catch H.Failure.interrupted { check(pendingStore.orderedSpaces.count == 2 && recovered.tabs == 2,"cannot replay interruption") }
        try H.undo(in:pendingStore)
        check(fresh().orderedSpaces.count == 1 && !H.available,"undo after interruption")
        _ = try H.stage(plan,in:pendingStore,expected:H.revision(in:pendingStore))
        try H.discard()
        check(!H.available, "explicit recovery deletion")
        let archiveStore = fresh()
        let existing = archiveStore.archive
        check(existing.count == 1 && existing.first?.id == old.id, "populated archive before large import")
        let incoming = (0...10_000).map { offset in
            ImportedArchiveEntry(pageTitle: "Example \(offset)", url: url,
                                 archivedAt: date.addingTimeInterval(Double(offset)),
                                 reason: .auto, spaceTitle: "Example Space")
        }
        let preview = PiArchiveReview(incoming, previous: existing)
        check(preview.kept.count == 9_999 && preview.existing == 1 && preview.overflow.count == 1, "archive accounting")
        var archiveOnly = ImportPlan(source: "Mock", archive: incoming)
        let inventory = PiImportInventory(plan: archiveOnly, archive: preview, previous: existing)
        let selected = inventory.entries.filter { $0.status.hasPrefix("Selected") }.count
        let overflow = inventory.entries.filter { $0.status.hasPrefix("Overflow") }
        check(selected == 9_999 && overflow.count == 1 && inventory.existingArchive == 1, "preview accounts for each record")
        check(overflow.first?.title == "Example 1" && overflow.first?.group.contains("Example Space") == true &&
              overflow.first?.status.contains("auto") == true, "overflow preview includes title, reason and source Space")
        let destination = AppPaths.file("fixture-overflow.json")
        try preview.exported().write(to: destination, options: .atomic)
        let exported = try JSONDecoder().decode([[String:String]].self, from: Data(contentsOf:destination))
        let timestamp = date.addingTimeInterval(1).formatted(.iso8601.time(includingFractionalSeconds:true))
        check(exported == [["title":"Example 1","url":url,"archivedAt":timestamp,"reason":"auto","space":"Example Space"]],
              "export contains exactly the oldest new entry")
        archiveOnly.archive = preview.kept
        archiveOnly.piReviewedArchive = true
        let largeResult = try H.commit(archiveOnly, in: archiveStore, expected: H.revision(in:archiveStore))
        check(largeResult.archived + preview.existing + exported.count == incoming.count, "selected, skipped and exported reconcile")
        let full = fresh()
        check(full.archive.count == 10_000 && full.archive.last?.id == old.id, "existing record survives at capacity")
        let dates = Set(full.archive.map(\.archivedAt))
        check(dates.count == 10_000 && !dates.contains(date.addingTimeInterval(1)) && dates.contains(date.addingTimeInterval(10_000)),
              "different timestamps on the same address survive a restart")
        let repeatPreview = PiArchiveReview(incoming, previous: full.archive)
        check(repeatPreview.existing == 10_000 && repeatPreview.kept.isEmpty && repeatPreview.overflow.count == 1,
              "replaying a full archive adds no duplicates")
        try H.undo(in:full)
        let restored = fresh()
        check(restored.archive == existing && restored.orderedSpaces.map(\.id) == archiveStore.orderedSpaces.map(\.id),
              "archive undo preserves existing content after restart")
        check(FileManager.default.fileExists(atPath:destination.path) && !H.available,
              "explicitly exported file survives local undo")
        print("PASS — 10,001 incoming archive entries, 9,999 added, 1 existing, 1 exported, undo and restart")
        print("PASS — \(checks) migration recovery checks")
    }
}
