import CloudKit
import Foundation
import Security

/// Settings ▸ Sync's records in the person's own iCloud private database (#1670, docs/sync-cloudkit.md): the zone
/// `CloudSync.zoneName` (or a test copy's, `CRA_SYNC_CLOUDKIT_ZONE`, CloudSyncZone) in container `CloudSync.containerID`. No Cra server sees them, and the Chromium profile
/// (logins, cookies, history) is never among them.
///
/// Made only when Settings ▸ Sync ▸ "Sync through CloudKit" asks for it (CloudKitSwitch), and
/// never in a build signed without the CloudKit entitlement for Pi's container: CKContainer traps there, so nothing
/// makes one unless `isEnabled` says so. The file compiles without the entitlement.
final class CloudKitSyncTransport: CloudSyncTransport {
    /// Whether this build can sync through CloudKit: signed for it (CloudSync.signedForCloudKit). Whether it does is the
    /// switch's (CloudKitSwitch.usesCloudKit).
    static var isEnabled: Bool {
        CloudSync.signedForCloudKit(containers: entitlement(CloudSync.containersEntitlement),
                                    services: entitlement(CloudSync.servicesEntitlement))
    }

    /// An entitlement's value in this process's signature, as strings: a list, or one string. Empty when it isn't there.
    static func entitlement(_ name: String) -> [String] {
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, name as CFString, nil) else { return [] }
        if let list = value as? [String] { return list }
        if let one = value as? String { return [one] }
        return []
    }

    private let container: CKContainer
    private let database: CKDatabase
    let zone: CloudSyncZone
    private let zoneID: CKRecordZone.ID

    // A CloudKit account may exist without iCloud Drive. The only preflight API
    // is on CKContainer. Keep the database and transport out of the signed-out path.
    private let accountID: String
    private var mayCreateZone: Bool

    static func checkedAccount(optedIn: Bool, signed: Bool, account: () async throws -> String?) async -> String? {
        guard optedIn, signed, !Task.isCancelled,
              let name = try? await account(), !name.isEmpty, !Task.isCancelled else { return nil }
        return CloudSyncMirror.hash(Data(name.utf8))
    }

    @MainActor static func open(zone: CloudSyncZone, optedIn: Bool, reviewed: Bool, root: URL) async -> CloudSyncMirror? {
        var checkedContainer: CKContainer?
        let signed = Bundle.main.bundleIdentifier == "local.pi.desktop" && isEnabled
        guard let id = await checkedAccount(optedIn: optedIn, signed: signed, account: {
            let client = CKContainer(identifier: CloudSync.containerID)
            guard try await client.accountStatus() == .available, !Task.isCancelled else { return nil }
            checkedContainer = client
            return try await client.userRecordID().recordName
        }), let client = checkedContainer, !Task.isCancelled else { return nil }
        // Each account and zone gets an independent cache. A review is mandatory for
        // the first pairing, or if the user signed into a new account while Pi was closed.
        guard let folder = reviewedFolder(root: root, zone: zone, identity: id, reviewed: reviewed) else { return nil }
        let transport = CloudKitSyncTransport(zone: zone, client: client, identity: id, reviewed: reviewed)
        return CloudSyncMirror(folder: folder, transport: transport)
    }

    static func reviewedFolder(root: URL, zone: CloudSyncZone, identity: String, reviewed: Bool) -> URL? {
        // Never reuse change tokens from a deleted zone, even when re-pairing the same account.
        struct Binding: Codable {
            let zone: String
            let identity: String
            let session: UUID
        }
        let approval = root.appendingPathComponent("approved-account")
        do {
            let binding: Binding
            if reviewed {
                binding = Binding(zone: zone.name, identity: identity, session: UUID())
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try JSONEncoder().encode(binding).write(to: approval, options: .atomic)
            } else {
                binding = try JSONDecoder().decode(Binding.self, from: Data(contentsOf: approval))
                guard binding.zone == zone.name, binding.identity == identity else { return nil }
            }
            return root.appendingPathComponent(binding.session.uuidString)
        } catch { return nil }
    }

    private init(zone: CloudSyncZone, client: CKContainer, identity: String, reviewed: Bool) {
        container = client
        database = client.privateCloudDatabase
        accountID = identity
        mayCreateZone = reviewed
        self.zone = zone
        zoneID = CKRecordZone.ID(zoneName: zone.name, ownerName: CKCurrentUserDefaultName)
    }

    private func checkIdentity() async throws {
        try Task.checkCancellation()
        let name: String
        do { name = try await container.userRecordID().recordName } catch { throw Self.map(error) }
        guard CloudSyncMirror.hash(Data(name.utf8)) == accountID else { throw CloudSyncTransportError.notAuthenticated }
        try Task.checkCancellation()
    }

    /// CloudSyncAvailability's account, from CloudKit.
    func account() async -> CloudSyncAvailability.Account {
        switch try? await container.accountStatus() {
        case .available: return .available
        case .noAccount: return .noAccount
        case .restricted: return .restricted
        case .temporarilyUnavailable: return .temporarilyUnavailable
        default: return .couldNotDetermine
        }
    }

    var accountChanged: Notification.Name? { .CKAccountChanged }

    /// A silent push when another Mac saves in the zone. The app registers for remote notifications and runs a
    /// CloudSyncMirror round when one comes; without push, the round runs on the service's poll.
    func subscribe() async throws {
        try await checkIdentity()
        let subscription = CKRecordZoneSubscription(zoneID: zoneID, subscriptionID: zone.subscriptionID)
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        try await mapped { _ = try await self.database.modifySubscriptions(saving: [subscription], deleting: []) }
    }

    /// The test zone, its records and its subscription. CloudSyncMirror.deleteTestZone asks only for a test zone; this
    /// refuses CraSync as well.
    func deleteZone() async throws {
        try await checkIdentity()
        guard zone.isTest else { return }
        // The subscription first: a zone's subscription may outlive it. One that isn't there is fine.
        _ = try? await database.modifySubscriptions(saving: [], deleting: [zone.subscriptionID])
        let gone: (Error) -> Bool = { [.zoneNotFound, .userDeletedZone].contains(($0 as? CKError)?.code) }
        do {
            let result = try await database.modifyRecordZones(saving: [], deleting: [zoneID])
            for (_, r) in result.deleteResults {
                if case .failure(let error) = r, !gone(error) { throw Self.map(error) }
            }
        } catch let error as CKError where gone(error) {
            return
        } catch let error as CKError where error.code == .partialFailure && (error.partialErrorsByItemID ?? [:]).values.allSatisfy(gone) {
            return
        } catch let error as CKError {
            throw Self.map(error)
        }
    }

    // MARK: CloudSyncTransport

    func fetchChanges(since token: Data?) async throws -> CloudSyncChanges {
        try await checkIdentity()
        let since = token.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        do {
            let result = try await database.recordZoneChanges(inZoneWith: zoneID, since: since)
            mayCreateZone = false
            var changed: [CloudSyncPayload] = []
            var tags: [String: String] = [:]
            for (_, modification) in result.modificationResultsByID {
                guard let record = try? modification.get().record, let payload = Self.payload(record) else { continue }
                changed.append(payload)
                tags[payload.record.name] = Self.tag(record)
            }
            return CloudSyncChanges(changed: changed, deleted: result.deletions.map(\.recordID.recordName), tags: tags,
                                    token: try? NSKeyedArchiver.archivedData(withRootObject: result.changeToken, requiringSecureCoding: true),
                                    moreComing: result.moreComing)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            // Only a freshly reviewed connection can provision a missing zone.
            guard mayCreateZone, error.code == .zoneNotFound else { throw CloudSyncTransportError.zoneGone }
            mayCreateZone = false
            try await checkIdentity()
            try await makeZone()
            return CloudSyncChanges(changed: [], deleted: [], tags: [:], token: nil, moreComing: false)
        } catch {
            throw Self.map(error)
        }
    }

    func save(_ records: [CloudSyncPayload], tags: [String: String], delete: [String], atomically: Bool) async throws -> [String: String] {
        var files: [URL] = []
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        var saving: [CKRecord] = []
        for p in records {
            let record = tags[p.record.name].flatMap(Self.record(tag:)) ?? CKRecord(
                recordType: p.record.kind == .manifest ? CloudSync.manifestRecordType : CloudSync.fileRecordType,
                recordID: CKRecord.ID(recordName: p.record.name, zoneID: zoneID))
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("cra-sync-\(UUID().uuidString)")
            try p.data.write(to: file)
            files.append(file)
            Self.fill(record, path: p.record.path, hash: p.record.hash, payload: file)
            saving.append(record)
        }
        let deleting = delete.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        let result: (saveResults: [CKRecord.ID: Result<CKRecord, Error>], deleteResults: [CKRecord.ID: Result<Void, Error>])
        do {
            // Atomic in a custom zone: all or nothing. A record saved without its tag, or over an older one, fails with
            // serverRecordChanged, and so does the whole save. Not atomic (new records sent ahead, CloudSync.saveBatches):
            // each on its own.
            try await checkIdentity()
            result = try await database.modifyRecords(saving: saving, deleting: deleting, savePolicy: .ifServerRecordUnchanged,
                                                      atomically: atomically)
        } catch {
            throw Self.map(error)
        }
        var saved: [String: String] = [:]
        var failed: [Error] = []
        for (id, r) in result.saveResults {
            switch r {
            case .success(let record): saved[id.recordName] = Self.tag(record)
            case .failure(let error): failed.append(error)
            }
        }
        for (_, r) in result.deleteResults {
            if case .failure(let error) = r { failed.append(error) }
        }
        // In an atomic save the records that were fine fail with batchRequestFailed: the one that wasn't says why.
        if !failed.isEmpty { throw Self.map(failed) }
        return saved
    }

    // MARK: Records

    private func makeZone() async throws {
        try await mapped { _ = try await self.database.modifyRecordZones(saving: [CKRecordZone(zoneID: self.zoneID)], deleting: []) }
    }

    /// A record's fields. The path (names of easels' pictures) and the hash go in `encryptedValues`, encrypted with a key
    /// only the person's devices hold, as CloudKit already does with an asset's bytes: Apple's servers see neither.
    static func fill(_ record: CKRecord, path: String, hash: String, payload file: URL) {
        record.encryptedValues[CloudSync.pathField] = path as NSString
        record.encryptedValues[CloudSync.hashField] = hash as NSString
        record[CloudSync.payloadField] = CKAsset(fileURL: file)
    }

    static func payload(_ record: CKRecord) -> CloudSyncPayload? {
        guard let path = record.encryptedValues[CloudSync.pathField] as? String,
              let hash = record.encryptedValues[CloudSync.hashField] as? String,
              let url = (record[CloudSync.payloadField] as? CKAsset)?.fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let kind: CloudSyncRecord.Kind = record.recordType == CloudSync.manifestRecordType ? .manifest : .file
        return CloudSyncPayload(record: CloudSyncRecord(name: record.recordID.recordName, kind: kind, path: path, hash: hash), data: data)
    }

    /// The record's system fields (its ID and change tag), archived: what saving over this version of it needs.
    private static func tag(_ record: CKRecord) -> String {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData.base64EncodedString()
    }

    private static func record(tag: String) -> CKRecord? {
        guard let data = Data(base64Encoded: tag), let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func mapped(_ body: () async throws -> Void) async throws {
        do { try await body() } catch { throw Self.map(error) }
    }

    /// The codes that ask Cra to slow down, with a retry-after.
    private static let slowDown: Set<CKError.Code> = [.requestRateLimited, .serviceUnavailable, .zoneBusy]

    private static func map(_ error: Error) -> Error {
        guard let error = error as? CKError else { return error }
        if error.code == .partialFailure {
            return map(Array((error.partialErrorsByItemID ?? [:]).values), retryAfter: error.retryAfterSeconds, partial: true)
        }
        return map([error])
    }

    /// What a set of CloudKit errors (one request's, or one record's each) means for a round: the one that decides most.
    private static func map(_ errors: [Error], retryAfter: Double? = nil, partial: Bool = false) -> Error {
        let ck = errors.compactMap { $0 as? CKError }
        let codes = Set(ck.map(\.code))
        if codes.contains(.zoneNotFound) || codes.contains(.userDeletedZone) { return CloudSyncTransportError.zoneGone }
        if codes.contains(.serverRecordChanged) || codes.contains(.unknownItem) { return CloudSyncTransportError.changedOnServer }
        if codes.contains(.changeTokenExpired) { return CloudSyncTransportError.tokenExpired }
        if codes.contains(.limitExceeded) { return CloudSyncTransportError.tooMuchAtOnce }
        if codes.contains(.quotaExceeded) { return CloudSyncTransportError.quotaExceeded }
        if codes.contains(.notAuthenticated) { return CloudSyncTransportError.notAuthenticated }
        let limited = ck.filter { slowDown.contains($0.code) }
        if !limited.isEmpty {
            return CloudSyncTransportError.rateLimited(retryAfter: (limited.compactMap(\.retryAfterSeconds) + [retryAfter].compactMap { $0 }).max())
        }
        if !codes.isDisjoint(with: [.networkUnavailable, .networkFailure, .accountTemporarilyUnavailable, .batchRequestFailed]) {
            return CloudSyncTransportError.notAvailable
        }
        if !partial, errors.count == 1 { return errors[0] }
        return CloudSyncTransportError.notAvailable
    }
}
