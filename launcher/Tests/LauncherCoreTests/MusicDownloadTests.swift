import Foundation
import Network
import Testing
@testable import LauncherCore

@MainActor @Suite("Music from the web or a zip")
struct MusicDownloadTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zelda3-pack-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// A zip of files with these contents, made by the system's own tool.
    private func zip(_ files: [String: Data], _ options: String...) throws -> URL {
        let source = folder.appending(path: "source", directoryHint: .isDirectory), url = folder.appending(path: "pack.zip")
        for old in [source, url] { try? FileManager.default.removeItem(at: old) }
        for (name, data) in files {
            let file = source.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        let tool = Process()
        tool.executableURL = URL(filePath: "/usr/bin/zip")
        tool.currentDirectoryURL = source
        tool.arguments = ["-q", "-r"] + options + [url.path(percentEncoded: false), "."]
        try tool.run()
        tool.waitUntilExit()
        try #require(tool.terminationStatus == 0)
        return url
    }

    private func device() throws -> SettingsStore {
        let game = folder.appending(path: "game", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: game, withIntermediateDirectories: true)
        try Data("[Sound]\nMSUPath = msu/alttp_msu-\n".utf8).write(to: game.appending(path: "zelda3.ini"))
        return SettingsStore(install: GameInstall(folder: game))
    }

    /// Sound does not repeat, so it is large in the zip too.
    private static func sound(_ size: Int) -> Data { Data((0..<size).map { _ in UInt8.random(in: 0...255) }) }

    private func wait(_ what: Comment, for music: CloudMusic, until done: () -> Bool) async throws {
        for _ in 0..<600 { if done() { return }; try await Task.sleep(for: .milliseconds(20)) }
        Issue.record("\(what) did not come")
    }

    @Test(arguments: ["-9", "-0"]) func theTracksOfAZipComeWhole(option: String) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let long = Self.sound(3_000_000) + Data(count: 2_000_000), short = Data("MSU1".utf8)
        let url = try zip(["alttp_msu-1.pcm": long, "Pack/ALTTP-34.PCM": short, "alttp_msu.msu": short, "Pack/readme-2.txt": short, "__MACOSX/._alttp_msu-5.pcm": short], option)
        let store = try device(), music = CloudMusic()
        #expect(music.canUseZip(store))
        music.use(url, in: store)
        try await wait("the end", for: music) { !music.busy }
        #expect(store.musicFiles.all.keys.sorted() == ["1.pcm", "34.pcm"])
        #expect(try Data(contentsOf: store.musicFiles.url("1.pcm")) == long)
        #expect(try Data(contentsOf: store.musicFiles.url("34.pcm")) == short)
        #expect(store.musicFiles.hasOwn && !music.canUseZip(store))
        #expect(store.musicMode == "true")
        #expect(music.status(store) == "2 tracks are on this device.")
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.musicFiles.folder.path(percentEncoded: false)).sorted() == ["alttp_msu-1.pcm", "alttp_msu-34.pcm"])
    }

    /// The end of the zip has its list, so a zip that is cut short has none. A hole in the
    /// middle shows only when the tracks come out.
    @Test func aBadFileChangesNothing() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let other = try Data(contentsOf: zip(["readme.txt": Data("no music".utf8)]))
        let url = try zip(["a-1.pcm": Self.sound(200_000), "a-2.pcm": Self.sound(200_000)]), good = try Data(contentsOf: url)
        var hole = good, wild = good
        hole.replaceSubrange(100_000..<300_000, with: Data(count: 200_000))
        wild.replaceSubrange((good.count - 200)..<(good.count - 30), with: Data(repeating: 0xff, count: 170))
        let store = try device(), music = CloudMusic()
        for bad in [good.prefix(300_000), hole, wild, other, Data("<html>".utf8), Data(), Data("PK\u{5}\u{6}".utf8) + Data(repeating: 0xff, count: 18)] {
            try bad.write(to: url)
            music.use(url, in: store)
            try await wait("the end", for: music) { !music.busy }
            #expect(store.musicFiles.all.isEmpty)
            #expect(store.musicMode == nil)
            #expect(music.status(store).hasPrefix("This "))
        }
    }

    /// The switch gets the pack through its page. The server loses the connection in the middle of
    /// one piece and refuses the next request: the link ended. The download then takes a new link
    /// from the page and goes on.
    @Test(.timeLimit(.minutes(1))) func theSwitchGetsTheTracksFromTheWeb() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let track = Self.sound(12_000_000)
        let pack = try Data(contentsOf: zip(["alttp_msu-1.pcm": track, "alttp_msu-2.pcm": track]))
        let server = try await PackServer(pack), store = try device(), music = CloudMusic(page: server.page)
        #expect(music.status(store) == "35 tracks, 553 MB. Turn this on to download them.")

        // Off in the middle stops it, and on goes on from there.
        server.atPiece = {
            #expect(!music.canUseZip(store))
            music.turn(false, in: store)
        }
        music.turn(true, in: store)
        try await wait("the stop", for: music) { !music.busy }
        #expect(store.musicFiles.all.isEmpty && store.musicMode == nil && server.starts == [0])

        (server.atPiece, server.breaks) = (nil, true)
        music.turn(true, in: store)
        try await wait("the tracks", for: music) { !music.busy }
        #expect(server.starts == [0, 8 << 20, 8 << 20, 8 << 20, 16 << 20])
        #expect(server.visits == 4)
        #expect(try Data(contentsOf: store.musicFiles.url("2.pcm")) == track)
        #expect(store.musicMode == "true" && music.status(store) == "2 tracks are on this device.")
        #expect(music.shareStatus(store).contains("not signed in to iCloud"))
    }

    @Test(.timeLimit(.minutes(1))) func aPageWithNoFileSaysSo() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = try await PackServer(nil), store = try device(), music = CloudMusic(page: server.page)
        defer { try? FileManager.default.removeItem(at: WebMusic.zip(of: server.page)) }
        music.turn(true, in: store)
        try await wait("the end", for: music) { !music.busy }
        #expect(music.status(store) == "The page of the tracks gives no file now. Try again later.")
        #expect(music.canUseZip(store) && store.musicFiles.all.isEmpty)
    }
}

/// A web server with a page and a pack, with a new link at each visit of the page. With `breaks` it
/// gives half of the next piece, and then nothing for that link.
@MainActor private final class PackServer {
    private let listener = try! NWListener(using: .tcp, on: .any)
    private let pack: Data?
    var breaks = false
    var atPiece: (() -> Void)?
    private var ended = 0
    private(set) var visits = 0
    /// Where each request for the pack started.
    private(set) var starts: [Int] = []
    private(set) var page = URL(string: "http://127.0.0.1")!

    init(_ pack: Data?) async throws {
        self.pack = pack
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                MainActor.assumeIsolated { self.answer(String(decoding: data ?? Data(), as: UTF8.self), on: connection) }
            }
        }
        listener.start(queue: .main)
        while listener.port == nil || listener.port == .any { try await Task.sleep(for: .milliseconds(10)) }
        page = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/page")!
    }

    private func answer(_ request: String, on connection: NWConnection) {
        var (head, body) = ("404 Not Found\r\nContent-Length: 0", Data())
        if request.hasPrefix("GET /page") {
            visits += 1
            body = Data("""
                <a id="ad" href="/setup.dmg">Download</a>
                \(pack == nil ? "" : #"<a class="input" href="/\#(visits)/pack.zip" id="downloadButton">"#)Download</a>
                """.utf8)
            head = "200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.count)"
        } else if let pack, let link = request.firstMatch(of: /^(GET|HEAD) \/(\d+)\/pack.zip/).flatMap({ Int($0.2) }) {
            if let range = request.firstMatch(of: /(?i)range: bytes=(\d+)-(\d+)/), let start = Int(range.1), let end = Int(range.2) {
                starts.append(start)
                atPiece?()
                if link != ended {
                    head = "206 Partial Content\r\nContent-Type: application/zip\r\nContent-Range: bytes \(start)-\(end)/\(pack.count)\r\nContent-Length: \(end + 1 - start)"
                    body = pack[start...end]
                    if breaks { (breaks, ended, body) = (false, link + 1, body.prefix(body.count / 2)) }
                }
            } else {
                head = "200 OK\r\nContent-Type: application/zip\r\nAccept-Ranges: bytes\r\nContent-Length: \(pack.count)"
            }
        }
        connection.send(content: Data(("HTTP/1.1 " + head + "\r\nConnection: close\r\n\r\n").utf8) + body, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }
}
