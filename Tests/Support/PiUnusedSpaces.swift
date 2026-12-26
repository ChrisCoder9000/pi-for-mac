import Foundation
// Document-only harnesses never select a Spaces file. The combined restore
// harness compiles the production sidebar and the real import implementation.
@MainActor extension SidebarStore {
    static func piValidateRecoveryReceipt(_ url: URL) throws { fatalError() }
    func piPreviewRecoverySpaces(_ data: Data) throws -> [PiDocumentArchive.Space] { fatalError() }
    func piCheckRecoverySpaces(_ spaces: [PiDocumentArchive.Space]) throws -> Int { fatalError() }
    func piRestoreSpaces(_ spaces: [PiDocumentArchive.Space], owner: UUID?, receipt: URL) throws { fatalError() }
    func piUndoRecoverySpaces(receipt: URL) throws -> Bool { fatalError() }
}
