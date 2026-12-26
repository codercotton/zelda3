// Orchestral music for a device with no tracks: from the pack's page on the web, or from a zip
// that the player has. The pack is other people's work, so it comes from where its maker put it,
// and no server of ours has a copy. `CloudMusic` is the switch.
import Compression
import SwiftUI

/// The tracks in a zip file, such as `alttp_msu-21.pcm`.
struct MusicZip {
    struct Track {
        /// As in `MusicFiles.all`: `21.pcm`.
        let name: String
        fileprivate let deflated: Bool
        fileprivate let packed: Int, size: Int, header: Int
    }

    struct Problem: LocalizedError {
        let errorDescription: String?
        static let damaged = Problem(errorDescription: "This zip is not complete. Get it again.")
        static let noMusic = Problem(errorDescription: "This file has no tracks of an MSU-1 music pack. Choose the zip of a pack.")
    }

    let tracks: [Track]
    private let file: FileHandle

    /// Reads the list at the end of the zip.
    init(_ url: URL) throws {
        file = try FileHandle(forReadingFrom: url)
        let size = Int(try file.seekToEnd())
        try file.seek(toOffset: UInt64(max(0, size - 65557)))  // the end record and its longest comment
        let tail = try file.readToEnd() ?? Data()
        guard let end = tail.range(of: Data("PK\u{5}\u{6}".utf8), options: .backwards).map({ tail[$0.lowerBound...] }),
              let count = end.number(10, 2), let length = end.number(12, 4), let start = end.number(16, 4), start + length <= size else { throw Problem.noMusic }
        try file.seek(toOffset: UInt64(start))
        let list = try file.read(upToCount: length) ?? Data()
        var (at, found) = (0, [String: Track]())
        for _ in 0..<count {
            guard let flags = list.number(at + 8, 2), let method = list.number(at + 10, 2), let packed = list.number(at + 20, 4),
                  let size = list.number(at + 24, 4), let name = list.number(at + 28, 2), let extra = list.number(at + 30, 2),
                  let comment = list.number(at + 32, 2), let header = list.number(at + 42, 4), at + 46 + name <= list.count else { throw Problem.damaged }
            let path = String(decoding: list.dropFirst(at + 46).prefix(name), as: UTF8.self)
            at += 46 + name + extra + comment
            // Only the number and the kind come from the zip, never a path. A Mac's zip can also
            // have `__MACOSX/._name` for a file.
            guard let match = path.wholeMatch(of: /(?:.*\/)?[^.\/][^\/]*-(\d+\.(?:pcm|opuz))/.ignoresCase()), flags & 1 == 0, method == 0 || method == 8 else { continue }
            let track = match.1.lowercased()
            if found[track] == nil { found[track] = Track(name: track, deflated: method == 8, packed: packed, size: size, header: header) }
        }
        guard !found.isEmpty else { throw Problem.noMusic }
        tracks = found.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func write(_ track: Track, to url: URL) throws {
        try file.seek(toOffset: UInt64(track.header))
        guard let head = try file.read(upToCount: 30), let name = head.number(26, 2), let extra = head.number(28, 2) else { throw Problem.damaged }
        try file.seek(toOffset: UInt64(track.header + 30 + name + extra))
        var left = track.packed
        func next(_ count: Int) throws -> Data? {
            let data = try file.read(upToCount: min(count, left)) ?? Data()
            left -= data.count
            return data.isEmpty ? nil : data
        }
        try Data().write(to: url)
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        let inflate = track.deflated ? try InputFilter(.decompress, using: .zlib, readingFrom: next) : nil
        var written = 0
        while try autoreleasepool(invoking: {
            guard let data = try inflate.map({ try $0.readData(ofLength: 1 << 20) }) ?? next(1 << 20), !data.isEmpty else { return false }
            written += data.count
            guard written <= track.size else { throw Problem.damaged }
            try out.write(contentsOf: data)
            return true
        }) {}
        guard written == track.size else { throw Problem.damaged }
    }
}

private extension Data {
    /// The number in `count` bytes, the lowest first. Nil past the end.
    func number(_ offset: Int, _ count: Int) -> Int? {
        guard offset + count <= self.count else { return nil }
        return dropFirst(offset).prefix(count).reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}

extension MusicFiles {
    /// Puts the tracks of a zip here, as files of the player's own. All of them come, or none.
    /// The zip can be in a cloud folder and not on this device yet: the coordinated read brings it.
    func unpack(_ zip: URL) async throws {
        let scoped = zip.startAccessingSecurityScopedResource()
        defer { if scoped { zip.stopAccessingSecurityScopedResource() } }
        var (failure, result) = (NSError?.none, Result<Void, Error>.success(()))
        NSFileCoordinator().coordinate(readingItemAt: zip, options: [], error: &failure) { url in result = Result { try unpack(MusicZip(url)) } }
        if let failure { throw failure }
        try result.get()
    }

    private func unpack(_ pack: MusicZip) throws {
        let fm = FileManager.default
        #if os(iOS)
        // The player can download the pack again, so a new folder for it stays out of the backup.
        // (A mark on a file itself means that it is from iCloud: `File.isOwn`.)
        if !fm.fileExists(atPath: folder.path(percentEncoded: false)) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var (folder, values) = (folder, URLResourceValues())
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        }
        #endif
        let new = folder.appending(path: "music.new", directoryHint: .isDirectory)
        try? fm.removeItem(at: new)
        defer { try? fm.removeItem(at: new) }
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        do {
            for track in pack.tracks { try pack.write(track, to: new.appending(path: track.name)) }
        } catch is FilterError { throw MusicZip.Problem.damaged }
        for track in pack.tracks { try move(new.appending(path: track.name), to: track.name) }
    }
}

/// The pack on the web.
enum WebMusic {
    /// Where JUD6MENT put the pack: the link of its topic on zeldix.net.
    static let page = URL(string: "https://www.mediafire.com/file/9mcvsoalqxloxzf/Link_to_the_Past_Orchestral_2023_by_JUD6MENT.zip/file")!
    static let size = "553 MB"

    struct Problem: LocalizedError { let errorDescription: String? }

    /// No cookies, and no cellular data for a file of this size.
    private static let session = {
        let rules = URLSessionConfiguration.ephemeral
        rules.allowsCellularAccess = false
        rules.timeoutIntervalForRequest = 30
        return URLSession(configuration: rules)
    }()

    static func zip(of page: URL) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "music-pack-\(page.host() ?? "")-\(page.port ?? 443).zip")
    }

    /// Gets the pack and puts its tracks in `files`. The zip comes in pieces: what is here stays
    /// after a lost connection, a stop or the end of the app, and the next call goes on from there.
    /// (The server gives no date and no tag for the file, so the system's own way to go on with a
    /// download does not work.) `progress` can throw to stop between two pieces.
    static func get(from page: URL, to files: MusicFiles, progress: @MainActor (String) throws -> Void) async throws {
        let zip = zip(of: page)
        if !FileManager.default.fileExists(atPath: zip.path(percentEncoded: false)) { try Data().write(to: zip) }
        let part = try FileHandle(forUpdating: zip)
        defer { try? part.close() }
        var (failures, before) = (0, try part.seekToEnd())
        while true {
            do {
                try await fetch(from: page, to: part, progress: progress)
                break
            } catch let error as URLError {
                if error.networkUnavailableReason == .cellular { throw Problem(errorDescription: "Connect to Wi\u{2011}Fi to download the tracks. They are \(size).") }
                let now = try part.seekToEnd()
                (failures, before) = (now > before ? 1 : failures + 1, now)
                guard failures < 5 else { throw Problem(errorDescription: "The download stopped. \(error.localizedDescription) Turn this off and on to go on with it.") }
                try await Task.sleep(for: .seconds(1))
            }
        }
        defer { try? FileManager.default.removeItem(at: zip) }
        try await progress("Unpacking the tracks…")
        try await files.unpack(zip)
    }

    /// The link to the file is on the page. It is a new one for each visit, and it ends.
    private static func fetch(from page: URL, to part: FileHandle, progress: @MainActor (String) throws -> Void) async throws {
        try await progress("Downloading the tracks…")
        let text = String(decoding: try await answer(URLRequest(url: page), 200).0, as: UTF8.self)
        guard let button = text.firstMatch(of: /<a\b[^>]*\bid="downloadButton"[^>]*>/), let link = button.0.firstMatch(of: /\bhref="([^"]+)"/),
              let url = URL(string: String(link.1), relativeTo: page) else { throw Problem(errorDescription: "The page of the tracks gives no file now. Try again later.") }
        var ask = URLRequest(url: url)
        ask.httpMethod = "HEAD"
        let all = try await answer(ask, 200).1.expectedContentLength
        ask.httpMethod = "GET"
        var here = Int64(try part.seekToEnd())
        if here > all { (here, _) = (0, try part.truncate(atOffset: 0)) }
        while here < all {
            try await progress("Downloading the tracks: \((Double(here) / Double(all)).formatted(.percent.precision(.fractionLength(0)))) of \(all.formatted(.byteCount(style: .file)))")
            let end = min(here + 8 << 20, all)
            ask.setValue("bytes=\(here)-\(end - 1)", forHTTPHeaderField: "Range")
            let piece = try await answer(ask, 206).0
            guard piece.count == end - here else { throw URLError(.badServerResponse) }
            try part.write(contentsOf: piece)
            here = end
        }
    }

    private static func answer(_ ask: URLRequest, _ status: Int) async throws -> (Data, URLResponse) {
        let answer = try await session.data(for: ask)
        guard (answer.1 as? HTTPURLResponse)?.statusCode == status else { throw URLError(.badServerResponse) }
        return answer
    }
}

#if !os(tvOS)
/// The way to a pack that the player has. It shows while there are no tracks here and none in iCloud.
public struct ChooseMusicZip: View {
    @Environment(SettingsStore.self) private var store
    @State private var choosing = false
    private let music = CloudMusic.shared

    public init() {}

    public var body: some View {
        if music.canUseZip(store) {
            Button("Choose a Zip…") { choosing = true }
                .fileImporter(isPresented: $choosing, allowedContentTypes: [.zip]) { result in
                    if case .success(let zip) = result { music.use(zip, in: store) }
                }
        }
    }
}
#endif
