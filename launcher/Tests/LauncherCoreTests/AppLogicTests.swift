import Foundation
import Testing
@testable import LauncherCore

/// The parts of the iPhone, iPad and Apple TV app that need no screen.
@Suite("App logic", .iCloud)
struct AppLogicTests {
    private let install: GameInstall

    init() throws { install = try Player.current.device("ipad") }

    // MARK: The ROM that the player chose

    @Test func aWrongRomSaysWhyAndChangesNothing() throws {
        let file = install.folder.appending(path: "other.sfc")
        try file.write("hello")
        #expect(install.install(chosen: file) == "This is not the US version, so the game cannot use it.")
        #expect(install.install(chosen: install.folder) == "This file cannot be read.")
        // The coordinated read finds no file: the words are the system's.
        #expect(install.install(chosen: install.folder.appending(path: "none.sfc")) != nil)
        #expect(install.rom == nil)
        #expect(!install.userIni.exists)
    }

    @Test(.enabled(if: repoFolder.appending(path: "zelda3.sfc").exists, "needs your ROM as zelda3.sfc in the repo's root"))
    func theRightRomSetsTheGameUp() {
        #expect(install.install(chosen: repoFolder.appending(path: "zelda3.sfc")) == nil)
        #expect(install.rom?.lastPathComponent == "zelda3.sfc")
        #expect(install.userIni.exists)
    }

    @Test func aFolderThatCannotBeWrittenSaysWhy() throws {
        let rom = repoFolder.appending(path: "zelda3.sfc")
        try #require(rom.exists, "needs your ROM as zelda3.sfc in the repo's root")
        let folder = install.folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        #expect(install.install(chosen: rom)?.contains("permission") == true)
    }

    // MARK: The settings screen

    /// A new setting shows in the app, or its key joins this list with a reason.
    @Test func everySettingShowsInTheAppOrIsHiddenOnPurpose() {
        let hidden = Dictionary(grouping: SettingsSchema.all.filter { !SettingsSchema.isInApp($0) }, by: \.section).mapValues { Set($0.map(\.key)) }
        // Nothing to do on these devices: no window, no title bar, one renderer, no other app beside
        // the game. Another language needs the data of another ROM.
        #expect(hidden[.general] == ["DisplayPerfInTitle", "Language"])
        // The same, and files: Link's Look has a row of its own, and shaders need the renderer that is not there.
        #expect(hidden[.graphics] == ["WindowSize", "WindowScale", "Fullscreen", "IgnoreAspectRatio", "OutputMethod", "LinkGraphics", "Shader"])
        // The place of the tracks: the Orchestral Music switch uses it.
        #expect(hidden[.sound] == ["MSUPath"])
        #expect(hidden[.features] == ["CompanionApi"])
        // Keys are for the Mac, and the buttons have a page of their own.
        #expect(hidden[.keyMap]?.count == SettingsSchema.settings(in: .keyMap).count)
        #expect(hidden[.gamepadMap] == ["Controls"])
    }

    // MARK: The row that waits for a button

    /// Reads the controller 30 times a second, as the screen does. Returns what the rows got.
    private func read(_ wait: inout ButtonWait, _ presses: [String], from start: Date = day) -> [String] {
        presses.enumerated().compactMap { index, press in
            wait.read(press, now: start + Double(index) / 30).map { "\($0) \(press)" }
        }
    }

    @Test func theRowTakesTheNextButtonAndNotTheOneThatChoseIt() {
        var wait = ButtonWait(locks: false)
        wait.choose(3)
        #expect(wait.row == 3)
        #expect(read(&wait, ["A", "A", "", "", "X", "X", "", "Y"]) == ["3 X"])
        #expect(wait == ButtonWait(locks: false).after { _ = $0.read("", now: day) })
    }

    @Test func aSecondTouchEndsTheWait() {
        var wait = ButtonWait(locks: false)
        wait.choose(3)
        wait.choose(3)
        #expect(wait.row == nil)
        #expect(read(&wait, ["", "X"]) == [])
        wait.choose(3)
        wait.choose(5)
        #expect(read(&wait, ["", "X"]) == ["5 X"])
    }

    @Test func onTheTVTheScreenIsLockedUntilTheButtonIsUp() {
        var wait = ButtonWait(locks: true)
        wait.choose(3)
        #expect(wait.locked == 3)
        // Another row cannot take the wait: the press is for the game's button.
        wait.choose(5)
        #expect(wait.row == 3)
        #expect(read(&wait, ["A", "", "B", "B", "B"]) == ["3 B"])
        #expect(wait.row == nil && wait.locked == 3)
        #expect(read(&wait, ["", ""], from: day + 0.2) == [])
        #expect(wait.locked == 3)
        #expect(read(&wait, [""], from: day + 1) == [])
        #expect(wait.locked == nil)
    }

    @Test func backOnTheRemoteEndsTheWaitButTheControllersBIsAnAnswer() {
        var wait = ButtonWait(locks: true)
        wait.cancel(now: day)
        #expect(wait == ButtonWait(locks: true))
        wait.choose(3)
        #expect(read(&wait, [""]) == [])
        wait.cancel(now: day)
        #expect(read(&wait, ["", "B"]) == ["3 B"])
        #expect(read(&wait, [""], from: day + 1) == [])
        wait.choose(4)
        wait.cancel(now: day + 1)
        #expect(read(&wait, [""], from: day + 2) == [])
        #expect(wait.row == nil && wait.locked == nil)
    }
}

private extension ButtonWait {
    func after(_ change: (inout Self) -> Void) -> Self {
        var copy = self
        change(&copy)
        return copy
    }
}
