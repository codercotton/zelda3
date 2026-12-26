import Foundation
import LauncherCore
import Testing

/// The settings screens write `zelda3.user.ini`, and the game's own parser (`src/config.c`) reads it.
@MainActor @Suite(.serialized) struct ParserTests {
    private let store: SettingsStore

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: "parser", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: #require(Bundle.main.url(forResource: "zelda3", withExtension: "ini")), to: folder.appending(path: "zelda3.ini"))
        // A setting at its default writes no file, so start with one.
        try FileManager.default.copyItem(at: folder.appending(path: "zelda3.ini"), to: folder.appending(path: "zelda3.user.ini"))
        store = SettingsStore(install: GameInstall(folder: folder))
    }

    /// What the game has after it read the file: the bytes of `Config` before its pointers.
    private func read() -> [UInt8] {
        ParseConfigFile(store.install.userIni.path(percentEncoded: false))
        return Array(UnsafeRawBufferPointer(start: Game_Config(), count: MemoryLayout<Config>.offset(of: \.link_graphics)!))
    }

    private var config: Config { Game_Config().pointee }

    /// The game's settings for each value of a setting.
    private func read(_ setting: Setting, _ values: [String]) -> [[UInt8]] {
        values.map { store.set(setting, to: $0); return read() }
    }

    /// Every switch changes something in the game, and no two switches change the same thing.
    @Test func everySwitchReachesTheGame() {
        var changes: [[Int]: String] = [:]
        for setting in SettingsSchema.all {
            guard case .toggle = setting.kind else { continue }
            let values = read(setting, ["0", "1"])
            let bits = (0..<values[0].count * 8).filter { (values[0][$0 / 8] ^ values[1][$0 / 8]) >> UInt8($0 % 8) & 1 == 1 }
            #expect(bits.count == 1, "\(setting.id) changes \(bits.count) bits")
            #expect(changes[bits] == nil, "\(setting.id) is \(changes[bits] ?? "")")
            changes[bits] = setting.id
            store.reset(setting)
        }
        #expect(changes.count > 40)
    }

    /// Each choice of a menu is one of its own in the game.
    @Test func everyChoiceReachesTheGame() {
        for setting in SettingsSchema.all {
            guard case .choice(let choices) = setting.kind else { continue }
            let configs = read(setting, choices.map(\.value))
            #expect(Set(configs).count == choices.count, "\(setting.id): \(choices.map(\.value))")
            store.reset(setting)
        }
    }

    @Test func theAspectRatiosReachTheGame() {
        let ratio = SettingsSchema.find(.general, "ExtendedAspectRatio")!
        // The columns of the picture at each side: (224 lines * the ratio - 256) / 2.
        for (name, side) in [("4:3", 0), ("16:9", 71), ("16:10", 51), ("18:9", 96)] {
            #expect(AspectRatio.ratios.contains(name))
            store.set(ratio, to: name)
            _ = read()
            #expect(Int(config.extended_aspect_ratio) == side, "\(name)")
            #expect(!config.extend_y)
        }
        #expect(AspectRatio.ratios.count == 4)
        // Every mix of the options reads as one, whatever the order in which the player chose them.
        var seen: Set<[UInt8]> = []
        for mix in 0..<8 {
            var value = AspectRatio("16:9")
            (value.extendY, value.unchangedSprites, value.noVisualFixes) = (mix & 1 != 0, mix & 2 != 0, mix & 4 != 0)
            store.set(ratio, to: value.value)
            seen.insert(read())
            #expect(config.extended_aspect_ratio == (value.extendY ? 85 : 71))
        }
        #expect(seen.count == 8)
    }

    @Test func numbersAndTextReachTheGame() {
        func set(_ section: IniSection, _ key: String, _ value: String) { store.set(SettingsSchema.find(section, key)!, to: value) }
        set(.sound, "MSUVolume", "35%")
        set(.sound, "MSUPath", "my music/track-")
        set(.graphics, "WindowScale", "7")
        set(.graphics, "WindowSize", "1280x720")
        set(.graphics, "LinkGraphics", "sprites/A (new) Link.zspr")
        set(.graphics, "Shader", "a shader.glsl")
        set(.general, "Language", "de")
        _ = read()
        #expect(config.msuvolume == 35)
        #expect(String(cString: config.msu_path) == "my music/track-")
        #expect(config.window_scale == 7)
        #expect(config.window_width == 1280 && config.window_height == 720)
        #expect(String(cString: config.link_graphics) == "sprites/A (new) Link.zspr")
        #expect(String(cString: config.shader) == "a shader.glsl")
        #expect(String(cString: config.language) == "de")
        // An empty value is an error for the game, so the file must not have the key.
        for key in ["LinkGraphics", "Shader"] { set(.graphics, key, "") }
        set(.general, "Language", "")
        _ = read()
        #expect(config.link_graphics == nil && config.shader == nil && config.language == nil)
    }

    /// Each place of a key list is a command of its own, in the game's order.
    @Test func everyKeyReachesItsCommand() {
        let keys = (UnicodeScalar("a").value...UnicodeScalar("z").value).map { String(UnicodeScalar($0)!) }
        var commands: Set<Int32> = []
        for setting in SettingsSchema.settings(in: .keyMap) {
            guard case .keys(let labels) = setting.kind else { continue }
            // With Ctrl and Shift, no other command of the file has these keys.
            store.set(setting, to: joinList(labels.indices.map { "Shift+Ctrl+" + keys[$0] }))
            _ = read()
            let mods = SDL_Keymod(KMOD_LSHIFT.rawValue | KMOD_LCTRL.rawValue)
            let found = labels.indices.map { FindCmdForSdlKey(SDL_GetKeyFromName(keys[$0]), mods) }
            #expect(!found.contains(0), "\(setting.id)")
            #expect(found == Array(found[0]..<found[0] + Int32(labels.count)), "\(setting.id)")
            #expect(commands.isDisjoint(with: found), "\(setting.id)")
            commands.formUnion(found)
            store.reset(setting)
        }
    }

    /// The names that the launcher gives to the Mac's keys are SDL2's names.
    @Test func everyKeyNameIsOneOfTheGame() {
        var names: Set<String> = Set(KeyNames.modifiers.values)
        for code in UInt16(0)..<128 { if let name = KeyNames.sdlName(keyCode: code, character: nil) { names.insert(name) } }
        for character in "abcdefghijklmnopqrstuvwxyz0123456789-=[]\\;'`./" { names.insert(KeyNames.sdlName(keyCode: 0xFFFF, character: String(character)) ?? "none for \(character)") }
        #expect(names.count > 80)
        for name in names { #expect(SDL_GetKeyFromName(name) != 0, "\(name)") }
    }

    /// Each controller button of the settings screens is one of the game's, and gets its command.
    @Test func everyControllerButtonReachesItsCommand() {
        let setting = SettingsSchema.find(.gamepadMap, "Controls")!
        let first = Int32(1)  // kKeys_Controls
        for (place, _) in SettingsSchema.snesButtons.enumerated() {
            for (button, choice) in GamepadButtons.all.enumerated() {
                var buttons = [String](repeating: "", count: SettingsSchema.snesButtons.count)
                buttons[place] = choice.value
                store.set(setting, to: joinList(buttons))
                _ = read()
                let index = Self.gameButtons.firstIndex(of: choice.value)
                #expect(index != nil, "\(choice.value)")
                #expect(FindCmdForGamepadButton(Int32(index ?? 0), 0) == first + Int32(place), "\(button) \(choice.value) at \(place)")
            }
        }
    }

    /// The buttons in the order of `kGamepadBtn_A` and the ones after it, by their names in `[GamepadMap]`.
    static let gameButtons = ["A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "Lb", "Rb", "DpadUp", "DpadDown", "DpadLeft", "DpadRight", "L2", "R2"]
}
