import Foundation
import Testing
@testable import LauncherCore

/// The repository: the first folder above this file with the shipped settings. Three test targets
/// have this file.
let repoFolder = sequence(first: URL(filePath: #filePath)) { $0.deletingLastPathComponent() }
    .first { $0.pathComponents.count == 1 || $0.appending(path: "zelda3.ini").exists }!

/// A folder that goes with the test.
final class Scratch: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "zelda3-test-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// A fixed day, as the date of a test's files.
let day = Date(timeIntervalSince1970: 1_800_000_000)

extension URL {
    /// Writes a file with a date, and makes its folder.
    func write(_ text: String, _ date: Date = day) throws {
        try FileManager.default.createDirectory(at: deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: self)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path(percentEncoded: false))
    }

    /// Makes a zip of a folder, as the system does to send one.
    func zip(to file: URL) throws {
        var problem: NSError?, copied = Result<Void, any Error> { }
        NSFileCoordinator().coordinate(readingItemAt: self, options: .forUploading, error: &problem) { zip in
            copied = Result { try FileManager.default.copyItem(at: zip, to: file) }
        }
        if let problem { throw problem }
        try copied.get()
    }

    var text: String? { try? String(contentsOf: self, encoding: .utf8) }
    var date: Date? { SaveSync.modified(self) }
    /// The names in the folder.
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: path(percentEncoded: false))) ?? []).sorted() }
    var exists: Bool { FileManager.default.fileExists(atPath: path(percentEncoded: false)) }
}

/// A player with a stand-in for iCloud and some devices, each a game folder.
struct Player: Sendable {
    @TaskLocal static var current: Player!
    let scratch = Scratch()
    var cloud: TestCloud { TestCloud(folder: scratch.url.appending(path: "iCloud", directoryHint: .isDirectory)) }

    /// A game folder with the shipped settings.
    func device(_ name: String) throws -> GameInstall {
        let install = GameInstall(folder: scratch.url.appending(path: name, directoryHint: .isDirectory))
        try install.templateIni.write(repoFolder.appending(path: "zelda3.ini").text!)
        return install
    }

    /// Sets or removes a state of the stand-in: `offline`, `no account` or `slow`.
    func set(_ state: String, _ on: Bool = true) throws {
        let file = cloud.folder.appending(path: state)
        if on { try file.write("") } else { try FileManager.default.removeItem(at: file) }
    }
}

/// Gives each test a player of its own (`Player.current`) and the stand-in for iCloud.
struct WithICloud: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @concurrent @Sendable () async throws -> Void) async throws {
        let player = Player()
        try await Player.$current.withValue(player) {
            try await PlayersCloud.$current.withValue(player.cloud.cloud) { try await function() }
        }
    }
}

extension Trait where Self == WithICloud {
    static var iCloud: Self { Self() }
}
