import Foundation
import Testing
import XCUIAutomation
@testable import LauncherCore

/// The ways into the settings screen, and what the game does after a change. What the rows do:
/// `SettingsScreenTests` in Zelda3Tests.
@MainActor @Suite(.serialized, .endsItsApp) struct SettingsTests {
    @Test func aStyleStartsTheGameAgainInTheSameProcessAtTheSamePlace() throws {
        let game = try Game(save: "Chapter 2")
        game.app.launch()
        #if !os(tvOS)
        // The gear goes away, and a touch brings it back. Link's place is not the one in the save.
        try game.playing()
        try game.wait("the gear to hide") { !game.button("Settings").exists }
        try game.press("Down", 0.3)
        #endif
        let (place, process) = (try game.playing(), try game.process())
        // A look at the settings changes nothing.
        try game.openSettings()
        #expect(game.button("Modern").isSelected && !game.button("Classic").isSelected)
        try game.closeSettings()
        #expect(try game.playing() == place)

        try game.openSettings()
        try game.press("Classic widescreen")
        try game.wait("the style in the file") { try game.style == .classicWidescreen }
        try game.closeSettings()
        #expect(try game.playing() == place)
        #expect(try game.process() == process)

        // The style is there at the next start of the app.
        game.app.launch()
        try game.playing()
        try game.openSettings()
        #expect(game.button("Classic widescreen").isSelected)
        try #expect(game.style == .classicWidescreen)
        // The system can ask the app to end while the settings show.
        let start = Date.now
        game.app.terminate()
        #expect(Date.now.timeIntervalSince(start) < 3)
    }

    #if os(tvOS)
    /// Back ends the wait for a controller's button first, then the page, then the settings.
    @Test func backOnTheRemoteGoesOneStep() throws {
        let game = try Game(save: "Chapter 2")
        game.app.launch()
        try game.playing()
        try game.openSettings()
        try game.press("Controller Buttons")
        try game.waitForText("Reset to Defaults")
        try game.press("Select")
        try game.waitForText("Press a button…")
        XCUIRemote.shared.press(.menu)
        try game.wait("the end of the wait") { !game.says("Press a button…") }
        #expect(game.says("Reset to Defaults"))
        XCUIRemote.shared.press(.menu)
        try game.waitForText("Orchestral Music")
        // A page that still slides away takes no press.
        Thread.sleep(forTimeInterval: 1)
        try game.closeSettings()
        try game.playing()
    }

    /// tvOS can empty the app's folder while the app does not run. The app keeps the settings, and
    /// iCloud has the rest.
    @Test func allComesBackWhenTvOSEmptiesTheFolder() async throws {
        let game = try Game(save: "Chapter 2")
        game.app.launch()
        try game.playing()
        try game.openSettings()
        // The app's own defaults, not the ones of this test, keep the copy.
        game.app.launchArguments = []
        try game.press("Classic")
        try game.closeSettings()
        game.app.launch()
        try game.wait("the game") { game.state != nil }
        game.app.terminate()
        let (data, save) = (try game.data, try game.saveInICloud())
        _ = try await game.other { try await GameCloud.put(data) }
        try game.empty()
        game.app.launch()
        try game.wait("the game again", 20) { game.state != nil }
        #expect(try game.style == .classic)
        #expect(try Data(contentsOf: game.install.saves.appending(path: "save0.sav")) == save)
    }
    #else
    @Test func theStartMenusEntryOpensTheSettings() throws {
        let game = try Game(save: "Chapter 2")
        game.app.launch()
        try game.playing()
        try game.press("Start")
        for _ in 0..<6 { try game.press("Up") }
        try game.press("A")
        try game.wait("the settings") { game.app.buttons["Done"].exists }
        // A tap beside the panel closes it too.
        game.app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5)).tap()
        try game.wait("the settings to close") { !game.app.buttons["Done"].exists }
        // The A that chose the entry does not choose it again.
        Thread.sleep(forTimeInterval: 0.5)
        #expect(!game.app.buttons["Done"].exists)
    }
    #endif
}
