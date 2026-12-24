import Foundation

@MainActor @main
private enum HistoryScenario {
    static func main() async throws {
        let s = SidebarStore(clock: ManualScheduler())
        s.waitForSecondaryLoad()
        let phase = CommandLine.arguments[1]
        let source = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CRA_ARC_DIR"]!)
        let shared = "https://alpine.example/", recent = "https://recent.example/"
        let query = "synthetic-query-for-pi"
        if phase == "typed" {
            s.recordVisit(url: shared, title: "Keep my title", profile: nil)
            s.recordQuerySelection(query: "prior", url: shared)
            _ = s.createProfile(name: "Other")
            s.flushSaves()
        }
        let work = s.profiles.first(where: { $0.name == "Other" })!.id
        let target = ImportHistorySource(folder: "Other", profile: work)
        let defaultTarget = ImportHistorySource(folder: "Default", profile: nil)
        func read(_ parts: Set<PiHistoryPart>) -> PiHistoryBatch {
            PiHistoryBatch.read(dataDir: source, folder: target.folder, kind: .chromium, parts: parts)
        }
        func lead(_ id: UUID?) -> String? {
            let pages = s.history.values.compactMap { row -> TypedCompletion.Page? in
                guard CommandBarProfileScope.suggests(row, on: id) else { return nil }
                return TypedCompletion.Page(url: row.url, typedCount: row.typedCount(in: id))
            }
            return TypedCompletion.lead(for: "alp", pages: pages)?.completion
        }
        let queue = AppPaths.file(WholeHistoryImport.folder)
        func jobs() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: queue.path)) ?? []).filter { $0.hasSuffix(".sqlite") }
        }
        switch phase {
        case "typed":
            let batch = read([.typed])
            precondition(batch.typed.count == 1 && batch.visits.isEmpty && batch.browserCount == nil)
            precondition(!read([]).readable)
            precondition(!PiHistoryBatch.read(dataDir: source, folder: "../", kind: .chromium, parts: [.typed]).readable)
            let result = try PiLearningImport.apply([(target, batch)], picks: [], in: s)
            precondition(result.typed == 1 && result.visited == 0 && result.picks == 0)
            precondition(lead(work) == "alpine.example" && lead(nil) == nil)
            precondition(s.history[shared]?.title == "Keep my title" && s.history[shared]?.visitCount == 1)
            precondition(s.history[recent] == nil && jobs().isEmpty)
            print("PASS typed-only completion and shared URL isolated from prior Default visit")
        case "visits":
            precondition(lead(work) == "alpine.example" && lead(nil) == nil)
            let undo = try PiLearningImport.undo(in: s)
            precondition(undo.restored == 1 && lead(work) == nil && lead(nil) == nil)
            precondition(s.history[shared]?.profiles == ["default"])
            let batch = read([.visits])
            precondition(batch.typed.isEmpty && batch.visits.count == 2 && batch.browserCount == nil)
            let result = try PiLearningImport.apply([(target, batch)], picks: [], in: s)
            precondition(result.visited == 2 && result.typed == 0 && jobs().isEmpty)
            precondition(!CommandBarProfileScope.suggests(s.history[recent]!, on: nil))
            precondition(CommandBarProfileScope.suggests(s.history[recent]!, on: work))
            print("PASS typed restart and undo, then visits only with no typed or browser import")
        case "picks":
            precondition(lead(work) == nil && lead(nil) == nil)
            precondition(s.history[recent]?.visitCount == 12 && s.history[recent]?.typedCount == nil)
            s.recordVisit(url: recent, title: "Later change", profile: work)
            let undo = try PiLearningImport.undo(in: s)
            precondition(undo.restored == 1 && undo.kept == 1 && s.history[recent]?.title == "Later change")
            let picks: [ImportedCommandBarPicks.Pick] = [
                .init(query: query, url: recent, selectedAt: nil, kind: .page),
                .init(query: "prior", url: recent, selectedAt: nil, kind: .page)]
            let previous = s.history
            let change = try PiLearningImport.apply([], picks: picks, in: s)
            precondition(change.picks == 1 && previous == s.history && s.ranking.queriesToSelected["prior"] == shared)
            print("PASS visits restart, later edit preserved, picks-only import kept existing choice")
        case "undo":
            precondition(s.ranking.queriesToSelected[query] == recent && s.ranking.queriesToSelected["prior"] == shared)
            let result = try PiLearningImport.undo(in: s)
            precondition(result.restored == 1 && result.kept == 0)
            let empty = try PiLearningImport.apply([], picks: [], in: s)
            precondition(empty.typed == 0 && empty.visited == 0 && empty.picks == 0 && !PiLearningImport.available)
            print("PASS picks restart and undo, empty selection created no receipt")
        case "engine":
            precondition(s.ranking.queriesToSelected[query] == nil && s.ranking.queriesToSelected["prior"] == shared)
            let batch = read([.browser])
            precondition(batch.browserCount == 2 && batch.latest != nil && batch.typed.isEmpty && batch.visits.isEmpty)
            let previous = s.history
            var ready = false, delivered = 0
            SidebarStore.wholeHistory.engine = { _, _, _, answer in ready = true; answer(-2) }
            s.queueBrowserHistory(userData: source, sources: [target, defaultTarget], kind: .chromium) { _ in delivered += 1 }
            for _ in 0..<150 where !ready || SidebarStore.wholeHistory.copying > 0 {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            precondition(ready && delivered == 0 && jobs().count == 2 && previous == s.history)
            print("PASS two browser files pending without confirmation, local suggestions untouched")
        case "resume":
            var profiles: [String?] = []
            SidebarStore.wholeHistory.engine = { file, _, profile, answer in
                precondition(FileManager.default.fileExists(atPath: file.path))
                profiles.append(profile)
                answer(profile == nil ? -1 : 2)
            }
            s.takeWholeHistory(atLaunch: true)
            precondition(profiles.count == 2 && Set(profiles).count == 2 && jobs().isEmpty)
            print("PASS simulated engine retry at restart for two profiles with one rejected batch")
        case "clean":
            precondition(jobs().isEmpty && !PiLearningImport.available)
            precondition(lead(nil) == nil && lead(work) == nil && s.history[recent]?.title == "Later change")
            print("PASS subsequent restart retained edited pages and no stale queue or receipt")
        case "scope":
            var choices = PiImportChoices()
            choices.setAll(false)
            let pick = ImportedCommandBarPicks.Pick(query: query, url: shared, selectedAt: nil, kind: .page)
            var plan = ImportPlan(source: "Synthetic")
            plan.commandBarPicks = [pick]
            var review = PiImportReview()
            review.targets = ["Default": .existing("Default"), "Other": .create]
            func available() -> Int {
                review.filtered(plan, choices: choices, spaces: [], existing: []).commandBarPicks.count
            }
            precondition(available() == 0)
            choices.ranking = true
            precondition(available() == 1)
            review.targets["Other"] = .skip
            precondition(available() == 0)
            func other(_ name: String, _ parts: Set<PiHistoryPart>) -> PiHistoryBatch {
                PiHistoryBatch.read(dataDir: source, folder: name, kind: .chromium, parts: parts)
            }
            for bad in ["Broken", "Link", "missing"] {
                precondition(!other(bad, [.typed]).readable && !other(bad, [.browser]).readable)
            }
            precondition(other("NoCounts", [.visits]).visits.count == 1)
            precondition(!other("NoCounts", [.typed]).readable && !other("NoCounts", [.browser]).readable)
            let one = other("Default", [.typed])
            let two = read([.typed])
            let previous = s.history
            do {
                let lost = ImportHistorySource(folder: "Other", profile: UUID())
                _ = try PiLearningImport.apply([(defaultTarget, one), (lost, two)], picks: [], in: s)
                fatalError("Missing destination was accepted")
            } catch PiLearningImport.Failure.missingProfile {}
            precondition(s.history == previous && !PiLearningImport.available)
            _ = try PiLearningImport.apply([(defaultTarget, one), (target, two)], picks: [], in: s)
            precondition(s.history[shared]?.typedCount(in: nil) == 3 && s.history[shared]?.typedCount(in: work) == 7)
            let location = AppPaths.file("pi-command-bar-undo.json")
            let mode = try FileManager.default.attributesOfItem(atPath: location.path)[.posixPermissions] as? NSNumber
            precondition(mode?.intValue == 0o600)
            print("PASS unattributed picks excluded when skipping a profile, source scope and mode 0600 receipt verified")
        case "recheck":
            precondition(s.history[shared]?.typedCount(in: nil) == 3 && s.history[shared]?.typedCount(in: work) == 7)
            let result = try PiLearningImport.undo(in: s)
            precondition(result.restored == 1 && result.kept == 0)
            precondition(s.history[shared]?.typedCount(in: nil) == 0 && s.history[shared]?.typedCount(in: work) == 0)
            precondition(s.history[shared]?.visitCount == 1 && s.history[shared]?.title == "Keep my title")
            precondition(lead(work) == nil && lead(nil) == nil)
            print("PASS different typed counts on the same address survived restart and reverted as one edit")
        case "pending":
            precondition(!PiLearningImport.available && lead(work) == nil && lead(nil) == nil)
            let handoff = SidebarStore.wholeHistory
            var complete: (@MainActor (Int) -> Void)?
            var answers: [Int] = []
            handoff.engine = { _, _, _, answer in complete = answer }
            let partial = queue.appendingPathComponent("interrupted.part")
            try Data([0,1,2]).write(to: partial)
            s.takeWholeHistory(atLaunch: true)
            precondition(!FileManager.default.fileExists(atPath: partial.path))
            let malformed = ImportHistorySource(folder: "Broken", profile: nil)
            s.queueBrowserHistory(userData: source, sources: [target, malformed], kind: .chromium) { answers.append($0) }
            for _ in 0..<300 where complete == nil || handoff.copying > 0 {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            precondition(complete != nil && handoff.taking && jobs().count == 1)
            precondition(answers == [-1] && handoff.reviewedJobs.count == 1)
            complete?(2)
            precondition(answers == [-1, 2] && !handoff.taking && handoff.reviewedJobs.isEmpty && jobs().isEmpty)
            print("PASS interrupted file removed, damaged profile failed independently, other profile stayed pending through final acknowledgement")
        case "review":
            precondition(!PiLearningImport.available && jobs().isEmpty)
            try await HistoryReviewProbe(source).run()
        default: fatalError("Unknown fixture")
        }
        s.flushSaves()
    }
}
