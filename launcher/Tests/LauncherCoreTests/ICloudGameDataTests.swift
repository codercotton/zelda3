import CloudKit
import Foundation
import Testing
@testable import LauncherCore

/// The Mac gives the game data, and the Apple TV gets it.
@Suite("Game data from device to device", .serialized, .iCloud)
struct ICloudGameDataTests {
    private let player = Player.current!

    @Test func theTVGetsTheDataOfTheMac() async throws {
        let (mac, tv) = (try player.device("mac").assets, try player.device("tv").assets)
        try mac.write("game data")
        #expect(try await GameCloud.get(tv) == .missing)
        #expect(try await GameCloud.put(mac) == .copied)
        #expect(try await GameCloud.put(mac) == .same)
        #expect(try await GameCloud.get(tv) == .copied)
        #expect(tv.text == "game data")
        #expect(try await GameCloud.get(tv) == .same)
        // A new build of the game has new data.
        try mac.write("newer game data")
        #expect(try await GameCloud.put(mac) == .copied)
        #expect(try await GameCloud.get(tv) == .copied)
        #expect(tv.text == "newer game data")
    }

    @Test func aDeviceKeepsItsDataWithNoNetworkAndWithNoneInICloud() async throws {
        let tv = try player.device("tv").assets
        try tv.write("game data")
        #expect(try await GameCloud.get(tv) == .missing)
        try player.set("offline")
        await #expect(throws: CKError.self) { try await GameCloud.get(tv) }
        await #expect(throws: CKError.self) { try await GameCloud.put(tv) }
        #expect(tv.text == "game data")
    }

    /// `share` runs at each start: it asks iCloud once for a file, and again after a failure.
    @MainActor @Test func aFileGoesOnceAndAgainAfterAFailure() async throws {
        let mac = try player.device("mac").assets
        // A date of its own: `share` knows the last file by its date.
        try mac.write("game data", Date(timeIntervalSince1970: Double.random(in: 1e9..<1.7e9)))
        let record = player.cloud.folder.appending(path: "zones/_defaultZone/zelda3_assets.dat/file")
        var notes: [String] = []
        func share() async throws -> [String] {
            notes = []
            GameCloud.share(mac) { notes.append($0) }
            // A call with nothing to do gives no note, so wait a moment.
            for _ in 0..<20 where notes.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            return notes
        }
        try player.set("offline")
        #expect(try await share().first?.hasPrefix("the game data did not go to iCloud: ") == true)
        try player.set("offline", false)
        try player.set("no account")
        #expect(try await share() == [])
        try player.set("no account", false)
        #expect(try await share() == ["the game data is in iCloud, for the Apple TV app"])
        #expect(record.text == "game data")
        try FileManager.default.removeItem(at: record.deletingLastPathComponent())
        #expect(try await share() == [])
        #expect(!record.exists)
        GameCloud.share(mac.appending(path: "none")) { _ in Issue.record("there is no file") }
    }
}
