import Foundation
import CryptoKit
import CraCore

/// Portable Spaces join a document restore as one sidebar edit. Use a
/// dedicated, batch-specific receipt so restoring or undoing here never
/// consumes the separate “Undo Last Sidebar Import” checkpoint.
@MainActor
extension SidebarStore {
    private typealias History = PiSidebarHistory
    private typealias Failure = PiDocumentTransaction.Failure

    private static func readSpaceReceipt(_ url: URL) throws -> History.Receipt {
        let bytes = try PiDocumentArchive.bytes(url, limit: PiDocumentArchive.maxBytes + 32)
        guard bytes.count > 32, Data(SHA256.hash(data: bytes.dropFirst(32))) == bytes.prefix(32) else {
            throw Failure.damaged
        }
        let receipt = try JSONDecoder().decode(History.Receipt.self, from: bytes.dropFirst(32))
        guard receipt.after != nil else { throw Failure.damaged }
        return receipt
    }

    static func piValidateRecoveryReceipt(_ url: URL) throws {
        _ = try readSpaceReceipt(url)
    }

    func piPreviewRecoverySpaces(_ data: Data) throws -> [PiDocumentArchive.Space] {
        let portable = try JSONDecoder().decode(PiSpaceFile.self, from: data)
        _ = try portable.plan()
        waitForSecondaryLoad()
        guard let expected = History.revision(in: self) else { throw Failure.conflict }
        func links(_ nodes: [PiSpaceFile.Node]) -> [String] {
            nodes.flatMap { node in node.link.map { [$0] } ?? links(node.children) }
        }
        return try portable.entries.map { entry in
            var copy = portable
            copy.entries = [entry]
            return PiDocumentArchive.Space(data: try JSONEncoder().encode(copy), title: entry.title,
                links: links(entry.favorites + entry.pinned + entry.today), revision: expected)
        }
    }

    private func planForRecovery(_ spaces: [PiDocumentArchive.Space]) throws -> ImportPlan {
        guard !spaces.isEmpty, spaces.count <= 2048 else { throw Failure.damaged }
        let decoder = JSONDecoder()
        var portable = try decoder.decode(PiSpaceFile.self, from: spaces[0].data)
        portable.entries = try spaces.map {
            let item = try decoder.decode(PiSpaceFile.self, from: $0.data)
            guard item.piSpaceFormat == 1, item.entries.count == 1 else { throw Failure.damaged }
            return item.entries[0]
        }
        var plan = try portable.plan()
        plan.piReviewedArchive = true
        return plan
    }

    func piCheckRecoverySpaces(_ spaces: [PiDocumentArchive.Space]) throws -> Int {
        let plan = try planForRecovery(spaces)
        guard !History.hasPending, let current = History.revision(in: self),
              spaces.allSatisfy({ $0.revision == current }) else { throw Failure.conflict }
        return try JSONEncoder().encode(document.forSync()).count * 4 + plan.tabCount * 4096
    }

    private func persistRecoverySidebar(_ hash: Data) throws {
        // A failed previous flush consumes its pending write. Reschedule even
        // when the in-memory graph already matches the intended result.
        save()
        flushSaves()
        try History.checkSidebarWrite(hash)
    }

    func piRestoreSpaces(_ spaces: [PiDocumentArchive.Space], owner: UUID?, receipt url: URL) throws {
        waitForSecondaryLoad()
        let receipt: History.Receipt
        if FileManager.default.fileExists(atPath: url.path) {
            receipt = try Self.readSpaceReceipt(url)
            let current = try History.digest(document)
            if current == receipt.postHash {
                try persistRecoverySidebar(receipt.postHash)
                return
            }
            guard current == (try History.digest(receipt.before)), let after = receipt.after,
                  try History.digest(after) == receipt.postHash else { throw Failure.conflict }
            replace(document: after)
        } else {
            _ = try piCheckRecoverySpaces(spaces)
            var plan = try planForRecovery(spaces)
            let directory: String
            if let owner {
                guard let target = profile(owner) else { throw Failure.profile }
                directory = target.directoryName
            } else { directory = "Default" }
            for space in plan.spaces { plan.piDestinations[space.historySource] = .existing(directory) }
            let before = document.forSync()
            let result = apply(plan, includeArchive: false, includeSettings: false)
            do {
                guard result.spaceIDs.count == spaces.count else { throw Failure.conflict }
                let after = document.forSync()
                receipt = History.Receipt(before: before, postHash: try History.digest(after), sources: [],
                                          after: after, savedAt: Date())
                let bytes = try JSONEncoder().encode(receipt)
                guard bytes.count <= PiDocumentArchive.maxBytes else { throw Failure.space }
                // Sidebar saves are deferred on the main queue. Commit the
                // identities before allowing a save or a suspension.
                try PiDocumentTransaction.writePrivate(bytes, to: url)
            } catch {
                replace(document: before)
                flushSaves()
                throw error
            }
        }
        try persistRecoverySidebar(receipt.postHash)
    }

    /// The graph is indivisible. A changed Space, moved tab or edited shared
    /// list protects the entire sidebar. Independent document undo can proceed.
    func piUndoRecoverySpaces(receipt url: URL) throws -> Bool {
        waitForSecondaryLoad()
        let receipt = try Self.readSpaceReceipt(url)
        let prior = try History.digest(receipt.before)
        if try History.digest(document) == prior {
            try persistRecoverySidebar(prior)
            return true
        }
        let original: SidebarDocument
        do { original = try History.restored(receipt, current: document) }
        catch History.Failure.changed { return false }
        replace(document: original)
        try persistRecoverySidebar(History.digest(original))
        return true
    }
}
