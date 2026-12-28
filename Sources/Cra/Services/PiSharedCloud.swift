import Foundation
import CloudKit
import CraCore

/// One private share hierarchy and one custom zone per document. This path
/// never uses the personal sync mirror, app group or an upstream account.
@MainActor
final class PiSharedCloud: PiSharingTransport {
    static var supported: Bool {
        Bundle.main.bundleIdentifier == "local.pi.desktop" && CloudKitSyncTransport.isEnabled
    }
    private let cloud: CKContainer
    private let account: String
    struct Invitation {
        let metadata: CKShare.Metadata
        let title: String
        let owner: String
        let role: PiShareRole
        let id: UUID
        let address: PiShareAddress
    }

    private init(_ cloud: CKContainer, _ account: String) {
        self.cloud = cloud
        self.account = account
    }

    static func connect() async throws -> PiSharedCloud {
        guard supported else { throw PiShareIssue.unavailable }
        let cloud = CKContainer(identifier: CloudSync.containerID)
        guard try await cloud.accountStatus() == .available else { throw PiShareIssue.unavailable }
        return try await PiSharedCloud(cloud, cloud.userRecordID().recordName)
    }
    var myAddress: PiShareAddress { .init(owner: CKCurrentUserDefaultName, account: account, participant: false) }

    private func database(_ address: PiShareAddress) async throws -> CKDatabase {
        guard address.account == account, try await cloud.userRecordID().recordName == account else { throw PiShareIssue.denied }
        return address.participant ? cloud.sharedCloudDatabase : cloud.privateCloudDatabase
    }

    private func root(_ id: UUID, _ address: PiShareAddress) -> CKRecord.ID {
        .init(recordName: id.uuidString,
              zoneID: .init(zoneName: "PiDocument_" + id.uuidString, ownerName: address.owner))
    }

    private func access(to record: CKRecord, address: PiShareAddress, in db: CKDatabase) async throws -> (CKShare, PiShareRole) {
        guard record.recordType == "PiDocument", let shareID = record.share?.recordID,
              let share = try await db.record(for: shareID) as? CKShare, share.publicPermission == .none,
              let participant = share.currentUserParticipant, participant.acceptanceStatus == .accepted else { throw PiShareIssue.denied }
        if !address.participant && participant.role == .owner { return (share, .owner) }
        if address.participant && participant.permission == .readWrite { return (share, .editor) }
        if address.participant && participant.permission == .readOnly { return (share, .viewer) }
        throw PiShareIssue.denied
    }

    private static func roster(_ share: CKShare) -> [String] {
        share.participants.compactMap { person in
            guard person.acceptanceStatus == .accepted || person.acceptanceStatus == .pending,
                  person.role == .owner || person.permission == .readOnly || person.permission == .readWrite else { return nil }
            let access = person.role == .owner ? "Owner" : person.permission == .readWrite ? "Editor" : "Viewer"
            let status = person.acceptanceStatus == .accepted ? "" : " · Invited"
            return displayName(person.userIdentity) + " · " + access + status
        }
    }

    /// One child record per participant per private share. Known record IDs
    /// avoid a zone-wide query and the root's revision asset is never loaded.
    /// This path has no write access to revisions or the user's pending queue.
    func activity(_ id: UUID, address: PiShareAddress, announce: Bool) async throws -> PiDocumentActivity {
        let db = try await database(address)
        let parent = root(id, address)
        let roots = try await db.records(for: [parent], desiredKeys: [])
        guard let record = try roots[parent]?.get() else { throw PiShareIssue.denied }
        let (share, role) = try await access(to: record, address: address, in: db)
        guard let me = share.currentUserParticipant, !announce || role.writes else { throw PiShareIssue.denied }
        let writers = share.participants.filter {
            $0.acceptanceStatus == .accepted && ($0.role == .owner || $0.permission == .readWrite)
        }
        func marker(_ person: CKShare.Participant) -> CKRecord.ID {
            CKRecord.ID(recordName: "PiPresence_" + person.participantID, zoneID: parent.zoneID)
        }
        let ids = writers.map(marker)
        try Task.checkCancellation()
        let rows = try await db.records(for: ids, desiredKeys: ["pulse"])
        func existing(_ person: CKShare.Participant) throws -> CKRecord? {
            guard let result = rows[marker(person)] else { throw PiShareIssue.offline }
            do {
                let row = try result.get()
                guard row.recordType == "PiPresence", row.parent?.recordID == parent,
                      let pulse = row["pulse"] as? String, UUID(uuidString: pulse) != nil else { throw PiShareIssue.invalid }
                return row
            } catch let error as CKError where error.code == .unknownItem { return nil }
        }
        let signals = try writers.compactMap { person -> PiDocumentActivity.Signal? in
            guard person.participantID != me.participantID,
                  let identity = person.userIdentity.userRecordID?.recordName,
                  let row = try existing(person) else { return nil }
            return .init(name: Self.displayName(person.userIdentity), participant: identity,
                         creator: row.creatorUserRecordID?.recordName, writer: row.lastModifiedUserRecordID?.recordName,
                         modified: row.modificationDate)
        }
        // Recheck identity after awaiting CloudKit and immediately before a
        // write. A switch, close or cancellation cannot restart the heartbeat.
        _ = try await database(address)
        try Task.checkCancellation()
        if announce {
            let row = try existing(me) ?? CKRecord(recordType: "PiPresence", recordID: marker(me))
            row.parent = CKRecord.Reference(recordID: parent, action: .none)
            row["pulse"] = UUID().uuidString as CKRecordValue
            try await commit([row], in: db)
        }
        return PiDocumentActivity(document: id, members: Self.roster(share), signals: signals)
    }

    private func read(_ id: UUID, _ address: PiShareAddress) async throws -> (CKRecord, CKShare, PiRemoteCopy) {
        do {
            let db = try await database(address)
            let record = try await db.record(for: root(id, address))
            let (share, role) = try await access(to: record, address: address, in: db)
            guard let asset = record["revision"] as? CKAsset, let file = asset.fileURL else { throw PiShareIssue.invalid }
            let data = try PiDocumentArchive.bytes(file, limit: 4_100_000)
            let revision = try JSONDecoder().decode(PiShareRevision.self, from: data)
            try revision.content.validate()
            let names = Self.roster(share)
            let author = record.lastModifiedUserRecordID.flatMap { id in
                share.participants.first { $0.userIdentity.userRecordID == id }.map { Self.displayName($0.userIdentity) }
            } ?? "Shared copy"
            return (record, share, PiRemoteCopy(revision: revision, role: role, members: names, author: author))
        } catch let error as CKError where [.permissionFailure, .unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
            throw PiShareIssue.denied
        }
    }

    func fetch(_ id: UUID, address: PiShareAddress) async throws -> PiRemoteCopy {
        try await read(id, address).2
    }

    func save(_ id: UUID, address: PiShareAddress, expected: UUID?, revision: PiShareRevision) async throws {
        try revision.content.validate()
        let db = try await database(address)
        let recordID = root(id, address)
        let record: CKRecord
        var extra: [CKRecord] = []
        if let expected {
            let (existing, _, state) = try await read(id, address)
            guard state.role.writes else { throw PiShareIssue.denied }
            guard state.revision.id == expected else { throw PiShareIssue.changed }
            record = existing
        } else {
            guard address == myAddress else { throw PiShareIssue.denied }
            _ = try await db.save(CKRecordZone(zoneID: recordID.zoneID))
            record = CKRecord(recordType: "PiDocument", recordID: recordID)
            let share = CKShare(rootRecord: record)
            share.publicPermission = .none
            share[CKShare.SystemFieldKey.title] = revision.content.title as CKRecordValue
            extra = [share]
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pi-share-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try JSONEncoder().encode(revision)
        guard FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw PiShareIssue.offline }
        record["revision"] = CKAsset(fileURL: file)
        try await commit([record] + extra, in: db)
    }

    private func commit(_ records: [CKRecord], in db: CKDatabase) async throws {
        do {
            let result = try await db.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
            for record in records {
                guard let entry = result.saveResults[record.recordID] else { throw PiShareIssue.offline }
                _ = try entry.get()
            }
        } catch let error as CKError where error.code == .serverRecordChanged { throw PiShareIssue.changed }
        catch let error as CKError where error.code == .permissionFailure { throw PiShareIssue.denied }
    }

    private func ownerShare(_ book: PiShareBook) async throws -> CKShare {
        guard book.role == .owner, book.address == myAddress else { throw PiShareIssue.denied }
        let (_, share, state) = try await read(book.id, myAddress)
        guard state.role == .owner, state.revision.id == book.remote else { throw PiShareIssue.changed }
        return share
    }

    /// The caller manually delivers the private URL. A copied URL grants no public access.
    func invite(_ email: String, role: PiShareRole, book: PiShareBook) async throws -> URL {
        guard role == .viewer || role == .editor else { throw PiShareIssue.invalid }
        let share = try await ownerShare(book)
        let entries = try await cloud.shareParticipants(forEmailAddresses: [email])
        guard let person = try entries[email]?.get(), person.userIdentity.userRecordID != share.owner.userIdentity.userRecordID else {
            throw PiShareIssue.invalid
        }
        person.permission = role == .viewer ? .readOnly : .readWrite
        share.addParticipant(person)
        try await commit([share], in: cloud.privateCloudDatabase)
        return try await link(book)
    }

    func link(_ book: PiShareBook) async throws -> URL {
        guard let url = try await ownerShare(book).url else { throw PiShareIssue.offline }
        return url
    }

    func revoke(_ email: String, book: PiShareBook) async throws {
        let share = try await ownerShare(book)
        let entries = try await cloud.shareParticipants(forEmailAddresses: [email])
        guard let id = try entries[email]?.get().userIdentity.userRecordID,
              let person = share.participants.first(where: { $0.role != .owner && $0.userIdentity.userRecordID == id })
        else { throw PiShareIssue.invalid }
        share.removeParticipant(person)
        try await commit([share], in: cloud.privateCloudDatabase)
    }

    func stop(_ book: PiShareBook) async throws {
        let share = try await ownerShare(book)
        _ = try await cloud.privateCloudDatabase.deleteRecord(withID: share.recordID)
    }

    static func displayName(_ identity: CKUserIdentity) -> String {
        if let name = identity.nameComponents {
            let text = PersonNameComponentsFormatter().string(from: name)
            if !text.isEmpty { return text }
        }
        return identity.lookupInfo?.emailAddress ?? "Private Apple Account"
    }

    func inspect(_ url: URL) async throws -> Invitation {
        guard url.scheme == "https", ["www.icloud.com", "icloud.com"].contains(url.host ?? ""),
              url.user == nil, url.password == nil, url.port == nil else { throw PiShareIssue.invalid }
        let results = try await cloud.shareMetadatas(for: [url])
        guard let info = try results[url]?.get(), info.containerIdentifier == CloudSync.containerID,
              info.share.publicPermission == .none, info.participantRole == .privateUser,
              info.participantPermission == .readOnly || info.participantPermission == .readWrite,
              let record = info.hierarchicalRootRecordID, let id = UUID(uuidString: record.recordName),
              record.zoneID.zoneName == "PiDocument_" + id.uuidString else { throw PiShareIssue.invalid }
        let address = PiShareAddress(owner: record.zoneID.ownerName, account: account, participant: true)
        let title = info.share[CKShare.SystemFieldKey.title] as? String ?? "Pi document"
        return Invitation(metadata: info, title: title, owner: Self.displayName(info.ownerIdentity),
                          role: info.participantPermission == .readWrite ? .editor : .viewer, id: id, address: address)
    }

    func accept(_ invite: Invitation) async throws -> PiShareBook {
        _ = try await database(invite.address)
        if invite.metadata.participantStatus != .accepted {
            let results = try await cloud.accept([invite.metadata])
            guard let result = results[invite.metadata] else { throw PiShareIssue.offline }
            _ = try result.get()
        }
        let copy = try await fetch(invite.id, address: invite.address)
        return try PiShareBook(id: invite.id, address: invite.address, copy: copy)
    }
}
