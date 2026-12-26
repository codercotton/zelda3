// usage: export-settings <zelda3.ini> <output folder>
//
// Writes the settings list as Kotlin, as C and for RecompLauncher, and the settings files that the styles make from
// zelda3.ini. The code of those platforms must make the same files (SettingsTest.kt, pc_settings.c).
import Foundation
import LauncherCore

/// A string in Kotlin's quotes.
func quoted(_ text: String) -> String {
    "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("$", with: "\\$").replacing("\n", with: "\\n") + "\""
}

func list(_ items: [String]) -> String { "listOf(" + items.joined(separator: ", ") + ")" }

func isOn(_ setting: Setting, _ value: String) -> Bool {
    if case .aspectRatio = setting.kind { return AspectRatio(value).isWidescreen }
    return SettingsSchema.isOn(setting, value)
}

func kotlin(_ kind: SettingKind) -> String {
    switch kind {
    case .toggle(let numericOnly): "Kind.Toggle(\(numericOnly))"
    case .choice(let choices): "Kind.Choice(" + list(choices.map { "\(quoted($0.value)) to \(quoted($0.label))" }) + ")"
    case .percent: "Kind.Percent"
    case .aspectRatio: "Kind.AspectRatio"
    default: "Kind.Other"
    }
}

/// The help of a setting. `motor`: which device can vibrate there without a controller.
func help(_ setting: Setting, motor: String = "") -> String {
    (setting.help ?? "").replacing(/(Needs a controller with vibration motors).*/) { "\($0.1).\(motor)" }
}

@MainActor func kotlinFile() -> String {
    var out = """
        // Made by tools/settings/export.sh from launcher/Sources/LauncherCore. Do not edit it here.
        package com.tenneytech.zelda3

        val allSettings = listOf(

        """
    for s in SettingsSchema.all {
        out += "    Setting(\(quoted(s.section.rawValue)), \(quoted(s.key)), \(quoted(s.label)), \(quoted(s.group)), \(kotlin(s.kind)),\n"
        out += "        \(quoted(help(s, motor: " With no controller connected, the phone itself vibrates.").replacing("⌘", with: "Ctrl+").replacing("this Mac", with: "this computer"))), \(quoted(s.builtInDefault)), \(s.optional)),\n"
    }
    out += ")\n\n/** The themes of the Modern page, each with its keys. */\nval modernThemes = listOf(\n"
    for theme in SettingsSchema.modernThemes { out += "    \(quoted(theme.name)) to \(list(theme.keys.map(quoted))),\n" }
    out += ")\n\n/** What a feature needs to work: the setting, and what the page says when it is off. */\nval featureNeeds = mapOf(\n"
    for (key, needs) in SettingsSchema.needs.sorted(by: { $0.key < $1.key }) {
        out += "    \(quoted(key)) to \(list(needs.map { "\(quoted("\($0.section.rawValue).\($0.key)")) to \(quoted($0.text.replacing("choose an aspect ratio such as 16:9", with: "turn on Wide picture")))" })),\n"
    }
    out += ")\n\n/** The settings that a style sets. */\nval managedSettings = \(list(Preset.managed.map { quoted($0.id) }))\n\nval presets = listOf(\n"
    for preset in Preset.allCases {
        let on = preset.values(current: \.builtInDefault).filter { isOn($0.setting, $0.value) }.map { quoted($0.setting.id) }
        out += "    Preset(\(quoted(preset.title)), \(quoted(preset.summary)),\n        \(list(on))),\n"
    }
    let buttons = GamepadButtons.all.map { "\(quoted($0.value)) to \(quoted($0.label))" }
    return out + """
        )

        val snesButtons = \(list(SettingsSchema.snesButtons.map(quoted)))
        val padButtons = \(list(buttons))
        val musicCredit = \(quoted(CloudMusic.credit))

        """
}

/// The same list for Windows and Linux (pc/settings.c).
@MainActor func cFile() -> String {
    func c(_ text: String) -> String {
        let text = text.replacing("⌘", with: "Ctrl+").replacing("this Mac", with: "this computer").replacing("×", with: "x")
        precondition(text.allSatisfy(\.isASCII), "The game's font has no such letter: \(text)")
        return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("\n", with: "\\n") + "\""
    }
    func strings(_ items: [String]) -> String { "(const char *const[]){ " + (items.map(c) + ["NULL"]).joined(separator: ", ") + " }" }
    func kind(_ kind: SettingKind) -> (String, String) {
        switch kind {
        case .toggle(let numericOnly): (numericOnly ? "kSetting_NumericToggle" : "kSetting_Toggle", "NULL")
        // The value and the label of each choice, one after the other.
        case .choice(let choices): ("kSetting_Choice", strings(choices.flatMap { [$0.value, $0.label] }))
        case .percent: ("kSetting_Percent", "NULL")
        case .integer(let range, let unit): ("kSetting_Integer", strings(["\(range.lowerBound)", "\(range.upperBound)", unit]))
        case .aspectRatio: ("kSetting_Aspect", "NULL")
        case .keys(let labels): ("kSetting_Keys", strings(labels))
        case .gamepad(let labels): ("kSetting_Buttons", strings(labels))
        case .windowSize, .file, .text: ("kSetting_Text", "NULL")
        }
    }
    let managed = Set(Preset.managed.map(\.id))
    let on = Preset.allCases.map { preset in
        Set(preset.values(current: \.builtInDefault).filter { isOn($0.setting, $0.value) }.map(\.setting.id))
    }
    var out = """
        // Made by tools/settings/export.sh from launcher/Sources/LauncherCore. Do not edit it here.
        const Setting kSettings[] = {

        """
    for s in SettingsSchema.all {
        let styles = on.indices.filter { on[$0].contains(s.id) }.reduce(managed.contains(s.id) ? 0x80 : 0) { $0 | 1 << $1 }
        let (kind, list) = kind(s.kind)
        // The zoom keys have Ctrl where a Mac has Cmd: kDefaultKbdControls in src/config.c.
        let builtIn = s.builtInDefault.replacing("Cmd+", with: "Ctrl+")
        out += "  { \(c(s.section.rawValue)), \(c(s.key)), \(c(s.label)), \(c(s.group)), \(c(builtIn)), \(kind), \(s.optional), \(styles),\n"
        out += "    \(list),\n    \(c(help(s))) },\n"
    }
    out += "};\nconst int kSettingsCount = \(SettingsSchema.all.count);\n\n// The themes of the Modern page, each with its keys.\nconst SettingTheme kSettingThemes[] = {\n"
    for theme in SettingsSchema.modernThemes { out += "  { \(c(theme.name)), \(strings(theme.keys)) },\n" }
    out += "  { NULL }\n};\n\n// What a feature needs to work: the setting, and what the page says when it is off.\nconst SettingNeed kSettingNeeds[] = {\n"
    for (key, needs) in SettingsSchema.needs.sorted(by: { $0.key < $1.key }) {
        for need in needs { out += "  { \(c(key)), \(c(need.section.rawValue)), \(c(need.key)), \(c(need.text)) },\n" }
    }
    out += "  { NULL }\n};\n\nconst SettingStyle kSettingStyles[] = {\n"
    for preset in Preset.allCases { out += "  { \(c(preset.title)), \(c(preset.summary)) },\n" }
    out += "  { NULL }\n};\n\n// The controller buttons: the game's name and the label.\nconst char *const kPadButtons[] = {\n"
    for button in GamepadButtons.all { out += "  \(c(button.value)), \(c(button.label)),\n" }
    return out + "  NULL\n};\n\nconst char kMusicCredit[] = \(c(CloudMusic.credit));\n"
}

/// recomplauncher.json: how RecompLauncher sets up, starts and configures the game (docs/recomplauncher.md).
@MainActor func recompFile() throws -> String {
    func key(_ setting: Setting) -> String { "\(setting.section.rawValue)/\(setting.key)" }
    func text(_ text: String) -> String { text.replacing("⌘", with: "Ctrl+").replacing("this Mac", with: "this computer") }
    /// The values of a setting, as every launcher here writes them. Nil for one that has no list: a
    /// file, a key. Those are in the game's own settings.
    func choices(_ kind: SettingKind) -> [Choice]? {
        switch kind {
        case .toggle: [Choice("1", "On"), Choice("0", "Off")]
        case .choice(let choices): choices
        case .percent: stride(from: 100, through: 0, by: -10).map { Choice("\($0)%", "\($0)%") }
        case .aspectRatio: ["4:3", "16:9", "16:10", "18:9"].map { Choice($0, $0) }
        default: nil
        }
    }
    let basic: Set = ["General.ExtendedAspectRatio", "Graphics.Fullscreen", "Sound.EnableAudio"]
    let themes = SettingsSchema.modernThemes.flatMap { theme in theme.keys.map { ($0, theme.name) } }
    let themeOf = Dictionary(uniqueKeysWithValues: themes)
    let order = SettingsSchema.all.filter { basic.contains($0.id) } + themes.map { SettingsSchema.setting(.features, $0.0) }
        + SettingsSchema.all.filter { !basic.contains($0.id) && $0.group != "Modern" }
    var settings: [[String: Any]] = [[
        "id": "Style", "label": "Style", "help": Preset.allCases.map { "\($0.title): \($0.summary)" }.joined(separator: " "),
        "choices": Preset.allCases.map { preset in
            ["label": preset.title, "set": Dictionary(uniqueKeysWithValues: preset.values(current: \.builtInDefault).map { (key($0.setting), $0.value) })] as [String: Any]
        },
        "defaults": [String: String](),
    ]]
    // The music needs its files, which the game's own settings get.
    for s in order where s.group != "MSU-1 music" {
        guard let values = choices(s.kind) else { continue }
        let builtIn = if case .toggle = s.kind { SettingsSchema.isOn(s, s.builtInDefault) ? "1" : "0" } else { s.builtInDefault }
        var row: [String: Any] = ["id": s.id, "label": s.label, "defaults": [key(s): builtIn],
                                  "choices": values.map { ["label": $0.label, "set": [key(s): $0.value]] as [String: Any] }]
        if let help = s.help { row["help"] = text(help) }
        if !basic.contains(s.id) { row["group"] = themeOf[s.key] ?? s.group; row["advanced"] = true }
        // A need that one value names. The help says the other one, a wide picture.
        let needs = (SettingsSchema.needs[s.key] ?? []).filter { $0.key != "ExtendedAspectRatio" }
        if !needs.isEmpty { row["when"] = Dictionary(uniqueKeysWithValues: needs.map { ("\($0.section.rawValue)/\($0.key)", "1") }) }
        settings.append(row)
    }
    let programs = ["zelda3.exe", "zelda3", "Zelda3 Launcher.app"]
    let file: [String: Any] = [
        "$schema": "https://recomplauncher.com/schema/recomplauncher.json", "format": 1, "name": "Zelda3", "repo": "codercotton/zelda3",
        "inputs": [["id": "game", "label": "Your own ROM of \(RomCheck.title), a .sfc or .smc file",
                    "formats": [["type": "file", "extensions": ["sfc", "smc"]] as [String: Any]],
                    "dumps": [["name": "USA", "size": 1048576, "crc32": "777aac2f"] as [String: Any]]] as [String: Any]],
        "prepare": ["program": programs, "args": ["--prepare", "{input:game}"], "label": "The game's graphics and sound, from your ROM",
                    "done": ["{data}/zelda3_assets.dat"], "keeps_copy": true] as [String: Any],
        "start": ["program": programs, "opens": "game"] as [String: Any],
        "config": [["format": "ini", "file": [["path": "{data}/zelda3.user.ini"]]] as [String: Any]],
        "settings": settings,
        "saves": ["{data}/saves"],
        "folders": ["game": [["path": "{data}"]]],
        "actions": [["id": "files", "label": "Open Game Files", "help": "Your saves, your settings and the looks for Link.", "open": "game"]],
        "system": ["windows": ["version": "10"], "linux": ["glibc": "2.35"], "macos": ["version": "15"]],
    ]
    return String(decoding: try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) + "\n"
}

let template = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let folder = URL(filePath: CommandLine.arguments[2], directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func write(_ text: String, _ name: String) throws {
    try text.write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
}

/// Applies values as `SettingsStore` does.
func applied(_ values: ((Setting) -> String) -> [(setting: Setting, value: String)], to text: String) -> String {
    var document = IniDocument(text: text)
    let new = values { document.value(section: $0.section.rawValue, key: $0.key) ?? $0.builtInDefault }
    for (setting, value) in new { document.setValue(value, section: setting.section.rawValue, key: setting.key) }
    return document.text
}

try write(kotlinFile(), "SettingsData.kt")
try write(cFile(), "settings_data.h")
try write(recompFile(), "recomplauncher.json")
let first = applied({ Preset.firstLaunchValues(current: $0) }, to: template)
try write(first, "first-launch.ini")
try write(applied({ Preset.classicWidescreen.values(current: $0) }, to: first), "classic-widescreen.ini")
try write(applied({ Preset.classic.values(current: $0) }, to: first), "classic.ini")
