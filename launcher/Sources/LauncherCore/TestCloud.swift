#if DEBUG
import CloudKit
import Foundation

/// A folder that acts as the player's iCloud, for tests: `drive/saves` is the folder in iCloud
/// Drive, and `zones/<zone>/<record>` holds the files and the other fields of a record. Two
/// programs with the same folder are two devices of one player. An empty file named `offline`
/// takes the network away, `no account` the account, and `slow` keeps each answer waiting.
struct TestCloud: CloudStore {
    let folder: URL
    /// The folder that `ZELDA3_TEST_CLOUD` names. `~` is the app's own folder.
    static var named: TestCloud? {
        ProcessInfo.processInfo.environment["ZELDA3_TEST_CLOUD"].map {
            TestCloud(folder: URL(filePath: ($0 as NSString).expandingTildeInPath, directoryHint: .isDirectory))
        }
    }

    /// Runs before records are saved, as another device that is faster.
    var beforeSave: @Sendable () throws -> Void = {}

    var cloud: PlayersCloud {
        PlayersCloud(drive: {
            #if os(tvOS)
            nil
            #else
            has("no account") ? nil : folder.appending(path: "drive/saves", directoryHint: .isDirectory)
            #endif
        }, database: {
            if has("no account") { return nil }
            while has("slow") { try await Task.sleep(for: .milliseconds(50)) }
            return self
        }, webMusic: { _, _, _ in throw WebMusic.Problem(errorDescription: "A test gets nothing from the web.") })
    }

    private var fm: FileManager { .default }
    private func has(_ name: String) -> Bool { fm.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false)) }

    /// The folder of a zone. A new iCloud has the default zone only.
    private func zone(_ id: CKRecordZone.ID) throws -> URL {
        if has("offline") { throw CKError(.networkUnavailable) }
        let zone = folder.appending(path: "zones/\(id.zoneName)", directoryHint: .isDirectory)
        if id == .default { try fm.createDirectory(at: zone, withIntermediateDirectories: true) }
        guard fm.fileExists(atPath: zone.path(percentEncoded: false)) else { throw CKError(.zoneNotFound) }
        return zone
    }

    private static let fields = "fields.plist", version = "version", type = "type"

    private func fields(_ record: URL) -> [String: Any]? {
        (try? Data(contentsOf: record.appending(path: Self.fields)))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
    }

    private func load(_ id: CKRecord.ID, keys: [CKRecord.FieldKey]?) throws -> CKRecord {
        let folder = try zone(id.zoneID).appending(path: id.recordName)
        guard let fields = fields(folder) else { throw CKError(.unknownItem) }
        let record = CKRecord(recordType: fields[Self.type] as? String ?? "", recordID: id)
        for (key, value) in fields where key == Self.version || keys?.contains(key) ?? (key != Self.type) { record[key] = value as? CKRecordValue }
        for name in try fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) where name != Self.fields && keys?.contains(name) ?? true {
            record[name] = CKAsset(fileURL: folder.appending(path: name))
        }
        return record
    }

    /// As CloudKit: a record that another device changed since this one was read does not save.
    private func store(_ record: CKRecord, _ policy: CKModifyRecordsOperation.RecordSavePolicy) throws -> CKRecord {
        let folder = try zone(record.recordID.zoneID).appending(path: record.recordID.recordName)
        var fields = fields(folder) ?? [:]
        let version = fields[Self.version] as? Int
        if policy == .ifServerRecordUnchanged, version != record[Self.version] as? Int { throw CKError(.serverRecordChanged) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for key in record.allKeys() {
            if let file = (record[key] as? CKAsset)?.fileURL {
                try Data(contentsOf: file).write(to: folder.appending(path: key), options: .atomic)
            } else {
                fields[key] = record[key]
            }
        }
        (fields[Self.type], fields[Self.version]) = (record.recordType, (version ?? 0) + 1)
        try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0)
            .write(to: folder.appending(path: Self.fields), options: .atomic)
        return try load(record.recordID, keys: nil)
    }

    /// Another device saves a record now.
    func replace(_ id: CKRecord.ID, with fields: [String: any CKRecordValueProtocol]) throws {
        let record = try load(id, keys: [])
        for (key, value) in fields { record[key] = value }
        _ = try store(record, .allKeys)
    }

    func records(for ids: [CKRecord.ID], desiredKeys: [CKRecord.FieldKey]?) async throws -> [CKRecord.ID: Result<CKRecord, any Error>] {
        try ids.forEach { _ = try zone($0.zoneID) }
        return Dictionary(uniqueKeysWithValues: ids.map { id in (id, Result { try load(id, keys: desiredKeys) }) })
    }

    /// Two records at a time, so that a test reads more than one page.
    func page(of id: CKRecordZone.ID, from start: (any Sendable)?, keys: [CKRecord.FieldKey]) async throws -> (records: [CKRecord], next: (any Sendable)?) {
        let names = try fm.contentsOfDirectory(atPath: zone(id).path(percentEncoded: false)).sorted(), first = start as? Int ?? 0
        return (try names.dropFirst(first).prefix(2).map { try load(CKRecord.ID(recordName: $0, zoneID: id), keys: keys) },
                first + 2 < names.count ? first + 2 : nil)
    }

    func save(_ record: CKRecord) async throws -> CKRecord {
        try beforeSave()
        return try store(record, .ifServerRecordUnchanged)
    }

    func save(_ zone: CKRecordZone) async throws -> CKRecordZone {
        _ = try self.zone(.default)
        try fm.createDirectory(at: folder.appending(path: "zones/\(zone.zoneID.zoneName)"), withIntermediateDirectories: true)
        return zone
    }

    func modifyRecords(saving: [CKRecord], deleting: [CKRecord.ID], savePolicy: CKModifyRecordsOperation.RecordSavePolicy, atomically: Bool)
        async throws -> (saveResults: [CKRecord.ID: Result<CKRecord, any Error>], deleteResults: [CKRecord.ID: Result<Void, any Error>]) {
        try beforeSave()
        return (Dictionary(uniqueKeysWithValues: saving.map { record in (record.recordID, Result { try store(record, savePolicy) }) }),
                Dictionary(uniqueKeysWithValues: deleting.map { id in
                    (id, Result { try fm.removeItem(at: zone(id.zoneID).appending(path: id.recordName)) })
                }))
    }

    func deleteRecordZone(withID id: CKRecordZone.ID) async throws -> CKRecordZone.ID {
        try fm.removeItem(at: zone(id))
        return id
    }

    func with<T: Sendable>(_ configuration: CKOperation.Configuration, _ body: @Sendable (any CloudStore) async throws -> T) async throws -> T {
        try await body(self)
    }
}
#endif
