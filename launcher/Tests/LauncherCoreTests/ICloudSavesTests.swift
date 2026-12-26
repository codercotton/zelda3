import CloudKit
import Foundation
import Testing
@testable import LauncherCore

/// The saves of one player on more than one device, with a stand-in for iCloud.
@Suite("Saves in CloudKit", .iCloud)
struct ICloudSavesTests {
    private let player = Player.current!

    @Test func theFirstDeviceGivesItsSavesAndANewOneGetsThem() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        // More files than one page of the list.
        let names = ["modern-slot1.dat", "save0.sav", "save1.sav", "save9.sav", "sram.dat"]
        for (index, name) in names.enumerated() { try mac.appending(path: name).write("mac \(name)", day + Double(index * 60)) }
        try mac.appending(path: "sram.bak").write("a backup")
        #expect(try await GameCloud.syncSaves(mac) == [])
        #expect(try await GameCloud.syncSaves(tv) == names)
        #expect(tv.names == names)
        for (index, name) in names.enumerated() {
            #expect(tv.appending(path: name).text == "mac \(name)")
            #expect(tv.appending(path: name).date == day + Double(index * 60))
        }
        #expect(try await GameCloud.syncSaves(mac) == [])
        #expect(try await GameCloud.syncSaves(tv) == [])
    }

    @Test func theNewerSaveWinsOnEachDeviceAndTheOldOneIsKept() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        try mac.appending(path: "save0.sav").write("old")
        _ = try await GameCloud.syncSaves(mac)
        _ = try await GameCloud.syncSaves(tv)
        try tv.appending(path: "save0.sav").write("played on the TV", day + 60)
        #expect(try await GameCloud.syncSaves(tv) == [])
        #expect(try await GameCloud.syncSaves(mac) == ["save0.sav"])
        #expect(mac.appending(path: "save0.sav").text == "played on the TV")
        #expect(mac.appending(path: "save0.sav").date == day + 60)
        #expect(mac.appending(path: "replaced/save0.sav").text == "old")
        #expect(!tv.appending(path: "replaced").exists)
    }

    @Test func theSameSaveWithANewerDateIsNoNews() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        try mac.appending(path: "save0.sav").write("same", day + 60)
        try tv.appending(path: "save0.sav").write("same")
        _ = try await GameCloud.syncSaves(mac)
        #expect(try await GameCloud.syncSaves(tv) == [])
        #expect(tv.appending(path: "save0.sav").date == day + 60)
        #expect(!tv.appending(path: "replaced").exists)
    }

    @Test func twoDevicesThatSaveAtTheSameMomentEndWithTheNewerSave() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        try mac.appending(path: "save0.sav").write("first")
        _ = try await GameCloud.syncSaves(mac)
        try mac.appending(path: "save0.sav").write("mac", day + 60)
        // The TV's save goes to iCloud between the Mac's list and the Mac's save.
        var cloud = player.cloud
        let record = CKRecord.ID(recordName: "save0.sav", zoneID: .init(zoneName: "Saves"))
        let file = tv.appending(path: "save0.sav")
        try file.write("tv", day + 120)
        cloud.beforeSave = { [cloud] in
            try cloud.replace(record, with: ["modified": day + 120, "file": CKAsset(fileURL: file)])
        }
        let changed = try await PlayersCloud.$current.withValue(cloud.cloud) { try await GameCloud.syncSaves(mac) }
        #expect(changed == [])
        // iCloud keeps the TV's save: the TV's own copy can be gone by now.
        #expect(cloud.folder.appending(path: "zones/Saves/save0.sav/file").text == "tv")
        #expect(try await GameCloud.syncSaves(tv) == [])
        #expect(try await GameCloud.syncSaves(mac) == ["save0.sav"])
        #expect(mac.appending(path: "save0.sav").text == "tv")
        #expect(mac.appending(path: "replaced/save0.sav").text == "mac")
    }

    @Test func aRemovedZoneComesBackFromTheDevices() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        try mac.appending(path: "sram.dat").write("battery")
        _ = try await GameCloud.syncSaves(mac)
        try await GameCloud.forget(zone: "Saves")
        #expect(try await GameCloud.syncSaves(tv) == [])
        _ = try await GameCloud.syncSaves(mac)
        #expect(try await GameCloud.syncSaves(tv) == ["sram.dat"])
    }

    @Test func noNetworkIsAProblemAndNoSaveChanges() async throws {
        let mac = try player.device("mac").saves
        try mac.appending(path: "sram.dat").write("battery")
        try player.set("offline")
        await #expect(throws: CKError.self) { try await GameCloud.syncSaves(mac) }
        #expect(mac.names == ["sram.dat"])
    }

    // MARK: The whole sync

    @MainActor @Test func aSaveFromTheTVComesToTheMacAndToICloudDrive() async throws {
        let (mac, tv) = (try player.device("mac").saves, try player.device("tv").saves)
        let drive = player.cloud.folder.appending(path: "drive/saves")
        try tv.appending(path: "save0.sav").write("tv", day + 60)
        try drive.appending(path: "save0.sav").write("ipad")
        _ = try await GameCloud.syncSaves(tv)
        #expect(await SaveSync.runAll(saves: mac) == .init(changed: ["save0.sav"], available: true))
        #expect(mac.appending(path: "save0.sav").text == "tv")
        #expect(drive.appending(path: "save0.sav").text == "tv")
    }

    @MainActor @Test func withNoNetworkTheSavesInICloudDriveStillCome() async throws {
        let mac = try player.device("mac").saves
        try player.cloud.folder.appending(path: "drive/saves/save0.sav").write("ipad")
        try player.set("offline")
        let report = await SaveSync.runAll(saves: mac)
        #expect(report.changed == ["save0.sav"])
        #expect(report.available)
        #expect(report.problem != nil)
        #expect(mac.appending(path: "save0.sav").text == "ipad")
    }

    @MainActor @Test func aDeviceWithNoAccountSyncsNothing() async throws {
        let mac = try player.device("mac").saves
        try mac.appending(path: "sram.dat").write("battery")
        try player.set("no account")
        let report = await SaveSync.runAll(saves: mac)
        #expect(report == .init())
        #expect(player.cloud.folder.names == ["no account"])
    }

    /// Two syncs at once could each replace the file that the other one reads.
    @MainActor @Test func oneWholeSyncRunsAtATime() async throws {
        let mac = try player.device("mac").saves
        let steps = Steps()
        let cloud = PlayersCloud(drive: {
            steps.add("in"); Thread.sleep(forTimeInterval: 0.05); steps.add("out")
            return nil
        }, database: { nil })
        await PlayersCloud.$current.withValue(cloud) {
            async let first = SaveSync.runAll(saves: mac)
            async let second = SaveSync.runAll(saves: mac)
            _ = await (first, second)
        }
        #expect(steps.all == ["in", "out", "in", "out"])
    }

    @MainActor @Test func newsFromICloudDriveCallsTheApp() {
        var count = 0
        let query = SaveSync.watchCloud { count += 1 }
        defer { query.stop() }
        NotificationCenter.default.post(name: .NSMetadataQueryDidUpdate, object: query)
        NotificationCenter.default.post(name: .NSMetadataQueryDidUpdate, object: NSMetadataQuery())
        #expect(count == 1)
    }
}

/// What happened, in its order, from any thread.
final class Steps: @unchecked Sendable {
    private let lock = NSLock()
    private var steps: [String] = []
    func add(_ step: String) { lock.withLock { steps.append(step) } }
    var all: [String] { lock.withLock { steps } }
}
