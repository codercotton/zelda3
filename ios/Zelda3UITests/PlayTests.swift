import Foundation
import Testing
import XCUIAutomation
@testable import LauncherCore

/// The saves and the game, on the running app.
@MainActor @Suite(.serialized, .endsItsApp) struct PlayTests {
    @Test func theGameSavesWhenItLeavesTheScreenAndStartsThereAgain() throws {
        let game = try Game(save: "Chapter 2")
        let old = try Data(contentsOf: game.install.saves.appending(path: "save0.sav"))
        game.app.launch()
        let start = try game.playing()
        #if !os(tvOS)
        // An on-screen button moves Link.
        try game.press("Down", 1)
        try game.wait("Link to walk") { game.state?.link.y != start.link.y }
        #endif
        let left = try game.playing()
        game.home()
        try game.wait("the save") { try Data(contentsOf: game.install.saves.appending(path: "save0.sav")) != old }
        try game.wait("the save in iCloud") { try game.saveInICloud() != old }
        game.app.launch()
        #expect(try game.playing() == left)
    }

    @Test func aNewerSaveOfAnotherDeviceLoadsWhenTheAppComesBack() async throws {
        let game = try Game(save: "Chapter 2")
        game.app.launch()
        let (here, process) = (try game.playing(), try game.process())
        let old = try Data(contentsOf: game.install.saves.appending(path: "save0.sav"))
        game.home()
        // The app gives this save when it leaves the screen. `app.state` can stay as it was.
        try game.wait("the save in iCloud") { try game.saveInICloud() != old }
        // The Mac plays on.
        let mac = try game.player.device("mac")
        try game.copy(Game.save("Chapter 3"), to: mac.saves.appending(path: "save0.sav"), .now + 60)
        try await game.other { #expect(await SaveSync.runAll(saves: mac.saves).problem == nil) }
        game.app.activate()
        try game.wait("the Mac's save") { game.state.map { $0.in_game && $0.area != here.area } == true }
        #expect(try game.process() == process)
    }

    /// An iCloud that does not answer keeps the game waiting for 10 seconds at most. A newer save
    /// loads when it comes.
    @Test func aSlowICloudDoesNotStopTheStart() async throws {
        let game = try Game(save: "Chapter 2"), mac = try game.player.device("mac")
        try game.copy(Game.save("Chapter 3"), to: mac.saves.appending(path: "save0.sav"), .now)
        try await game.other { #expect(await SaveSync.runAll(saves: mac.saves).problem == nil) }
        try? FileManager.default.removeItem(at: game.player.cloud.folder.appending(path: "drive"))
        try game.player.set("slow")
        game.app.launch()
        try await Task.sleep(for: .seconds(4))
        #expect(game.state == nil, "the game starts before the sync has had its time")
        let old = try game.playing(20)
        try game.player.set("slow", false)
        try game.wait("the Mac's save") { game.state.map { $0.in_game && $0.area != old.area } == true }
    }

    #if !os(tvOS)
    /// A thumb on the on-screen L cannot steer too, so that L toggles the lock-on. The settings say
    /// Hold. An enemy is near Link in this save.
    @Test func theOnScreenLTogglesTheLock() throws {
        let game = try Game(save: "Chapter 4")
        game.app.launch()
        try game.playing()
        // Leaves the app, and reads `lockon_target` (`src/features.h`) from the save.
        func lock() throws -> UInt8 {
            let old = try? game.saveInICloud()
            game.home()
            try game.wait("the save") { try game.saveInICloud() != old }
            let save = try game.saveInICloud()
            func number(_ at: Int) -> Int { save.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: UInt32.self)) } }
            // The log, the first snapshot if there is one, and the last one, which ends with the memory.
            let memory = 32 + number(8) + number(24) * (1 + number(20) & 1) - 4 - 0x20000
            game.app.activate()
            try game.playing()
            return save[memory + 0x66E]
        }
        try game.press("L")
        #expect(try lock() == 14, "a tap locks on, and the lock stays")
        try game.press("L")
        #expect(try lock() == 0, "the next tap ends the lock")
    }

    /// The three files of the game's own file select are in `sram.dat`. A game that runs on with the
    /// old ones would write them over the newer ones.
    @Test func theFilesOfAnotherDeviceAreInTheFileSelect() async throws {
        let game = try Game(save: "Chapter 2"), files = "sram.dat"
        game.app.launch()
        let stage = try game.playing().progress.stage
        #expect(stage > 0)
        // Save and quit, in the start menu.
        try game.press("Start")
        for _ in 0..<6 { try game.press("Up") }
        try game.press("Right")
        try game.press("A")
        try game.wait("the game's files") { try game.install.saves.appending(path: files).exists }
        let mac = try game.player.device("mac")
        try game.copy(game.install.saves.appending(path: files), to: mac.saves.appending(path: files), .now + 60)
        game.app.terminate()

        // Another device, with no save. The game is at its title.
        try FileManager.default.removeItem(at: game.install.saves)
        try FileManager.default.removeItem(at: game.player.cloud.folder)
        SettingsStore(install: try game.install).set(SettingsSchema.setting(.general, "Autosave"), to: "0")
        game.app.launch()
        try game.wait("the title") { game.state?.in_game == false }
        game.home()
        try await game.other { #expect(await SaveSync.runAll(saves: mac.saves).problem == nil) }
        game.app.activate()
        try game.wait("the Mac's files") { try game.install.saves.appending(path: files).exists }
        try game.wait("the game of the Mac's file", 30) {
            if game.state?.in_game == true { return true }
            try game.press("Start")
            return false
        }
        #expect(game.state?.progress.stage == stage)
    }
    #endif

    @Test(arguments: ["offline", "no account"]) func theGamePlaysWithoutICloud(_ state: String) throws {
        let game = try Game(save: "Chapter 2")
        try game.player.set(state)
        game.app.launch()
        try game.playing()
    }
}
