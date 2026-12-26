import Foundation
import Synchronization
import Testing
import XCUIAutomation
@testable import LauncherCore

/// Each test ends its own app. When the next test ends it, the framework can lose the app that starts
/// after it: it calls that app "not running".
struct EndsItsApp: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: () async throws -> Void) async throws {
        let result: Result<Void, any Error>
        do { result = .success(try await function()) } catch { result = .failure(error) }
        await XCUIApplication().terminate()
        try result.get()
    }
}

extension Trait where Self == EndsItsApp {
    static var endsItsApp: Self { Self() }
}

/// The app on the simulator, as a player with other devices sees it. The app has a stand-in for
/// iCloud (`ZELDA3_TEST_CLOUD`), so it never reaches a real one. The test reads and writes the
/// app's files itself, and the running game tells where Link is through its companion API.
@MainActor final class Game {
    static let bundle = "com.tenneytech.zelda3"
    let app = XCUIApplication()
    let player = Player()
    /// The simulators share the Mac's network, so each has a port of its own.
    private let port = 48300 + (ProcessInfo.processInfo.environment["SIMULATOR_UDID"] ?? "").utf8.reduce(0) { ($0 * 31 + Int($1)) % 1000 }

    /// The app with an empty folder.
    init() throws {
        app.terminate()
        #if !os(tvOS)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCUIDevice.shared.hinge?.angle = 0
        #endif
        try empty()
        app.launchEnvironment["ZELDA3_TEST_CLOUD"] = player.cloud.folder.path(percentEncoded: false)
        try FileManager.default.createDirectory(at: player.cloud.folder, withIntermediateDirectories: true)
        app.launchArguments = ["-touchControls", "On", "-zelda3.user.ini", ""]
    }

    /// Removes all that the app has in the game's folder.
    func empty() throws {
        for name in try folder.names where !name.hasPrefix("com.apple") && name != "Snapshots" {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// The app after its setup, with a save in the overworld, and with the companion API on.
    convenience init(save: String) throws {
        try self.init()
        try copy(data, to: folder.appending(path: data.lastPathComponent))
        try copy(repoFolder.appending(path: "zelda3.ini"), to: folder.appending(path: "zelda3.ini"))
        try install.writeFirstSettings()
        try listen()
        try copy(Self.save(save), to: install.saves.appending(path: "save0.sav"), .now - 3600)
    }

    /// The game's data, which the build of the game made from the ROM.
    var data: URL { get throws { try local("zelda3_assets.dat") } }
    var rom: URL { get throws { try local("zelda3.sfc") } }

    private func local(_ name: String) throws -> URL {
        let file = repoFolder.appending(path: name)
        try #require(file.exists, "These tests need \(name) in \(repoFolder.path()). Git ignores it.")
        return file
    }

    static func save(_ chapter: String) throws -> URL {
        let folder = repoFolder.appending(path: "saves/ref")
        return folder.appending(path: try #require(folder.names.first { $0.hasPrefix(chapter + " -") }))
    }

    /// The app's folder for the game. The system gives the app's container a new path at a start
    /// of the app, so look for it each time.
    var folder: URL {
        get throws {
            #if os(tvOS)
            let name = "Library/Caches"
            #else
            let name = "Documents"
            #endif
            return try container(Self.bundle, in: "Data/Application").appending(path: name, directoryHint: .isDirectory)
        }
    }

    /// A folder of the simulator that the system made for an app or a group of apps.
    func container(_ id: String, in kind: String) throws -> URL {
        let all = URL.homeDirectory.appending(path: "../../../\(kind)").standardizedFileURL
        return try #require(try FileManager.default.contentsOfDirectory(at: all, includingPropertiesForKeys: nil).first {
            NSDictionary(contentsOf: $0.appending(path: ".com.apple.mobile_container_manager.metadata.plist"))?["MCMMetadataIdentifier"] as? String == id
        }, "no container \(id)")
    }

    var install: GameInstall { get throws { GameInstall(folder: try folder) } }

    func copy(_ file: URL, to place: URL, _ date: Date = .now) throws {
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: place)
        try FileManager.default.copyItem(at: file, to: place)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: place.path(percentEncoded: false))
    }

    /// Turns the companion API on.
    private func listen() throws {
        SettingsStore(install: try install).set(try #require(SettingsSchema.find(.features, "CompanionApi")), to: "\(port)")
    }

    var style: Preset? { get throws { SettingsStore(install: try install).currentPreset } }

    // MARK: The running game

    struct State: Decodable, Equatable {
        struct Link: Decodable, Equatable { let x, y: Int }
        /// How far the story is.
        struct Progress: Decodable, Equatable { let stage: Int }
        let in_game: Bool, module: Int, area: Int, link: Link, progress: Progress
    }

    /// Nil while no game runs.
    var state: State? {
        // The game answers from its loop, which stands still under the settings screen. The test's
        // runner crashes when a test blocks for some seconds, so the wait is short.
        let request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/state")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 0.5)
        let done = DispatchSemaphore(value: 0)
        let answer = Mutex<Data?>(nil)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            answer.withLock { $0 = data }
            done.signal()
        }.resume()
        done.wait()
        return answer.withLock { $0 }.flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    /// The state when the game runs and Link stands in the world.
    @discardableResult func playing(_ limit: Double = 15) throws -> State {
        try wait("the game", limit) { state?.in_game == true && state?.module == 9 }
        return try #require(state)
    }

    /// The app's process. A new one is a new start of the app.
    func process() throws -> String {
        var id: String?
        try wait("the app's process") {
            id = app.debugDescription.firstMatch(of: /pid: (\d+)/).map { String($0.1) }
            return id != nil
        }
        return try #require(id)
    }

    func wait(_ what: String, _ limit: Double = 10, until isTrue: () throws -> Bool) throws {
        let end = Date.now + limit
        repeat {
            if try isTrue() { return }
            Thread.sleep(forTimeInterval: 0.05)
        } while .now < end
        Attachment.record(XCUIScreen.main.screenshot().pngRepresentation, named: "\(what).png")
        try #require(Bool(false), "waited \(limit) s for \(what). The game: \(String(describing: state)). The app: \(app.debugDescription)")
    }

    /// Leaves the app. An iPhone Duo whose hinge moved takes no press of the Home button.
    func home() {
        #if os(tvOS)
        XCUIRemote.shared.press(.home)
        #else
        XCUIApplication(bundleIdentifier: "com.apple.springboard").activate()
        #endif
    }

    /// Runs what another device of the player does, with the same iCloud.
    func other<Result>(_ work: () async throws -> Result) async rethrows -> Result {
        try await PlayersCloud.$current.withValue(player.cloud.cloud, operation: work)
    }

    /// The save as another device has it in iCloud: in CloudKit, and in iCloud Drive for all but the Apple TV.
    func saveInICloud() throws -> Data {
        #if os(tvOS)
        try Data(contentsOf: player.cloud.folder.appending(path: "zones/Saves/save0.sav/file"))
        #else
        try Data(contentsOf: player.cloud.folder.appending(path: "drive/saves/save0.sav"))
        #endif
    }

    // MARK: The app's own screens

    /// A button by its name. A row's label also has its help.
    func button(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ", ")).firstMatch
    }

    /// Presses a button that is on the screen, with a finger or with the remote.
    func press(_ name: String, _ seconds: Double = 0) throws {
        #if os(tvOS)
        for way in [XCUIRemote.Button.down, .up] {
            for _ in 0..<8 {
                let label = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch.label
                if label == name || label.hasPrefix(name + ", ") { return XCUIRemote.shared.press(.select) }
                XCUIRemote.shared.press(way)
            }
        }
        try #require(Bool(false), "the focus did not reach \(name)")
        #else
        let button = button(name)
        // The runner crashes at a tap on a button that is not there.
        try wait(name) { button.exists && button.isHittable }
        if seconds > 0 { button.press(forDuration: seconds) } else { button.tap() }
        #endif
    }

    /// Waits until the screen has the text, alone or in a longer one.
    func waitForText(_ text: String, _ limit: Double = 10) throws {
        try wait("the text \"\(text)\"", limit) { says(text) }
    }

    func says(_ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
    }

    /// Opens the settings screen in the device's own way.
    func openSettings() throws {
        #if os(tvOS)
        // The app takes the press only while the game runs.
        try wait("the settings", 20) {
            XCUIRemote.shared.press(.playPause)
            return app.buttons["Done"].waitForExistence(timeout: 2)
        }
        #else
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        try press("Settings")
        try wait("the settings") { app.buttons["Done"].exists }
        #endif
    }

    func closeSettings() throws {
        #if os(tvOS)
        XCUIRemote.shared.press(.menu)
        #else
        try press("Done")
        #endif
        try wait("the settings to close") { !app.buttons["Done"].exists }
    }
}
