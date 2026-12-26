import CloudKit
import Foundation

/// The player's iCloud and the web, as the syncs see them. A test puts a stand-in in its place (`TestCloud`).
struct PlayersCloud: Sendable {
    /// The saves folder in iCloud Drive, or nil (`SaveSync.cloudFolder`). It can take long.
    var drive: @Sendable () -> URL?
    /// The player's own database, or nil with no iCloud account or no CloudKit in the build.
    var database: @Sendable () async throws -> (any CloudStore)?
    /// The music pack on the web, for a player with none in iCloud: 553 MB.
    var webMusic: @Sendable (URL, MusicFiles, @MainActor (String) throws -> Void) async throws -> Void = WebMusic.get

    @TaskLocal static var current: PlayersCloud = {
        #if DEBUG
        // For the tests of the app: the Debug app takes a folder for iCloud.
        if let cloud = TestCloud.named { return cloud.cloud }
        #endif
        return PlayersCloud(drive: SaveSync.cloudFolder, database: GameCloud.database)
    }()
}

/// What the syncs need from a CloudKit database.
protocol CloudStore: Sendable {
    func records(for ids: [CKRecord.ID], desiredKeys: [CKRecord.FieldKey]?) async throws -> [CKRecord.ID: Result<CKRecord, any Error>]
    /// Some records of a zone, and where the next ones start. Nil after the last ones.
    func page(of zone: CKRecordZone.ID, from start: (any Sendable)?, keys: [CKRecord.FieldKey]) async throws -> (records: [CKRecord], next: (any Sendable)?)
    func save(_ record: CKRecord) async throws -> CKRecord
    func save(_ zone: CKRecordZone) async throws -> CKRecordZone
    func modifyRecords(saving: [CKRecord], deleting: [CKRecord.ID], savePolicy: CKModifyRecordsOperation.RecordSavePolicy, atomically: Bool)
        async throws -> (saveResults: [CKRecord.ID: Result<CKRecord, any Error>], deleteResults: [CKRecord.ID: Result<Void, any Error>])
    func deleteRecordZone(withID id: CKRecordZone.ID) async throws -> CKRecordZone.ID
    func with<T: Sendable>(_ configuration: CKOperation.Configuration, _ body: @Sendable (any CloudStore) async throws -> T) async throws -> T
}

extension CKDatabase: CloudStore {
    func page(of zone: CKRecordZone.ID, from start: (any Sendable)?, keys: [CKRecord.FieldKey]) async throws -> (records: [CKRecord], next: (any Sendable)?) {
        let page = try await recordZoneChanges(inZoneWith: zone, since: start as? CKServerChangeToken, desiredKeys: keys)
        return (try page.modificationResultsByID.values.map { try $0.get().record }, page.moreComing ? page.changeToken : nil)
    }

    func with<T: Sendable>(_ configuration: CKOperation.Configuration, _ body: @Sendable (any CloudStore) async throws -> T) async throws -> T {
        try await configuredWith(configuration: configuration) { try await body($0) }
    }
}
