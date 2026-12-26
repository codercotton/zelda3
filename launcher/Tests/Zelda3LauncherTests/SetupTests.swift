import AppKit
import Foundation
import Testing
@testable import LauncherCore
@testable import Zelda3Launcher

private let rom = repoFolder.appending(path: "zelda3.sfc")

extension Trait where Self == ConditionTrait {
    /// The player's own ROM is not in the repository.
    static var needsRom: Self { .enabled(if: rom.exists, "needs your ROM as zelda3.sfc in the repo's root") }
}

/// What `make` does in a source folder of a test.
private let builds = "all:\n\tprintf '#!/bin/sh\\n' > zelda3; chmod +x zelda3; printf data > zelda3_assets.dat\n"

@MainActor @Suite("Setup", .iCloud)
struct SetupTests {
    private let player = Player.current!
    private let runner = GameRunner()

    /// A source folder that nobody built yet.
    private func source(make: String = builds) throws -> GameInstall {
        let install = try player.device("source")
        try install.folder.appending(path: "src/zelda_rtl.c").write("")
        try install.folder.appending(path: "Makefile").write(make)
        return install
    }

    private func run(_ setup: GameSetup) async -> Bool { await setup.run(runner: runner, store: SettingsStore(install: setup.install)) }
    private func states(_ setup: GameSetup) -> [GameSetup.StepState] { setup.steps.map(\.state) }

    @Test func aWrongRomDoesNotStart() async throws {
        let setup = GameSetup(install: try source())
        #expect(!setup.canStart)
        #expect(states(setup) == [.waiting, .waiting, .waiting])
        let other = player.scratch.url.appending(path: "other.sfc")
        try other.write("hello")
        setup.select(other)
        guard case .wrongVersion = setup.romCheck else { Issue.record("\(String(describing: setup.romCheck))"); return }
        #expect(!setup.canStart)
        #expect(await run(setup) == false)
        setup.select(player.scratch.url.appending(path: "none.sfc"))
        #expect(setup.romCheck == .unreadable)
        #expect(!setup.canStart)
        #expect(setup.install.rom == nil)
        #expect(!setup.install.userIni.exists)
    }

    @Test(.needsRom) func aSourceFolderBuildsAndTheNextSetupSkipsWhatIsDone() async throws {
        let install = try source()
        let setup = GameSetup(install: install)
        #expect(setup.steps[1].title == "Build the game and extract its graphics and sound")
        setup.select(rom)
        #expect(setup.canStart)
        #expect(await run(setup))
        #expect(states(setup) == [.done, .done, .done])
        #expect(install.status().canPlay)
        #expect(install.rom?.lastPathComponent == "zelda3.sfc")
        #expect(SettingsStore(install: install).currentPreset == .modern)

        let next = GameSetup(install: install)
        #expect(next.rom?.lastPathComponent == "zelda3.sfc")
        #expect(states(next) == [.alreadyDone, .alreadyDone, .waiting])
        try FileManager.default.removeItem(at: install.assets)
        #expect(GameSetup(install: install).steps[1].title == "Extract the game's graphics and sound")
    }

    @Test(.needsRom) func aBuildThatFailsSaysSoAndCanRunAgain() async throws {
        let install = try source(make: "all:\n\t@echo 'main.c:1: a mistake'; exit 1\n")
        let setup = GameSetup(install: install)
        setup.select(rom)
        #expect(await run(setup) == false)
        #expect(states(setup) == [.done, .failed, .waiting])
        #expect(setup.failure == "The build did not finish. The details are below.")
        #expect(!setup.isRunning && setup.canStart)
        #expect(!install.userIni.exists)
        try await wait("make's words") { runner.output.contains("main.c:1: a mistake") }
        try install.folder.appending(path: "Makefile").write(builds)
        #expect(await run(setup))
        #expect(setup.failure == nil)
    }

    @Test(.needsRom) func aMacWithoutSDL2SaysWhatToInstall() async throws {
        let setup = GameSetup(install: try source())
        setup.select(rom)
        runner.path = "/usr/bin:/bin"
        #expect(await run(setup) == false)
        #expect(setup.failure == "SDL2 is missing. Install it with Homebrew (brew install sdl2), then try again.")
    }

    @Test(.needsRom) func theOneAppBuildExtractsWithItsOwnProgram() async throws {
        let app = try player.game("[ \"$*\" = '--game --extract-assets' ] && [ ! -f broken ] && printf data > zelda3_assets.dat", name: "app")
        let install = GameInstall(folder: player.scratch.url.appending(path: "data"), bundledBinary: app.binary, bundledIni: app.templateIni)
        try install.prepare()
        try install.folder.appending(path: "broken").write("")
        let setup = GameSetup(install: install)
        #expect(setup.steps.map(\.id) == [.rom, .assets, .settings])
        setup.select(rom)
        #expect(await run(setup) == false)
        #expect(setup.failure == "The game could not extract its graphics and sound. The details are below.")
        #expect(states(setup) == [.done, .failed, .waiting])
        try FileManager.default.removeItem(at: install.folder.appending(path: "broken"))
        #expect(await run(setup))
        #expect(states(setup) == [.alreadyDone, .done, .done])
        #expect(install.assets.text == "data")
    }

    @Test(.needsRom) func aWrongFileInTheRomsPlaceGoesToTheTrash() async throws {
        let install = try source()
        try install.folder.appending(path: "zelda3.sfc").write("not the ROM")
        let setup = GameSetup(install: install)
        #expect(!setup.canStart)
        setup.select(rom)
        #expect(await run(setup))
        let trashed = try #require(setup.trashed as URL?)
        defer { try? FileManager.default.removeItem(at: trashed) }
        #expect(trashed.exists)
        #expect(RomCheck.check(install.rom!) == .valid)
    }

    @Test(.needsRom) func aFolderThatCannotBeWrittenSaysWhy() async throws {
        let install = try source()
        let setup = GameSetup(install: install)
        setup.select(rom)
        let folder = install.folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        #expect(await run(setup) == false)
        #expect(setup.failure?.hasPrefix("Could not copy the ROM into the game folder: ") == true)
        #expect(states(setup) == [.failed, .waiting, .waiting])
    }

    // MARK: The model

    private func launcher(_ install: GameInstall, _ arguments: String...) throws -> AppModel { try player.launcher(install, arguments) }
    private var defaults: UserDefaults { player.defaults }

    @Test(.needsRom) func theSetupSheetShowsUntilTheSetupIsDone() async throws {
        let install = try source()
        let first = try launcher(install)
        #expect(first.sheet == .setup)
        #expect(!first.isReady && !first.canPlay)
        first.sheet = nil
        // The big button opens the setup again: there is no game to play yet.
        first.primaryAction()
        #expect(first.sheet == .setup)
        // Not finished: the next start shows it too.
        #expect(try launcher(install).sheet == .setup)

        let second = try launcher(install, "--setup-with-rom", rom.path(percentEncoded: false))
        try await wait("the setup") { second.sheet == nil }
        #expect(second.setupDone && second.canPlay)
        #expect(second.store?.currentPreset == .modern)
        #expect(try launcher(install).sheet == nil)
    }

    @Test func theBigButtonPlaysAndStops() async throws {
        let install = try player.game("trap 'exit 0' TERM; echo ready; while kill -0 $PPID; do sleep 0.02; done")
        let model = try launcher(install)
        #expect(model.canPlay)
        model.primaryAction()
        try await wait("the game") { model.runner.output.contains("ready") }
        #expect(!model.canPlay)
        model.primaryAction()
        try await wait("the game's end") { model.runner.activity == .idle }
        #expect(model.canPlay)
        model.playOrStop()
        try await wait("the game again") { model.runner.activity == .playing }
        try await wait("the game's words") { model.runner.output.components(separatedBy: "ready").count == 3 }
        model.playOrStop()
        try await wait("the game's end again") { model.runner.activity == .idle }
    }

    @Test func thePlayArgumentPlays() async throws {
        let install = try player.game("echo played > played")
        let model = try launcher(install, "--play")
        try await wait("the game") { install.folder.appending(path: "played").exists }
        try await wait("the game's end") { model.runner.activity == .idle }
    }

    @Test func theLauncherSyncsWhenItOpensAndASnapshotDoesNot() async throws {
        let install = try player.game()
        try install.saves.appending(path: "save0.sav").write("mine")
        _ = try launcher(install, "--snapshot", "nowhere")
        try await Task.sleep(for: .milliseconds(200))
        #expect(!player.cloud.folder.exists)
        let model = try launcher(install)
        try await wait("the save in iCloud") { player.drive.appending(path: "save0.sav").text == "mine" }
        model.runner.cloudWatch?.stop()
    }

    @Test func theLauncherSeesWhatChangedOutsideWhenItComesToTheFront() async throws {
        let install = try source()
        let model = try launcher(install, "--snapshot", "nowhere")
        let store = try #require(model.store)
        try install.userIni.write(install.templateIni.text!.replacing("Autosave = 0", with: "Autosave = 1"))
        let built = try player.game(name: "built")
        try FileManager.default.copyItem(at: built.binary, to: install.binary)
        try FileManager.default.copyItem(at: built.assets, to: install.assets)
        #expect(!store.hasUserFile && !model.isReady)
        model.becameActive()
        #expect(store.hasUserFile && model.isReady)
    }

    @Test func aChosenFolderIsRememberedAndTheOneAppBuildIsNot() async throws {
        let (install, app) = (try source(), try player.game(name: "app"))
        let model = try launcher(try player.game(), "--snapshot", "nowhere")
        #expect(defaults.string(forKey: "gameFolder") == nil)
        model.use(install)
        #expect(defaults.string(forKey: "gameFolder") == install.folder.path(percentEncoded: false))
        #expect(model.install == install && model.canBuild)
        model.use(GameInstall(folder: player.scratch.url.appending(path: "data"), bundledBinary: app.binary, bundledIni: app.templateIni))
        #expect(defaults.string(forKey: "gameFolder") == install.folder.path(percentEncoded: false))
        #expect(!model.canBuild)
    }

    @Test func buildRunsMakeAndShowsItsOutput() async throws {
        let install = try source()
        let model = try launcher(install, "--snapshot", "nowhere")
        model.build()
        #expect(model.advancedPane == .game)
        #expect(model.runner.activity == .building)
        try await wait("the build") { model.runner.activity == .idle }
        #expect(model.runner.lastResult == "Build finished.")
        #expect(model.isReady)
    }
}
