import Foundation
// In-memory replacements for the platform interfaces. Never import or access CloudKit.
enum Bundle { static let main = TestBundle(); final class TestBundle { var bundleIdentifier = "local.pi.desktop" } }
enum CloudKitSyncTransport { static var isEnabled = false }
enum CloudSync { static let containerID = "synthetic.test.local" }
let CKCurrentUserDefaultName = "owner@invalid.test"
typealias CKRecordValue = String
struct CKError: Error {
    enum Code { case permissionFailure,unknownItem,zoneNotFound,userDeletedZone,serverRecordChanged }
    let code: Code
}
struct CKAsset { var fileURL: URL? }
struct CKRecordZone {
    struct ID: Hashable { let zoneName, ownerName: String }
    var zoneID: ID
}
class CKRecord {
    struct ID: Hashable { let recordName: String; let zoneID: CKRecordZone.ID }
    let recordID: ID
    let recordType: String
    var share: CKRecord?
    struct Reference {
        enum Action { case none }
        let recordID: ID
        let action: Action
    }
    var parent: Reference?
    var modificationDate: Date?
    var creatorUserRecordID: ID?
    var lastModifiedUserRecordID: ID?
    var values: [String:Any] = [:]
    init(recordType: String, recordID: ID) { self.recordID = recordID; self.recordType = recordType }
    subscript(_ field: String) -> Any? { get { values[field] } set { values[field] = newValue } }
    func detached() -> CKRecord {
        let c = CKRecord(recordType: recordType, recordID: recordID)
        c.share = share; c.lastModifiedUserRecordID = lastModifiedUserRecordID; c.values = values
        c.parent = parent; c.modificationDate = modificationDate; c.creatorUserRecordID = creatorUserRecordID
        return c
    }
}
struct CKUserIdentity {
    struct Lookup { var emailAddress: String }
    var nameComponents: PersonNameComponents? = nil
    var lookupInfo: Lookup?
    var userRecordID: CKRecord.ID?
    init(_ email: String) { lookupInfo = .init(emailAddress: email); userRecordID = .init(recordName: email, zoneID: .init(zoneName:"test",ownerName:"test")) }
}
final class CKShare: CKRecord {
    enum SystemFieldKey { static let title = "title" }
    enum Status { case pending,accepted }
    enum Permission { case none,readWrite,readOnly }
    enum Role { case owner,privateUser }
    typealias Participant = Person
    final class Person {
        let participantID = UUID().uuidString
        var userIdentity: CKUserIdentity
        var permission: Permission = .none
        var role: Role = .privateUser
        var acceptanceStatus: Status = .pending
        init(_ email: String) { userIdentity = .init(email) }
    }
    final class Metadata: NSObject {
        let share: CKShare
        let containerIdentifier = CloudSync.containerID
        let participant: Person
        var participantRole: Role { participant.role }
        var participantPermission: Permission { participant.permission }
        var participantStatus: Status { participant.acceptanceStatus }
        var hierarchicalRootRecordID: CKRecord.ID? { share.rootID }
        var ownerIdentity: CKUserIdentity { share.owner.userIdentity }
        init(_ share: CKShare, _ person: Person) { self.share = share; self.participant = person }
    }
    var publicPermission: Permission = .readWrite
    var participants = [Person]()
    var owner: Person { participants.first! }
    var currentUserParticipant: Person? { participants.first { $0.userIdentity.lookupInfo?.emailAddress == CKContainer.user } }
    let rootID: CKRecord.ID
    let url = URL(string: "https://icloud.com/simulation")
    init(rootRecord: CKRecord) {
        rootID = rootRecord.recordID
        super.init(recordType: "share", recordID: .init(recordName: "share", zoneID: rootID.zoneID))
        let p = Person(CKContainer.user)
        p.role = .owner; p.permission = .readWrite; p.acceptanceStatus = .accepted
        participants = [p]; rootRecord.share = self
    }
    func addParticipant(_ p: Person) { participants.append(p) }
    func removeParticipant(_ p: Person) { participants.removeAll { $0 === p } }
}
final class CKDatabase {
    enum Policy { case ifServerRecordUnchanged }
    struct Change { var saveResults: [CKRecord.ID:Result<CKRecord,Error>] = [:] }
    let shared: Bool
    init(_ shared: Bool) { self.shared = shared }
    static var zones = Set<CKRecordZone.ID>()
    static let now = Date(timeIntervalSince1970: 1_000)
    static var pulses = 0
    static var records = [CKRecord.ID:CKRecord]()
    static var interrupted = false, half = 0, revisions = 0, requests = 0, reads = 0
    static var share: CKShare? { records.values.compactMap { $0 as? CKShare }.first }
    func save(_ zone: CKRecordZone) async throws -> CKRecordZone {
        precondition(!shared)
        Self.zones.insert(zone.zoneID)
        return zone
    }
    func record(for id: CKRecord.ID) async throws -> CKRecord {
        Self.reads += 1
        guard let x = Self.records[id] else { throw CKError(code:.unknownItem) }
        precondition(shared == (CKContainer.user != CKCurrentUserDefaultName))
        return x.recordType == "share" ? x : x.detached()
    }
    func records(for ids: [CKRecord.ID], desiredKeys: [String]?) async throws -> [CKRecord.ID: Result<CKRecord, Error>] {
        var entries: [CKRecord.ID: Result<CKRecord, Error>] = [:]
        for id in ids {
            do {
                let row = try await record(for: id)
                precondition(desiredKeys == (row.recordType == "PiDocument" ? [] : ["pulse"]))
                row.values = row.values.filter { desiredKeys?.contains($0.key) == true }
                entries[id] = .success(row)
            } catch { entries[id] = .failure(error) }
        }
        return entries
    }
    func modifyRecords(saving: [CKRecord], deleting: [CKRecord.ID], savePolicy: Policy, atomically: Bool) async throws -> Change {
        precondition(atomically && deleting.isEmpty && savePolicy == .ifServerRecordUnchanged)
        var change = Change()
        for row in saving {
            precondition(Self.zones.contains(row.recordID.zoneID))
            if row.recordType == "PiPresence" {
                precondition(row.parent?.recordID == Self.share?.rootID)
                row.creatorUserRecordID = row.creatorUserRecordID ?? CKUserIdentity(CKContainer.user).userRecordID
                row.lastModifiedUserRecordID = CKUserIdentity(CKContainer.user).userRecordID
                row.modificationDate = Self.now
                Self.pulses += 1
            } else if row.recordType != "share" {
                Self.requests += 1
                let temp = (row["revision"] as! CKAsset).fileURL!
                let data = try Data(contentsOf: temp)
                if Self.interrupted {
                    Self.half = data.prefix(data.count / 2).count
                    throw PiShareIssue.offline
                }
                let location = CKContainer.home.appendingPathComponent("remote-asset")
                try data.write(to: location, options:.atomic)
                row["revision"] = CKAsset(fileURL: location)
                row.lastModifiedUserRecordID = CKUserIdentity(CKContainer.user).userRecordID
                Self.revisions += 1
            } else { precondition(!shared) }
            change.saveResults[row.recordID] = .success(row)
        }
        for row in saving { Self.records[row.recordID] = row }
        return change
    }
    func deleteRecord(withID id: CKRecord.ID) async throws -> CKRecord.ID {
        precondition(!shared && Self.records[id] is CKShare)
        Self.records.removeValue(forKey:id)
        return id
    }
}
final class CKContainer {
    static var home = URL(fileURLWithPath:CommandLine.arguments[1])
    static var user = CKCurrentUserDefaultName, constructed = 0, accepted = 0
    static var signedIn = false
    enum Status { case available,unavailable }
    let privateCloudDatabase = CKDatabase(false), sharedCloudDatabase = CKDatabase(true)
    init(identifier: String) { precondition(identifier == CloudSync.containerID); Self.constructed += 1 }
    func accountStatus() async throws -> Status { Self.signedIn ? .available : .unavailable }
    func userRecordID() async throws -> CKRecord.ID { CKUserIdentity(Self.user).userRecordID! }
    func shareParticipants(forEmailAddresses emails: [String]) async throws -> [String:Result<CKShare.Person,Error>] {
        [emails[0]:.success(CKShare.Person(emails[0]))]
    }
    func shareMetadatas(for urls: [URL]) async throws -> [URL:Result<CKShare.Metadata,Error>] {
        guard let share = CKDatabase.share, let p = share.currentUserParticipant, share.url == urls.first else { throw PiShareIssue.denied }
        return [urls[0]:.success(.init(share,p))]
    }
    func accept(_ values: [CKShare.Metadata]) async throws -> [CKShare.Metadata:Result<CKShare.Metadata,Error>] {
        Self.accepted += 1
        values.first!.participant.acceptanceStatus = .accepted
        return [values[0]:.success(values[0])]
    }
}
