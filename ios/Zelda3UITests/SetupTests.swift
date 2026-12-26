import Foundation
import Testing
import UIKit
import XCUIAutomation
@testable import LauncherCore

/// The first start of the app, in an empty folder.
@MainActor @Suite(.serialized, .endsItsApp) struct SetupTests {
    /// The game runs, with the game data and the Modern style.
    private func check(_ game: Game) throws {
        let data = try Data(contentsOf: game.data)
        try game.wait("the game data", 20) { try (try? Data(contentsOf: game.install.assets)) == data }
        try game.wait("the end of the setup") { !game.says("iCloud") }
        // Only the game's loop opens the settings.
        try game.openSettings()
        #expect(game.button("Modern").isSelected)
        try #expect(game.style == .modern)
    }

    /// The screen says what is missing, and the game starts when another device gives the data.
    @Test func theGameDataComesFromAnotherDevice() async throws {
        let game = try Game()
        try game.player.set("no account")
        game.app.launch()
        #if os(tvOS)
        try game.waitForText("This Apple TV is not signed in to iCloud.")
        #else
        try game.waitForText("This device is not signed in to iCloud.")
        #endif
        try game.player.set("offline")
        try game.player.set("no account", false)
        try game.waitForText("CKErrorDomain")
        try game.player.set("offline", false)
        try game.waitForText("iCloud has no game data yet.")
        // The note has two lines, and the second one says what to do.
        func height(_ text: String) -> Double { game.app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch.frame.height }
        #expect(height("iCloud has no") > 1.4 * height("THE LEGEND"), "the note's second line is cut off")
        try #expect(!game.install.assets.exists)
        let data = try game.data
        _ = try await game.other { try await GameCloud.put(data) }
        try check(game)
        try #expect(game.install.rom == nil)
        // The Mac has new data. It is for the start after the next one.
        let new = game.player.scratch.url.appending(path: "new")
        try new.write("new data")
        _ = try await game.other { try await GameCloud.put(new) }
        game.app.launch()
        try game.wait("the new game data") { try Data(contentsOf: game.install.assets) == Data(contentsOf: new) }
    }

    #if !os(tvOS)
    /// The player can put the ROM in the app's folder with the Files app. The data goes to the
    /// player's other devices.
    @Test func theRomInTheFolderMakesTheGameData() throws {
        let game = try Game()
        try game.player.set("offline")
        try game.copy(game.rom, to: game.folder.appending(path: "zelda3.sfc"))
        game.app.launch()
        try check(game)
        try game.closeSettings()
        try game.player.set("offline", false)
        game.home()
        game.app.activate()
        try game.wait("the game data in iCloud") {
            try (try? Data(contentsOf: game.player.cloud.folder.appending(path: "zones/_defaultZone/zelda3_assets.dat/file"))) == Data(contentsOf: game.data)
        }
    }

    /// iCloud gets the game data while the player looks for the ROM.
    @Test func theGameDoesNotStartUnderThePicker() async throws {
        let game = try Game(), data = try game.data
        game.app.launch()
        try game.press("Choose ROM…")
        try game.wait("the picker") { game.app.buttons["Cancel"].exists }
        _ = try await game.other { try await GameCloud.put(data) }
        // The screen asks iCloud every 5 seconds.
        try await Task.sleep(for: .seconds(6))
        try #expect(!game.install.assets.exists)
        game.app.buttons["Cancel"].tap()
        try check(game)
    }

    @Test func thePlayerChoosesTheRom() throws {
        let game = try Game()
        try game.player.set("offline")
        // The picker's "On My iPhone" or "On My iPad".
        let files = try game.container("group.com.apple.FileProvider.LocalStorage", in: "Shared/AppGroup").appending(path: "File Provider Storage")
        let wrong = files.appending(path: "Wrong.sfc"), right = files.appending(path: "Right.sfc")
        defer { for file in [wrong, right] { try? FileManager.default.removeItem(at: file) } }
        try wrong.write("not a ROM")
        try game.copy(game.rom, to: right)
        game.app.launch()
        try choose("Wrong.sfc", in: game)
        try game.waitForText("This is not the US version, so the game cannot use it.")
        #expect(try game.folder.names == ["saves", "zelda3.ini"])
        try choose("Right.sfc", in: game)
        try check(game)
        try #expect(Data(contentsOf: game.folder.appending(path: "zelda3.sfc")) == Data(contentsOf: game.rom))
    }

    /// The player's own zip of a music pack, with its tracks in a folder.
    @Test func thePlayerChoosesAZipOfTracks() throws {
        let game = try Game(save: "Chapter 2")
        let files = try game.container("group.com.apple.FileProvider.LocalStorage", in: "Shared/AppGroup").appending(path: "File Provider Storage")
        let zip = files.appending(path: "Pack.zip"), pack = game.player.scratch.url.appending(path: "Pack", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: zip) }
        for track in 1...2 { try pack.appending(path: "alttp_msu-\(track).pcm").write("track \(track)") }
        try? FileManager.default.removeItem(at: zip)
        try pack.zip(to: zip)

        game.app.launch()
        try game.playing()
        try game.openSettings()
        let list = game.app.collectionViews.firstMatch, bar = game.app.navigationBars.firstMatch, button = game.button("Choose a Zip…")
        try game.wait("the button", 20) {
            if button.exists, button.frame.minY > bar.frame.maxY, button.frame.maxY < list.frame.maxY {
                // A tap on a list that still moves only stops it.
                let place = button.frame
                Thread.sleep(forTimeInterval: 0.5)
                return button.frame == place
            }
            // A short drag. The list rolls on after it, so the button can go behind the bar: then a short way back.
            let back = button.exists && button.frame.minY <= bar.frame.maxY
            let finger = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: back ? 0.5 : 0.8))
            finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: back ? 40 : -100)), withVelocity: .default, thenHoldForDuration: 0.2)
            return false
        }
        try choose("Pack.zip", with: "Choose a Zip…", in: game)
        try game.waitForText("2 tracks are on this device.")
        #expect(!button.exists)
        let store = SettingsStore(install: try game.install)
        #expect(store.musicMode == "true")
        #expect(store.musicFiles.all.keys.sorted() == ["1.pcm", "2.pcm"])
        #expect(store.musicFiles.url("2.pcm").text == "track 2")
        try game.closeSettings()
        try game.playing()
    }

    /// Chooses a file in the system's picker, which opens at its last place.
    private func choose(_ file: String, with button: String = "Choose ROM…", in game: Game) throws {
        try game.press(button)
        try game.wait("\(file) in the picker", 20) {
            // The picker still moves after a tap.
            Thread.sleep(forTimeInterval: 1)
            for name in [file, "On My \(UIDevice.current.model)", "Browse"] {
                // The page before is still there, beside the screen.
                let places = game.app.descendants(matching: .any).matching(NSPredicate(format: "elementType IN %@ AND (label == %@ OR label BEGINSWITH %@)",
                    [XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.button.rawValue], name, name + ",")).allElementsBoundByIndex
                if let place = places.first(where: { game.app.frame.contains($0.frame) }) {
                    place.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    return name == file
                }
            }
            return false
        }
    }
    #endif
}
