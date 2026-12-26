import SwiftUI
import Testing
@testable import LauncherCore
@testable import Zelda3

extension AppTests {
    /// The settings screen of the app. Each test has a game folder of its own and a stand-in for iCloud.
    @MainActor final class SettingsScreenTests {
        /// The scheme gives the app this folder in place of iCloud, for all tests.
        private let cloud: TestCloud
        private let player = Player()
        private let store: SettingsStore
        private var isDone = false

        init() throws {
            cloud = try #require(TestCloud.named, "Run the tests with the scheme Zelda3.")
            try? FileManager.default.removeItem(at: cloud.folder)
            try FileManager.default.createDirectory(at: cloud.folder, withIntermediateDirectories: true)
            store = SettingsStore(install: try player.device("this device"))
            store.apply(.modern)
        }

        private func screen() throws -> Screen { try Screen(SettingsScreen(size: Screen.size) { self.isDone = true }.environment(store)) }

        /// What another device of the player does.
        private func onTheMac(_ work: nonisolated(nonsending) () async throws -> Void) async throws {
            try await PlayersCloud.$current.withValue(self.cloud.cloud, operation: work)
        }

        /// Every value in the file.
        private var saved: [String: String] {
            let saved = SettingsStore(install: store.install)
            return Dictionary(uniqueKeysWithValues: SettingsSchema.all.map { ($0.id, saved.value($0)) })
        }

        @Test func aStyleIsOnePress() async throws {
            let screen = try screen()
            for preset in Preset.allCases.reversed() {
                try await screen.press(preset.title)
                #expect(SettingsStore(install: store.install).currentPreset == preset)
                try await wait("the mark") { screen.elements.filter(\.isSelected).map(\.label).first?.hasPrefix(preset.title + ", ") == true }
                #expect(screen.elements.filter(\.isSelected).count == 1)
            }
            #expect(!screen.elements.contains { $0.label.contains("Custom") })
            store.set(try #require(SettingsSchema.find(.features, "ItemBar")), to: "0")
            try await screen.text("Custom: the settings match no style.")
            #expect(screen.elements.filter(\.isSelected).isEmpty)
            #expect(!isDone)
            try await screen.press("Done")
            #expect(isDone)
        }

        @Test func theScreenSaysWhyTheFileCannotBeWritten() async throws {
            let files = FileManager.default, folder = store.install.folder.path(percentEncoded: false)
            defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
            let screen = try screen()
            try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
            try await screen.press("Classic")
            try await screen.text("permission")
        }

        /// Each row of each page changes its own setting and no other one.
        @Test(arguments: ["Modern", "General", "Graphics", "Sound", "Features"]) func everyRowWritesItsSetting(page: String) async throws {
            let groups = page == "Modern" ? SettingsSchema.modernGroups()
                : SettingsSchema.groups(in: try #require([IniSection.general, .graphics, .sound, .features].first { $0.title == page }))
            let settings = groups.flatMap(\.settings).filter(SettingsSchema.isInApp)
            #expect(!settings.isEmpty)
            let screen = try screen()
            try await screen.open(page)
            for setting in settings {
                let name = setting.key == "ExtendedAspectRatio" ? "Wide picture" : setting.label
                let row = try await screen.row(name)
                let missing = SettingsSchema.missingNeeds(setting, value: store.value)
                #expect(row.isEnabled == missing.isEmpty, "\(name)")
                for need in missing { try await screen.text(need.text) }
                if let help = setting.help, name == setting.label { try await screen.text(help) }
                guard missing.isEmpty else { continue }
                let before = saved
                var expected = before
                switch setting.kind {
                case .toggle(let numericOnly):
                    expected[setting.id] = parseIniBool(store.value(setting), numericOnly: numericOnly) ? "0" : "1"
                    row.press()
                case .choice(let choices):
                    let choice = try #require(choices.first { $0.value != store.value(setting) })
                    expected[setting.id] = choice.value
                    try await screen.choose(choice.label, in: name)
                case .percent:
                    expected[setting.id] = "95%"
                    #if os(tvOS)
                    try await screen.choose("95%", in: name)
                    #else
                    // The row is the stepper's button for less, which takes no press from here.
                    let stepper = try #require(screen.view(UIStepper.self))
                    stepper.value -= stepper.stepValue
                    stepper.sendActions(for: .valueChanged)
                    #endif
                case .aspectRatio:
                    #expect(AspectRatio(store.value(setting)).isWidescreen)
                    row.press()
                    try await wait(name) { self.saved != before }
                    #expect(!AspectRatio(try #require(saved[setting.id])).isWidescreen)
                    expected[setting.id] = saved[setting.id]
                default:
                    Issue.record("\(name) has no control")
                }
                try await wait(name) { self.saved != before }
                let now = saved
                #expect(now == expected, "\(name): \(now.filter { before[$0.key] != $0.value })")
                if case .percent = setting.kind { try await screen.text("95%") }
                store.set(setting, to: try #require(before[setting.id]))
            }
        }

        /// With the Classic style many features miss something that they need.
        @Test func aRowThatCannotWorkIsOffAndSaysWhatItNeeds() async throws {
            store.apply(.classic)
            let screen = try screen()
            try await screen.open("Modern")
            var texts: [String: Int] = [:]
            for setting in SettingsSchema.modernGroups().flatMap(\.settings).filter(SettingsSchema.isInApp) {
                let missing = SettingsSchema.missingNeeds(setting, value: store.value)
                #expect(try await screen.row(setting.label).isEnabled == missing.isEmpty, "\(setting.label)")
                for need in missing { texts[need.text, default: 0] += 1 }
            }
            #expect(!texts.isEmpty)
            for (text, count) in texts {
                #expect(screen.elements.filter { $0.label.contains(text) }.count >= count, "\(text)")
            }
        }

        @Test func aValueThatThePlayerWroteByHandShows() async throws {
            store.set(SettingsSchema.setting(.sound, "AudioFreq"), to: "12345")
            let screen = try screen()
            try await screen.open("Sound")
            try await screen.text("12345")
        }

        #if !os(tvOS)
        /// `ControllerTests` shows what each choice does.
        @Test func theOnScreenControlsHaveTheirChoice() async throws {
            let defaults = UserDefaults.standard, before = defaults.string(forKey: TouchControls.key)
            defer { defaults.set(before, forKey: TouchControls.key) }
            let screen = try screen()
            for choice in ["On", "Off", "Automatic"] {
                try await screen.choose(choice, in: "On-Screen Controls")
                try await wait(choice) { defaults.string(forKey: TouchControls.key) == choice }
            }
        }
        #endif

        @Test func theMusicComesFromICloudWithItsCredit() async throws {
            let mac = try player.device("mac")
            for track in 1...2 { try mac.folder.appending(path: "msu/alttp_msu-\(track).pcm").write("track \(track)") }
            try await onTheMac {
                let (store, music) = (SettingsStore(install: mac), CloudMusic())
                music.turn(true, in: store)
                music.share(true, from: store)
                try await wait("the Mac's tracks in iCloud") { !music.busy && music.isShared }
            }
            let screen = try screen()
            try await screen.text("2 tracks, 14 bytes. Turn this on to download them.")
            let credit = try #require(CloudMusic.credit.firstMatch(of: /\[(.+)\]\(/)).1
            try await screen.text(String(credit))
            try await screen.press("Orchestral Music")
            try await screen.text("2 tracks are on this device.")
            #expect(store.install.folder.appending(path: "msu").names == ["alttp_msu-1.pcm", "alttp_msu-2.pcm"])
            #expect(SettingsStore(install: store.install).musicMode == "true")
            try await screen.press("Orchestral Music")
            #expect(SettingsStore(install: store.install).musicMode == nil)
        }

        @Test func aSpriteOfTheMacIsAChoiceForLink() async throws {
            let mac = try player.device("mac")
            try mac.sprites.appending(path: "Test Link.zspr").write("a sprite")
            try await onTheMac {
                let sprites = CloudSprites()
                sprites.share(true, from: SettingsStore(install: mac))
                try await wait("the Mac's sprites in iCloud") { !sprites.busy }
            }
            try await self.screen().text("Sprites on this device: 1")
            // UIKit asks for a menu's new choices when a finger opens it. A new screen has them.
            let screen = try screen()
            try await screen.choose("Test Link", in: "Link's Look")
            try await wait("the sprite") { SettingsStore(install: self.store.install).spriteNow == "sprites/Test Link.zspr" }
            // The switch is one for all devices.
            try await screen.press("Sync Sprites with iCloud")
            try await wait("the end of the sync") { !self.cloud.folder.appending(path: "zones/Sprites").exists }
            #expect(store.install.sprites.names == ["Test Link.zspr"])
        }

        /// No network, no account: the switches say why they do nothing. With no account the music
        /// still comes, from the web.
        @Test(arguments: [("offline", "CKErrorDomain", "CKErrorDomain"), ("no account", "35 tracks, 553 MB. Turn this on to download them.", "not signed in to iCloud")])
        func withoutICloudTheSwitchesSayWhy(state: String, music: String, sprites: String) async throws {
            try cloud.folder.appending(path: state).write("")
            let screen = try screen()
            for (name, text) in [("Orchestral Music", music), ("Sync Sprites with iCloud", sprites)] {
                try await screen.find("\(name): \(text)") { $0.isRow(name) && $0.label.contains(text) }
            }
        }
    }
}
