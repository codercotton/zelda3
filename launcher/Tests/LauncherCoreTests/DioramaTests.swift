import Foundation
import Testing
@testable import LauncherCore

private let repo = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// The 3D look: the switch in the Settings sheet and what the first setup does with it.
@Suite("3D look") @MainActor
struct DioramaTests {
    /// A new game folder with the shipped `zelda3.ini`, and the shipped shaders or none.
    private func makeStore(shaders: Bool = true) throws -> SettingsStore {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "zelda3-diorama-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.copyItem(at: repo.appending(path: "zelda3.ini"), to: folder.appending(path: "zelda3.ini"))
        if shaders { try fm.copyItem(at: repo.appending(path: "shaders"), to: folder.appending(path: "shaders")) }
        return SettingsStore(install: GameInstall(folder: folder))
    }

    @Test func theSwitchWritesBothSettingsAndKeepsTheStyle() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.install.folder) }
        store.apply(.classic)
        #expect(store.hasDiorama && !store.diorama)

        store.diorama = true
        #expect(store.diorama)
        #expect(store.value(SettingsSchema.setting(.graphics, "OutputMethod")) == "OpenGL")
        #expect(store.value(SettingsSchema.setting(.graphics, "Shader")) == "shaders/diorama.glslp")
        #expect(store.currentPreset == .classic)
        // A style does not touch it.
        store.apply(.modern)
        #expect(store.diorama)

        store.diorama = false
        #expect(!store.diorama)
        #expect(store.value(SettingsSchema.setting(.graphics, "OutputMethod")) == "SDL")
        #expect(store.value(SettingsSchema.setting(.graphics, "Shader")) == "")
        #expect(store.currentPreset == .modern)
    }

    @Test func theFirstSetupTurnsItOn() throws {
        let store = try makeStore()
        defer { try? FileManager.default.removeItem(at: store.install.folder) }
        store.applyFirstLaunch()
        #expect(store.diorama)
        #expect(store.currentPreset == .modern)
        #expect(store.value(SettingsSchema.setting(.graphics, "Fullscreen")) == "1")
    }

    /// The game cannot start a shader that is not there.
    @Test func aFolderWithNoShaderKeepsItOff() throws {
        let store = try makeStore(shaders: false)
        defer { try? FileManager.default.removeItem(at: store.install.folder) }
        store.applyFirstLaunch()
        #expect(!store.hasDiorama && !store.diorama)
        #expect(store.currentPreset == .modern)
    }
}
