import Foundation
import Testing
@testable import LauncherCore

/// The music pack and the sprites of one player on more than one device.
@MainActor @Suite("Music and sprites from device to device", .iCloud)
struct ICloudMusicTests {
    private let player = Player.current!
    private var zone: URL { player.cloud.folder.appending(path: "zones/Music") }

    /// A device with its settings. `tracks` are files of the player's own.
    private func device(_ name: String, tracks: [String: String] = [:]) throws -> SettingsStore {
        let install = try player.device(name)
        for (track, text) in tracks { try install.folder.appending(path: "msu/alttp_msu-\(track)").write(text) }
        return SettingsStore(install: install)
    }

    private func track(_ name: String, _ store: SettingsStore) -> String? { store.install.folder.appending(path: "msu/alttp_msu-\(name)").text }

    private func end(_ music: CloudMusic) async throws { while music.busy { try await Task.sleep(for: .milliseconds(1)) } }
    private func end(_ sprites: CloudSprites) async throws { while sprites.busy { try await Task.sleep(for: .milliseconds(1)) } }

    @Test func thePackOfTheMacPlaysOnTheIPad() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one", "2.pcm": "two", "3.pcm": "three"]), ipad = try device("ipad")
        let (onMac, onIPad) = (CloudMusic(), CloudMusic())
        #expect(onMac.shareStatus(mac) == "Turn on Orchestral Music first. It needs tracks on this Mac.")
        onMac.turn(true, in: mac)
        try await end(onMac)
        #expect(!onMac.isShared)
        #expect(onMac.shareStatus(mac) == "Uses 11 bytes of your iCloud storage.")
        #expect(!zone.exists)

        onMac.share(true, from: mac)
        #expect(onMac.isShared)
        try await end(onMac)
        #expect(onMac.isShared)
        #expect(onMac.shareStatus(mac) == "3 tracks, 11 bytes, are in your iCloud.")

        // The iPad's settings screen opens: it offers the tracks, and gets none before the switch is on.
        onIPad.update(ipad)
        try await end(onIPad)
        #expect(onIPad.status(ipad) == "3 tracks, 11 bytes. Turn this on to download them.")
        #expect(ipad.musicFiles.all.isEmpty)
        onIPad.turn(true, in: ipad)
        #expect(onIPad.busy)
        try await end(onIPad)
        #expect(["1.pcm", "2.pcm", "3.pcm"].map { track($0, ipad) } == ["one", "two", "three"])
        #expect(ipad.musicMode == "true")
        #expect(onIPad.status(ipad) == "3 tracks are on this device.")
    }

    @Test func aStoppedDownloadGoesOnAndGetsNoTrackTwice() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one", "2.pcm": "two", "3.pcm": "three"]), ipad = try device("ipad")
        try await GameCloud.putMusic(mac.musicFiles.pack(mode: "true")!, from: mac.musicFiles, zone: "Music") { _, _ in }
        let pack = try #require(try await GameCloud.music(zone: "Music"))
        await #expect(throws: CancellationError.self) {
            try await GameCloud.getMusic(pack, to: ipad.musicFiles, zone: "Music") { done, _ in if done == 1 { throw CancellationError() } }
        }
        #expect(ipad.musicFiles.all.keys.sorted() == ["1.pcm"])
        let music = CloudMusic()
        music.update(ipad)
        try await end(music)
        #expect(music.status(ipad) == "3 tracks, 11 bytes. Turn this on to download them.")
        ipad.playMusic(mode: "true")
        var counts: [Int] = []
        try await GameCloud.getMusic(pack, to: ipad.musicFiles, zone: "Music") { _, count in counts.append(count) }
        #expect(counts == [2, 2])
        #expect(track("3.pcm", ipad) == "three")
    }

    @Test func theOtherDevicesFollowAChangedPack() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one", "2.pcm": "two"]), ipad = try device("ipad")
        func give() async throws -> [Int] {
            var counts: [Int] = []
            try await GameCloud.putMusic(mac.musicFiles.pack(mode: "true")!, from: mac.musicFiles, zone: "Music") { _, count in counts.append(count) }
            return counts
        }
        #expect(try await give() == [2, 2])
        let music = CloudMusic()
        music.turn(true, in: ipad)
        try await end(music)
        try mac.install.folder.appending(path: "msu/alttp_msu-1.pcm").write("another one", day + 60)
        try FileManager.default.removeItem(at: mac.install.folder.appending(path: "msu/alttp_msu-2.pcm"))
        #expect(try await give() == [1])
        music.update(ipad)
        try await end(music)
        #expect(ipad.musicFiles.all.keys.sorted() == ["1.pcm"])
        #expect(track("1.pcm", ipad) == "another one")
    }

    @Test func aDeviceWithTracksOfThePlayersOwnKeepsThem() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one"]), other = try device("other", tracks: ["1.pcm": "my own", "7.pcm": "seven"])
        try await GameCloud.putMusic(mac.musicFiles.pack(mode: "true")!, from: mac.musicFiles, zone: "Music") { _, _ in }
        let music = CloudMusic()
        music.turn(true, in: other)
        try await end(music)
        #expect([track("1.pcm", other), track("7.pcm", other)] == ["my own", "seven"])
        #expect(music.status(other) == "2 tracks are on this device.")
    }

    @Test func sharingOffTakesThePackOutOfICloudAndLeavesTheTracks() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one"]), ipad = try device("ipad")
        let (onMac, onIPad) = (CloudMusic(), CloudMusic())
        onMac.turn(true, in: mac)
        onMac.share(true, from: mac)
        try await end(onMac)
        onIPad.turn(true, in: ipad)
        try await end(onIPad)
        onMac.share(false, from: mac)
        try await end(onMac)
        #expect(!onMac.isShared)
        #expect(!zone.exists)
        onIPad.update(ipad)
        try await end(onIPad)
        #expect([track("1.pcm", mac), track("1.pcm", ipad)] == ["one", "one"])
    }

    /// Half a first upload is no pack: the record with the mode goes last.
    @Test func halfAnUploadIsNoPack() async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one", "2.pcm": "two"])
        await #expect(throws: CancellationError.self) {
            try await GameCloud.putMusic(mac.musicFiles.pack(mode: "true")!, from: mac.musicFiles, zone: "Music") { done, _ in
                if done == 1 { throw CancellationError() }
            }
        }
        #expect(zone.names == ["1.pcm"])
        #expect(try await GameCloud.music(zone: "Music") == nil)
    }

    @Test(arguments: ["offline", "no account"]) func theMusicSwitchSaysWhyThereIsNoMusic(_ state: String) async throws {
        let mac = try device("mac", tracks: ["1.pcm": "one"])
        let music = CloudMusic()
        music.turn(true, in: mac)
        try await end(music)
        try player.set(state)
        music.share(true, from: mac)
        try await end(music)
        #expect(!zone.exists)
        // The switch keeps what the player asked, and the line below it says why it waits.
        #expect(music.isShared)
        #expect(music.shareStatus(mac).contains(state == "offline" ? "CKErrorDomain" : "not signed in to iCloud"))
        try player.set(state, false)
        music.update(mac)
        try await end(music)
        #expect(music.shareStatus(mac) == "1 tracks, 3 bytes, are in your iCloud.")
    }

    @Test func aTrackOfTheSameSizeAndAnotherDateIsAnotherTrack() {
        let date = Date.now, track = MusicFiles.File(size: 5, date: date)
        // As arguments, not as `.init(…)` in the macro: that gives a wrong result (Xcode 27 beta).
        let (same, later, larger) = (MusicFiles.File(size: 5, date: date + 0.5), MusicFiles.File(size: 5, date: date + 60), MusicFiles.File(size: 6, date: date))
        #expect(track.isSame(as: same))
        #expect(!track.isSame(as: later))
        #expect(!track.isSame(as: larger))
        #expect(!track.isSame(as: nil))
    }

    @Test func theCreditNamesThePackAndLinksToIt() throws {
        let credit = try AttributedString(markdown: CloudMusic.credit)
        #expect(String(credit.characters).contains("Master Orchestral Set by JUD6MENT"))
        #expect(credit.runs.compactMap(\.link) == [URL(string: "https://www.youtube.com/watch?v=Vd-RK6hgg_U")!])
    }

    // MARK: Sprites

    @Test func aSpriteOfTheMacIsAChoiceOnTheTV() async throws {
        let (mac, tv) = (try device("mac"), try device("tv"))
        let (onMac, onTV) = (CloudSprites(), CloudSprites())
        onTV.update(tv.install)
        #expect(onTV.status(tv) == "Asking iCloud…")
        try await end(onTV)
        #expect(onTV.status(tv).hasPrefix("Keeps the same sprites on your Mac"))
        try mac.install.sprites.appending(path: "zero.zspr").write("a sprite")
        onMac.share(true, from: mac)
        try await end(onMac)
        #expect(onMac.isShared)
        #expect(onMac.status(mac) == "On. Sprites on this device: 1.")

        onTV.update(tv.install)
        try await end(onTV)
        #expect(onTV.isShared)
        #expect(tv.spriteChoices.map(\.label) == ["Link", "zero"])
        #expect(tv.install.sprites.appending(path: "zero.zspr").text == "a sprite")

        // The switch is one for all devices, and each device keeps its files.
        onTV.share(false, from: tv)
        #expect(!onTV.isShared)
        try await end(onTV)
        onMac.update(mac.install)
        try await end(onMac)
        #expect(!onMac.isShared)
        #expect(!player.cloud.folder.appending(path: "zones/Sprites").exists)
        #expect(mac.install.spriteNames == ["zero.zspr"] && tv.install.spriteNames == ["zero.zspr"])
    }

    @Test func theSpriteSwitchWaitsForTheNetwork() async throws {
        let mac = try device("mac")
        let sprites = CloudSprites()
        try player.set("offline")
        sprites.share(true, from: mac)
        try await end(sprites)
        #expect(sprites.isShared)
        #expect(sprites.status(mac).contains("CKErrorDomain"))
        try player.set("offline", false)
        sprites.update(mac.install)
        try await end(sprites)
        #expect(sprites.status(mac) == "On, with no sprites yet. Add one on your Mac.")
    }
}
