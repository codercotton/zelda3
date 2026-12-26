import AppKit
import SwiftUI
import Testing
@testable import LauncherCore
@testable import Zelda3Launcher

/// One at a time: a test that waits reads its whole screen again and again on the main thread.
@MainActor @Suite("Screens", .serialized, .iCloud)
struct ScreenTests {
    private let player = Player.current!
    private let model: AppModel
    private let store: SettingsStore

    init() throws {
        model = try player.launcher(try player.game(), ["--snapshot", "nowhere"])
        store = try #require(model.store)
        model.sheet = nil
    }

    private func screen(_ view: some View) -> Screen { Screen(view.environment(store).environment(model)) }

    /// What the game will read: the file on the disk, not the store's memory.
    private func saved(_ setting: Setting) -> String { SettingsStore(install: store.install).value(setting) }
    private var savedValues: [String] { SettingsSchema.all.map(SettingsStore(install: store.install).value) }

    // MARK: The Settings sheet

    @Test(arguments: Preset.allCases) func aStyleWritesItsSettings(_ preset: Preset) throws {
        store.set(SettingsSchema.setting(.features, "Jump"), to: "1")
        let sheet = screen(BasicSettingsView())
        try sheet.button(preset.title + ", ").press()
        #expect(SettingsStore(install: store.install).currentPreset == preset)
    }

    @Test func theSheetsButtonsOpenTheirPanesAndDoneClosesIt() async throws {
        let sheet = screen(BasicSettingsView())
        for (button, pane) in [("Keyboard…", AdvancedPane.settings(.keyMap)), ("Gamepad…", .settings(.gamepadMap)), ("Advanced…", .modern)] {
            model.sheet = .settings
            try sheet.button(button).press()
            #expect(model.advancedPane == pane)
            #expect(model.sheet == nil)
        }
        model.sheet = .settings
        try sheet.button("Done").press()
        #expect(model.sheet == nil)
        #expect(!sheet.says("Changes apply the next time you play."))
    }

    @Test func theMusicSwitchTurnsTheTracksOnWithTheirCredit() async throws {
        for index in 1...3 { try store.install.folder.appending(path: "msu/alttp_msu-\(index).pcm").write("track") }
        let sheet = screen(BasicSettingsView())
        #expect(try sheet.switch("Orchestral music").value == "0")
        #expect(try !sheet.switch("Share with iPad and Apple TV").isEnabled)
        try sheet.switch("Orchestral music").press()
        try await wait("the music") { store.musicMode != nil }
        #expect(SettingsStore(install: store.install).musicMode != nil)
        try await wait("the share switch") { sheet.find("AXCheckBox", row: "Share with iPad and Apple TV")?.isEnabled == true }
        let link = try #require(sheet.elements.first { $0.role == "AXLink" })
        #expect(CloudMusic.credit.contains("[\(link.name)]("))
        try sheet.switch("Orchestral music").press()
        try await wait("no music") { SettingsStore(install: store.install).musicMode == nil }
    }

    /// The window belongs to the system, so this test cannot choose a file in it.
    @Test func theZipButtonOpensAWindowForZipsAndGoesAwayWithTheTracks() async throws {
        let sheet = screen(BasicSettingsView())
        var button: Screen.Element? { sheet.find("AXButton", "Choose a Zip…") }
        var panel: NSOpenPanel? { NSApp.windows.lazy.compactMap { $0 as? NSOpenPanel }.first(where: \.isVisible) }
        try await wait("the button") { button != nil }
        button?.press()
        try await wait("the file window") { panel != nil }
        #expect(panel?.allowedContentTypes == [.zip] && panel?.allowsMultipleSelection == false)
        panel?.cancel(nil)
        try await wait("the file window to close") { panel == nil }
        #expect(button != nil && store.musicMode == nil && store.musicFiles.all.isEmpty)

        let pack = player.scratch.url.appending(path: "Pack"), zip = player.scratch.url.appending(path: "Pack.zip")
        for track in 1...2 { try pack.appending(path: "alttp_msu-\(track).pcm").write("track \(track)") }
        try pack.zip(to: zip)
        CloudMusic.shared.use(zip, in: store)
        try await wait("the tracks") { sheet.says("2 tracks are on this device.") }
        #expect(button == nil)
        #expect(try sheet.switch("Orchestral music").value == "1")
        #expect(SettingsStore(install: store.install).musicMode == "true")
    }

    // MARK: Every setting

    /// Where the settings of a section show: the Modern pane has the rest of Features.
    private func panes(_ section: IniSection) -> [Screen] {
        [screen(SettingsPane(section: section))] + (section == .features ? [screen(ModernPane())] : [])
    }

    /// Each setting of the file has its row, with the value that the file has.
    @Test(arguments: IniSection.allCases) func everySettingHasARow(_ section: IniSection) throws {
        let texts = Set(panes(section).flatMap(\.texts))
        for setting in SettingsSchema.settings(in: section) where setting.label != setting.group {
            #expect(texts.contains(setting.label), "\(setting.id)")
        }
    }

    /// Each switch writes its own key, and nothing else changes.
    @Test(arguments: [IniSection.general, .graphics, .sound, .features]) func everySwitchWritesItsSetting(_ section: IniSection) throws {
        store.apply(.modern)
        let panes = panes(section)
        for setting in SettingsSchema.settings(in: section) {
            guard case .toggle(let numericOnly) = setting.kind, SettingsSchema.missingNeeds(setting, value: store.value).isEmpty else { continue }
            let before = savedValues
            let toggle = try panes[setting.group == "Modern" ? 1 : 0].switch(setting.label)
            let isOn = parseIniBool(saved(setting), numericOnly: numericOnly)
            #expect(toggle.value == (isOn ? "1" : "0"), "\(setting.id)")
            toggle.press()
            #expect(parseIniBool(saved(setting), numericOnly: numericOnly) == !isOn, "\(setting.id)")
            toggle.press()
            #expect(savedValues == before, "\(setting.id)")
        }
    }

    @Test(arguments: [IniSection.graphics, .sound, .features]) func everyChoiceShowsTheFilesValue(_ section: IniSection) throws {
        store.apply(.modern)
        let panes = panes(section)
        for setting in SettingsSchema.settings(in: section) {
            guard case .choice(let choices) = setting.kind else { continue }
            let menu = try panes[setting.group == "Modern" ? 1 : 0].get("AXPopUpButton", row: setting.label)
            let value = saved(setting)
            #expect(menu.value == choices.first { $0.value == value }?.label, "\(setting.id) = \(value)")
        }
    }

    @Test func aValueThatSomebodyWroteByHandStays() throws {
        let freq = SettingsSchema.setting(.sound, "AudioFreq")
        store.set(freq, to: "12345")
        #expect(try screen(SettingsPane(section: .sound)).get("AXPopUpButton", row: freq.label).value == "12345 (custom)")
    }

    @Test func theAspectRatioWritesItsOptions() async throws {
        let ratio = SettingsSchema.setting(.general, "ExtendedAspectRatio")
        store.set(ratio, to: "16:9")
        let pane = screen(SettingsPane(section: .general))
        try pane.switch("Show 240 lines instead of 224").press()
        #expect(AspectRatio(saved(ratio)).extendY && AspectRatio(saved(ratio)).ratio == "16:9")
        try pane.switch("Keep the original sprite behavior").press()
        #expect(AspectRatio(saved(ratio)).unchangedSprites)
        try pane.get("AXRadioButton", "4:3 (original)").press()
        #expect(AspectRatio(saved(ratio)).ratio == "4:3")
        try await wait("no wide options") { pane.find("AXCheckBox", row: "Skip widescreen graphics fixes")?.isEnabled == false }
    }

    @Test func theWindowSizeAndScaleWriteTheirValues() async throws {
        let (size, scale) = (SettingsSchema.setting(.graphics, "WindowSize"), SettingsSchema.setting(.graphics, "WindowScale"))
        let pane = screen(SettingsPane(section: .graphics))
        #expect(!pane.says("Width × height"))
        try pane.get("AXRadioButton", "Custom").press()
        #expect(saved(size) == "1024x896")
        try await wait("the fields") { pane.says("Width × height") }
        try pane.get("AXRadioButton", "Auto").press()
        #expect(saved(size) == "Auto")
        let before = try #require(Int(saved(scale)))
        try pane.get("AXIncrementor", row: scale.label).perform("Increment")
        #expect(saved(scale) == "\(before + 1)")
    }

    @Test func theMusicVolumeWritesPercent() throws {
        let volume = SettingsSchema.setting(.sound, "MSUVolume")
        store.set(volume, to: "50%")
        try screen(SettingsPane(section: .sound)).get("AXSlider", row: volume.label).perform("Increment")
        #expect(saved(volume) == "55%")
    }

    // MARK: Reset

    @Test func aChangedSettingHasAResetAndSoHasItsPane() async throws {
        let pane = screen(SettingsPane(section: .graphics))
        #expect(try !pane.button("Reset Graphics to Defaults").isEnabled)
        let (dim, mode7) = (SettingsSchema.setting(.graphics, "DimFlashes"), SettingsSchema.setting(.graphics, "EnhancedMode7"))
        let defaults = (saved(dim), saved(mode7))
        try pane.switch(dim.label).press()
        try pane.switch(mode7.label).press()
        try await wait("the reset") { pane.find("AXButton", "Reset Graphics to Defaults")?.isEnabled == true }
        // The first reset button after the row's name is the row's own.
        try pane.get("AXButton", row: dim.label).press()
        #expect(saved(dim) == defaults.0)
        #expect(saved(mode7) != defaults.1)
        try pane.button("Reset Graphics to Defaults").press()
        #expect(saved(mode7) == defaults.1)
    }

    // MARK: Keys and buttons

    @Test func aKeyIsRecordedAndRemoved() async throws {
        let setting = SettingsSchema.setting(.keyMap, "Fullscreen")
        let pane = screen(SettingsPane(section: .keyMap))
        try pane.get("AXButton", row: setting.label).press()
        try await wait("the prompt") { pane.find("AXButton", "Press a key…") != nil }
        NSApplication.shared.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0, context: nil,
                                         characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38)!)
        #expect(saved(setting) == "Ctrl+j")
        let key = KeyNames.display("Ctrl+j")
        try await wait("the key") { pane.find("AXButton", key) != nil }
        // The next button removes the key.
        try #require(pane.elements.drop { $0.name != key }.dropFirst().first { $0.role == "AXButton" }).press()
        #expect(saved(setting) == "")
    }

    @Test func aSlotsKeyGoesToItsOwnPlace() async throws {
        let save = SettingsSchema.setting(.keyMap, "Save")
        let before = splitList(saved(save), count: 10)
        let pane = screen(SettingsPane(section: .keyMap))
        // The table's row: load, save, replay, each with a remove button.
        let buttons = pane.elements.drop { $0.name != "Slot 2" && $0.name != "2" }.filter { $0.role == "AXButton" }
        try #require(buttons.count > 2, "\(pane.texts)")
        buttons[buttons.startIndex + 2].press()
        NSApplication.shared.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                         characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38)!)
        #expect(splitList(saved(save), count: 10).enumerated().filter { $1 != before[$0] }.map { "\($0) \($1)" } == ["1 j"])
    }

    // MARK: The Modern pane

    @Test func aFeatureThatNeedsAnotherSaysSoAndIsOff() async throws {
        store.apply(.modern)
        let pane = screen(ModernPane())
        let toggle = SettingsSchema.setting(.features, "JumpAttack")
        #expect(try pane.switch(toggle.label).isEnabled)
        store.set(SettingsSchema.setting(.features, "Jump"), to: "0")
        let need = try #require(SettingsSchema.missingNeeds(toggle, value: store.value).first)
        try await wait("the note") { pane.says(need.text) }
        #expect(try !pane.switch(toggle.label).isEnabled)
    }

    @Test func theCompanionPageShowsOnlyWithItsPort() async throws {
        let api = SettingsSchema.setting(.features, "CompanionApi")
        let pane = screen(ModernPane())
        #expect(!pane.elements.contains { $0.name == "Open Live Page" })
        guard case .choice(let choices) = api.kind, let port = choices.last?.value else { Issue.record("no ports"); return }
        store.set(api, to: port)
        try await wait("the page") { pane.texts.contains("http://127.0.0.1:\(port)/") }
        #expect(try !pane.button("Open Live Page").isEnabled)
    }

    // MARK: The Advanced window

    @Test(arguments: [(AdvancedPane.settings(.sound), "Sample rate"), (.modern, "Optional features of this version."), (.game, "Game folder")])
    func theAdvancedWindowShowsItsPane(_ pane: AdvancedPane, _ text: String) async throws {
        model.advancedPane = pane
        let window = screen(AdvancedView())
        try await wait("the pane") { window.says(text) }
    }

    @Test func theGamePaneTellsTheFilesTheOutputAndWhatIsWrong() async throws {
        let pane = screen(GameStatusView())
        #expect(pane.says("zelda3_assets.dat, extracted "))
        #expect(pane.says("Built "))
        #expect(pane.says("Not in the folder. Only needed to extract the assets."))
        #expect(pane.says("Using the defaults in zelda3.ini. Your first change creates zelda3.user.ini."))
        #expect(pane.says("None yet. Shift+F1 to F10 saves a state while you play."))
        #expect(pane.says("Your saves sync when you start and quit the game."))

        store.set(SettingsSchema.setting(.features, "Jump"), to: "1")
        try await wait("the change") { pane.says("zelda3.user.ini, 1 setting changed from the defaults.") }

        try store.install.binary.write("#!/bin/sh\necho hello; exit 3\n")
        try store.install.saves.appending(path: "save1.sav").write("state")
        model.play()
        try await wait("the end") { pane.says("· zelda3 exited with code 3.") }
        try await wait("the output") { pane.says("hello") }
        #expect(pane.says("1 in the saves folder"))
        #expect(pane.says("Saves synced at "))
        try pane.button("Clear").press()
        try await wait("no output") { pane.says("Output from the game and from builds shows here.") }

        let folder = store.install.folder.path(percentEncoded: false)
        try FileManager.default.removeItem(at: store.install.userIni)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        store.set(SettingsSchema.setting(.features, "ItemBar"), to: "1")
        let error = try #require(store.lastError)
        try await wait("the error") { pane.says(error) }
    }

    // MARK: The launcher window

    @Test func theLauncherTellsTheStateAndItsButtonFits() async throws {
        let window = screen(LauncherView())
        #expect(window.elements.contains { $0.name == "A Link to the Past, Definitive Version" })
        #expect(window.says("Ready to play"))
        #expect(window.says("Widescreen 16:9 · Windowed · Autosave off") || window.says("Original 4:3 · Windowed · Autosave off"))
        store.apply(.modern)
        store.set(SettingsSchema.setting(.graphics, "Fullscreen"), to: "1")
        try await wait("the summary") { window.says(" · Full screen · Autosave on") }

        try store.install.binary.write("#!/bin/sh\ntrap 'exit 3' TERM\necho ready\nwhile kill -0 $PPID; do sleep 0.02; done\n")
        try window.button("Play").press()
        try await wait("the game") { window.says("Playing") && window.says("The game runs in its own window.") }
        try await wait("the game to know the signal") { model.runner.output.contains("ready") }
        try window.button("Stop").press()
        try await wait("the result") { window.says("zelda3 exited with code 3.") }
        try window.get("AXLink", "Details").press()
        #expect(model.advancedPane == .game)

        model.runner.clearOutput()
        try FileManager.default.removeItem(at: store.install.assets)
        model.becameActive()
        try await wait("the setup's button") { window.says("Setup needed") && window.find("AXButton", "Set Up") != nil }
        #expect(window.says("Choose your ROM to set up the game."))
    }

    // MARK: The setup sheet

    @Test func theSetupSheetGuidesFromAWrongRomToTheEnd() async throws {
        let install = try player.device("new")
        try install.folder.appending(path: "Makefile").write("all:\n\t@echo a mistake; exit 1\n")
        let setup = GameSetup(install: install)
        let sheet = screen(SetupView(setup: setup))
        #expect(sheet.says("No ROM chosen yet"))
        #expect(sheet.says("Choose \(RomCheck.title) as an .sfc or .smc file."))
        #expect(try !sheet.button("Set Up").isEnabled)

        let wrong = player.scratch.url.appending(path: "wrong.sfc")
        try wrong.write("hello")
        setup.select(wrong)
        try await wait("the warning") { sheet.says("This is not the US version, so zelda3 cannot use it. Its SHA-1 is AAF4C61DDCC5E8A2DABEDE0F3B482CD9AEA9434D") }
        #expect(try !sheet.button("Set Up").isEnabled)
        setup.select(player.scratch.url.appending(path: "none.sfc"))
        try await wait("the other warning") { sheet.says("This file cannot be read.") }

        model.sheet = .setup
        try sheet.button("Not Now").press()
        #expect(model.sheet == nil)

        let rom = repoFolder.appending(path: "zelda3.sfc")
        guard rom.exists else { return }
        setup.select(rom)
        try await wait("the ROM") { sheet.says("US version, verified.") }
        #expect(try sheet.button("Set Up").isEnabled)
        #expect(await setup.run(runner: model.runner, store: SettingsStore(install: install)) == false)
        try await wait("the failure") { sheet.says("The build did not finish. The details are below.") }
        #expect(try sheet.button("Try Again").isEnabled)
        try await wait("the details") { sheet.says("a mistake") }
    }
}
