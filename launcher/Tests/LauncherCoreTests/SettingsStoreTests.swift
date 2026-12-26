import Foundation
import Testing
@testable import LauncherCore

@MainActor @Suite("Settings file", .iCloud)
struct SettingsStoreTests {
    private let install: GameInstall
    private let store: SettingsStore
    private let autosave = SettingsSchema.setting(.general, "Autosave")

    init() throws {
        install = try Player.current.device("mac")
        store = SettingsStore(install: install)
    }

    /// A value that differs from the one in `zelda3.ini`, for each kind of setting.
    static func other(_ setting: Setting, than value: String) -> String {
        switch setting.kind {
        case .toggle: return parseIniBool(value) ? "0" : "1"
        case .choice(let choices): return choices.last { $0.value != value }!.value
        case .integer(let range, _): return String(value == "\(range.upperBound)" ? range.lowerBound : range.upperBound)
        case .percent: return "35%"
        case .windowSize: return "800x600"
        case .aspectRatio: return "16:10"
        case .file(let extensions): return "my files/a.\(extensions[0])"
        case .text: return "msu/other-"
        case .keys(let labels): return joinList(["Ctrl+F9"] + Array(repeating: "", count: labels.count - 1))
        case .gamepad(let labels): return joinList(["L3"] + Array(repeating: "", count: labels.count - 1))
        }
    }

    @Test(arguments: SettingsSchema.all) func eachSettingSurvivesARestart(_ setting: Setting) throws {
        let new = Self.other(setting, than: store.defaultValue(setting))
        store.set(setting, to: new)
        let next = SettingsStore(install: install)
        #expect(next.value(setting) == new)
        #expect(next.isModified(setting))
        // Nothing else changed.
        #expect(next.modifiedCount(of: SettingsSchema.all) == 1)
        next.reset(setting)
        #expect(SettingsStore(install: install).modifiedCount(of: SettingsSchema.all) == 0)
    }

    @Test func theFirstChangeCopiesTheShippedFileAndLeavesItAlone() throws {
        let shipped = install.templateIni.text
        #expect(!store.hasUserFile)
        store.set(autosave, to: store.value(autosave))
        #expect(!install.userIni.exists)
        store.set(autosave, to: Self.other(autosave, than: store.value(autosave)))
        #expect(store.hasUserFile)
        #expect(store.lastSaved != nil)
        #expect(install.templateIni.text == shipped)
        #expect(install.userIni.text?.components(separatedBy: "\r\n").count == shipped?.components(separatedBy: "\r\n").count)
    }

    @Test(arguments: Preset.allCases) func aStyleSurvivesARestart(_ preset: Preset) {
        store.apply(preset)
        #expect(SettingsStore(install: install).currentPreset == preset)
        #expect(store.currentPreset == preset)
    }

    @Test func theFirstLaunchIsModern() {
        store.applyFirstLaunch()
        #expect(store.currentPreset == .modern)
        #expect(store.value(SettingsSchema.setting(.graphics, "Fullscreen")) == "1")
    }

    /// A save writes the whole file. An edit from outside must not go with it.
    @Test func anEditFromOutsideStays() throws {
        let volume = SettingsSchema.all.first { if case .percent = $0.kind { true } else { false } }!
        store.set(autosave, to: "1")
        var edited = IniDocument(text: try #require(install.userIni.text))
        edited.setValue("35%", section: volume.section.rawValue, key: volume.key)
        try install.userIni.write(edited.text, .now + 5)
        store.set(autosave, to: "0")
        #expect(store.value(volume) == "35%")
        #expect(SettingsStore(install: install).value(volume) == "35%")
    }

    @Test func aSectionGoesBackToItsDefaults() {
        store.apply(.classic)
        let sound = SettingsSchema.settings(in: .sound)
        for setting in sound { store.set(setting, to: Self.other(setting, than: store.value(setting))) }
        #expect(store.modifiedCount(in: .sound) == sound.count)
        store.resetSection(.sound)
        #expect(store.modifiedCount(in: .sound) == 0)
        #expect(store.currentPreset == .classic)
    }

    @Test func restoreDefaultsMovesTheFileToTheTrash() throws {
        store.apply(.modern)
        let trashed = try #require(store.restoreAllDefaults())
        defer { try? FileManager.default.removeItem(at: trashed) }
        #expect(trashed.exists)
        #expect(!install.userIni.exists)
        #expect(!store.hasUserFile)
        #expect(store.modifiedCount(of: SettingsSchema.all) == 0)
        #expect(store.restoreAllDefaults() == nil)
    }

    @Test func aFileThatCannotBeWrittenSaysSo() throws {
        let folder = install.folder.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        store.set(autosave, to: Self.other(autosave, than: store.value(autosave)))
        #expect(store.lastError?.hasPrefix("Could not save zelda3.user.ini: ") == true)
        #expect(!store.hasUserFile)
    }

    @Test func aKeyThatTwoCommandsHaveIsADuplicate() {
        #expect(store.duplicateKeys == [])
        let turbo = SettingsSchema.setting(.keyMap, "Turbo"), pause = SettingsSchema.setting(.keyMap, "Pause")
        store.set(turbo, to: "Shift+F12")
        store.set(pause, to: "shift+f12")
        #expect(store.duplicateKeys == [KeyNames.normalized("Shift+F12")])
    }
}
