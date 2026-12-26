import Foundation
import Testing
@testable import LauncherCore

/// The pack on the web is 553 MB. The stand-in for iCloud keeps each test away from it.
@MainActor @Suite("No test gets the pack from the web", .iCloud)
struct WebMusicTests {
    private let player = Player.current!

    @Test(arguments: [nil, "no account"]) func theStandInGivesNoPack(state: String?) async throws {
        if let state { try player.set(state) }
        let store = SettingsStore(install: try player.device("ipad")), music = CloudMusic()
        music.turn(true, in: store)
        while music.busy { try await Task.sleep(for: .milliseconds(1)) }
        #expect(music.status(store) == "A test gets nothing from the web.")
        #expect(store.musicFiles.all.isEmpty)
    }
}
