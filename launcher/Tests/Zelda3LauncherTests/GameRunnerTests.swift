import AppKit
import Testing
@testable import LauncherCore
@testable import Zelda3Launcher

extension Player {
    /// A source folder that is set up. The game in it is a shell script.
    /// A script that loops asks for its parent, so that it ends with a test run that was stopped.
    func game(_ script: String = "true", name: String = "mac") throws -> GameInstall {
        let install = try device(name)
        try install.binary.write("#!/bin/sh\n\(script)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: install.binary.path(percentEncoded: false))
        // `GameCloud.share` knows a file by its date.
        try install.assets.write("game data", Date(timeIntervalSince1970: Double.random(in: 1e9..<1.7e9)))
        try FileManager.default.createDirectory(at: install.saves, withIntermediateDirectories: true)
        return install
    }

    /// The launcher's defaults, in the test's own folder. By name, macOS leaves a file in ~/Library/Preferences.
    var defaults: UserDefaults { UserDefaults(suiteName: scratch.url.appending(path: "defaults").path(percentEncoded: false))! }

    /// The launcher with a game folder of the test. It never opens another one.
    @MainActor func launcher(_ install: GameInstall, _ arguments: [String] = []) throws -> AppModel {
        try #require(GameInstall.isGameFolder(install.folder))
        _ = appLoop
        return AppModel(arguments: ["", "--folder", install.folder.path(percentEncoded: false)] + arguments, defaults: defaults)
    }

    /// The saves folder in iCloud Drive.
    var drive: URL { cloud.folder.appending(path: "drive/saves") }
}

@MainActor @Suite("Play", .iCloud)
struct GameRunnerTests {
    private let player = Player.current!
    private let runner = GameRunner()

    private func play(_ install: GameInstall) async throws {
        runner.play(install)
        try await wait("the game's end") { runner.activity == .idle }
    }

    @Test func theGameStartsWithTheNewerSaveAndICloudGetsTheGamesSave() async throws {
        let install = try player.game("cat saves/save0.sav > seen; printf 'played on the Mac' > saves/save0.sav; echo 'hello from the game'")
        try install.saves.appending(path: "save0.sav").write("old", .now - 120)
        try player.drive.appending(path: "save0.sav").write("played on the iPad", .now - 60)
        var ends = 0
        runner.onFinish = { ends += 1 }
        runner.play(install)
        #expect(runner.activity == .playing)
        #expect(runner.waitsForSaves)
        try await wait("the game's end") { runner.activity == .idle }
        #expect(!runner.waitsForSaves)
        #expect(install.folder.appending(path: "seen").text == "played on the iPad")
        #expect(install.saves.appending(path: "replaced/save0.sav").text == "old")
        try await wait("the save in iCloud Drive") { player.drive.appending(path: "save0.sav").text == "played on the Mac" }
        let record = player.cloud.folder.appending(path: "zones/Saves/save0.sav/file")
        try await wait("the save in CloudKit") { record.text == "played on the Mac" }
        #expect(runner.lastResult == "zelda3 quit normally.")
        #expect(!runner.lastFailed && !runner.syncFailed)
        #expect(ends == 1)
        try await wait("the game's words") { runner.output.contains("hello from the game") }
        #expect(runner.output.contains("$ zelda3\n"))
        #expect(runner.output.contains(", 1 newer from iCloud"))
    }

    @Test func playGivesTheGameDataForTheTV() async throws {
        let install = try player.game()
        try await play(install)
        let record = player.cloud.folder.appending(path: "zones/_defaultZone/zelda3_assets.dat/file")
        try await wait("the game data in iCloud") { record.text == "game data" }
        try await wait("the note") { runner.output.contains("iCloud: the game data is in iCloud, for the Apple TV app") }
    }

    /// iCloud that hangs must not stop the game for good, and the sync goes on behind it.
    @Test func aSlowICloudDoesNotStopTheGame() async throws {
        let install = try player.game("ls saves > seen")
        // Only CloudKit is slow, so the save is in no other place.
        try player.cloud.folder.appending(path: "zones/Saves/save0.sav/file").write("late")
        try PropertyListSerialization.data(fromPropertyList: ["type": "SaveFile", "version": 1, "modified": Date.now - 60], format: .binary, options: 0)
            .write(to: player.cloud.folder.appending(path: "zones/Saves/save0.sav/fields.plist"))
        try player.set("slow")
        runner.syncLimit = 0.1
        try await play(install)
        #expect(install.folder.appending(path: "seen").text == "")
        #expect(runner.output.contains("iCloud: iCloud takes long. The sync goes on."))
        #expect(runner.syncFailed)
        runner.syncLimit = 10
        try player.set("slow", false)
        try await wait("the late save") { install.saves.appending(path: "save0.sav").text == "late" }
    }

    @Test(arguments: [("offline", "CKErrorDomain"), ("no account", "Not available. Sign in to iCloud on this Mac.")])
    func theGameStartsWithoutICloud(_ state: String, _ note: String) async throws {
        let install = try player.game("echo played > played")
        try player.set(state)
        try await play(install)
        #expect(install.folder.appending(path: "played").exists)
        #expect(runner.syncFailed)
        #expect(runner.syncNote?.contains(note) == true)
    }

    @Test(arguments: [("exit 3", "zelda3 exited with code 3."), ("kill -9 $$", "zelda3 stopped (signal 9).")])
    func aGameThatFailsSaysHow(_ script: String, _ result: String) async throws {
        try await play(try player.game(script))
        #expect(runner.lastResult == result)
        #expect(runner.lastFailed)
        #expect(runner.output.contains("[\(result)]"))
        runner.clearOutput()
        #expect(runner.output.isEmpty && runner.lastResult == nil && !runner.lastFailed)
    }

    /// Stop asks the game to quit, so its autosave runs, and iCloud gets that save.
    @Test func stopLetsTheGameSave() async throws {
        let install = try player.game("trap 'printf autosave > saves/save0.sav; exit 0' TERM; echo ready; while kill -0 $PPID; do sleep 0.02; done")
        runner.play(install)
        // A second click starts no second game.
        runner.play(install)
        try await wait("the game") { runner.output.contains("ready") }
        runner.stop()
        try await wait("the game's end") { runner.activity == .idle }
        #expect(runner.lastResult == "zelda3 quit normally.")
        #expect(runner.output.components(separatedBy: "$ zelda3\n").count == 2)
        try await wait("the autosave in iCloud") { player.drive.appending(path: "save0.sav").text == "autosave" }
    }

    @Test func aGameThatIsNotThereSaysSo() async throws {
        let install = try player.game()
        try FileManager.default.removeItem(at: install.binary)
        try await play(install)
        #expect(runner.output.contains("Could not start zelda3: "))
    }

    @Test func theOneAppBuildRunsItsOwnProgramAsTheGame() async throws {
        let app = try player.game("echo \"arguments: $*\"", name: "app")
        let install = GameInstall(folder: player.scratch.url.appending(path: "data"), bundledBinary: app.binary, bundledIni: app.templateIni)
        try install.prepare()
        try await play(install)
        try await wait("the game's words") { runner.output.contains("arguments: --game\n") }
        #expect(runner.lastResult == "zelda3 quit normally.")
        // There is nothing to build.
        runner.build(install)
        #expect(runner.activity == .idle)
    }

    @Test func aLongOutputKeepsItsEnd() async throws {
        try await play(try player.game("yes 'a line of the game' | head -n 20000; echo 'the last line'"))
        try await wait("the last line") { runner.output.contains("the last line") }
        #expect(runner.output.utf8.count <= 200_000)
    }

    // MARK: While the launcher is open

    @Test func theSavesComeWhenTheLauncherOpensAndAtNews() async throws {
        let install = try player.game("sleep 0.3; ls saves > seen")
        try player.drive.appending(path: "save0.sav").write("first")
        runner.keepSynced(install)
        defer { runner.cloudWatch?.stop() }
        try await wait("the first save") { install.saves.appending(path: "save0.sav").text == "first" }
        try await wait("the note") { runner.output.contains("1 newer from iCloud") }
        // The Apple TV gets the game data as soon as the launcher opens.
        try await wait("the game data") { player.cloud.folder.appending(path: "zones/_defaultZone/zelda3_assets.dat/file").text == "game data" }

        // The sync gets the save from iCloud Drive, then waits for CloudKit.
        try player.set("slow")
        try player.drive.appending(path: "save1.sav").write("second")
        NotificationCenter.default.post(name: .NSMetadataQueryDidUpdate, object: runner.cloudWatch)
        try await wait("the second save") { install.saves.appending(path: "save1.sav").text == "second" }
        // News that comes now starts one more sync.
        try player.drive.appending(path: "save2.sav").write("third")
        NotificationCenter.default.post(name: .NSMetadataQueryDidUpdate, object: runner.cloudWatch)
        try player.set("slow", false)
        try await wait("the third save") { install.saves.appending(path: "save2.sav").text == "third" }
    }

    @Test func noSaveChangesUnderAGameThatRuns() async throws {
        let install = try player.game("echo ready; while [ ! -f go ] && kill -0 $PPID; do sleep 0.02; done; ls saves > seen")
        runner.keepSynced(install)
        defer { runner.cloudWatch?.stop() }
        runner.play(install)
        try await wait("the game") { runner.output.contains("ready") }
        try player.drive.appending(path: "save0.sav").write("from the iPad")
        NotificationCenter.default.post(name: .NSMetadataQueryDidUpdate, object: runner.cloudWatch)
        try await Task.sleep(for: .milliseconds(200))
        try install.folder.appending(path: "go").write("")
        try await wait("the game's end") { runner.activity == .idle }
        #expect(install.folder.appending(path: "seen").text == "")
        try await wait("the save after the game") { install.saves.appending(path: "save0.sav").text == "from the iPad" }
    }

    // MARK: Commands of the setup

    @Test func aCommandSaysIfItWorked() async throws {
        let folder = player.scratch.url
        #expect(await runner.run(URL(filePath: "/usr/bin/true"), [], in: folder))
        #expect(await runner.run(URL(filePath: "/usr/bin/false"), [], in: folder) == false)
        #expect(await runner.run(folder.appending(path: "none"), [], in: folder) == false)
        #expect(await runner.run(URL(filePath: "/usr/bin/env"), ["true"], in: folder))
        #expect(runner.lastResult == "true finished.")
    }
}
