import Testing
import UIKit
import XCUIAutomation
@testable import LauncherCore

/// A screenshot as pixels.
private struct Picture {
    let width, height: Int
    private var pixels: [SIMD4<UInt8>]

    init(_ image: UIImage) {
        (width, height) = (Int(image.size.width * image.scale), Int(image.size.height * image.scale))
        pixels = Array(repeating: .zero, count: width * height)
        let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        UIGraphicsPushContext(context)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        UIGraphicsPopContext()
    }

    /// A part of a line of pixels: a column, or a row. The middle has no bar of the system on it.
    func line(_ index: Int, column: Bool) -> [SIMD4<UInt8>] {
        column ? (height / 4..<height * 3 / 4).map { pixels[$0 * width + index] } : (width / 6..<width / 3).map { pixels[index * width + $0] }
    }

    /// Whether the picture between the bars is black in its top left corner.
    var isRound: Bool {
        let bars = bars
        return (0..<8).allSatisfy {
            let p = pixels[(bars.top + $0) * width + bars.left + $0]
            return max(p.x, p.y, p.z) < 12
        }
    }

    /// The black pixels at each side.
    var bars: (left: Int, right: Int, top: Int, bottom: Int) {
        func bar(_ lines: some Sequence<Int>, column: Bool) -> Int {
            lines.prefix { line($0, column: column).allSatisfy { max($0.x, $0.y, $0.z) < 12 } }.count
        }
        return (bar(0..<width, column: true), bar((0..<width).reversed(), column: true), bar(0..<height, column: false), bar((0..<height).reversed(), column: false))
    }

    /// The first and the last column with white in it, in the top part of the picture. Only the HUD has white there.
    var white: (first: Int, last: Int)? {
        let columns = (0..<width).filter { x in (0..<height / 6).contains { y in let p = pixels[y * width + x]; return min(p.x, p.y, p.z) > 235 } }
        return columns.first.map { ($0, columns.last!) }
    }

    /// How much two lines differ: 0 to 255.
    func difference(_ one: Int, _ other: Int, column: Bool) -> Double {
        let pairs = zip(line(one, column: column), line(other, column: column))
        let sum = pairs.reduce(0) { sum, pair in sum + (0..<3).reduce(0) { $0 + abs(Int(pair.0[$1]) - Int(pair.1[$1])) } }
        return Double(sum) / Double(line(one, column: column).count * 3)
    }
}

/// The picture on the screen.
@MainActor @Suite(.serialized, .endsItsApp) struct PictureTests {
    private func start(_ style: Preset, _ change: (Game, SettingsStore) throws -> Void = { _, _ in }) throws -> Game {
        let game = try Game(save: "Chapter 2")
        let store = SettingsStore(install: try game.install)
        store.apply(style)
        // Classic starts at the title without it.
        store.set(SettingsSchema.setting(.general, "Autosave"), to: "1")
        game.app.launchArguments[1] = "Off"
        try change(game, store)
        game.app.launch()
        try game.playing()
        return game
    }

    /// Waits for a picture in the middle of the screen, as wide as the screen or the game allows.
    /// Returns the screen's width.
    @discardableResult private func check(_ game: Game, widest: Double, _ what: String, on isScreen: (Int) -> Bool = { _ in true }) throws -> Int {
        var seen: [String] = [], width = 0
        defer { Attachment.record(seen.joined(separator: "\n"), named: "\(what).txt") }
        try game.wait("the picture: \(what). \(seen.last ?? "")") {
            let picture = Picture(XCUIScreen.main.screenshot().image), bars = picture.bars
            let bar = max(0, Double(picture.width) - Double(picture.height) * widest) / 2
            // One pixel of the game is some pixels of the screen, so the last ones are equal. With
            // an old frame at the edge they are not.
            let right = picture.difference(picture.width - 1 - bars.right, picture.width - 3 - bars.right, column: true)
            let bottom = picture.difference(picture.height - 1, picture.height - 3, column: false)
            seen.append("\(picture.width) x \(picture.height), bars \(bars), expected \(bar), edges \(right) \(bottom)")
            width = picture.width
            return picture.width > picture.height && isScreen(width) && abs(Double(bars.left) - bar) <= 1 && abs(Double(bars.right) - bar) <= 1 && bars.top == 0 && bars.bottom == 0 && right < 1 && bottom < 1
        }
        return width
    }

    /// The CRT filters draw on the app's own renderer: the colored stripes of the glass, and the round
    /// corners of the television. The pictures of the test show the rest.
    @Test func theCRTFilterDraws() throws {
        for filter in ["Monitor", "Television"] {
            let game = try start(.modern) { _, store in store.set(SettingsSchema.setting(.graphics, "CrtFilter"), to: filter) }
            defer { game.app.terminate() }
            try game.wait("the picture through the filter \(filter)") {
                let shot = XCUIScreen.main.screenshot(), picture = Picture(shot.image)
                let row = picture.line(picture.height / 2, column: false)
                // In plain pixels of the game, neighbors on the screen are mostly equal.
                let stripes = zip(row, row.dropFirst()).count { $0 != $1 }
                guard stripes > row.count * 3 / 4, picture.isRound == (filter == "Television") else { return false }
                Attachment.record(shot.pngRepresentation, named: "crt-\(filter).png")
                return true
            }
        }
    }

    @Test func modernFillsTheScreen() throws {
        // The linear filter mixes the frame's edge with what is beside it in the texture.
        let game = try start(.modern) { _, store in store.set(SettingsSchema.setting(.graphics, "LinearFiltering"), to: "1") }
        // The widest frame is 448 x 224.
        try check(game, widest: 2, "Modern")
        #if !os(tvOS)
        for (way, name) in [(UIDeviceOrientation.landscapeRight, "landscape right"), (.landscapeLeft, "landscape left")] {
            XCUIDevice.shared.orientation = way
            try check(game, widest: 2, name)
        }
        // The hinge of an iPhone Duo gives the app another screen.
        if let hinge = XCUIDevice.shared.hinge {
            defer { hinge.angle = 0 }
            let place = try game.playing(), process = try game.process()
            let closed = try check(game, widest: 2, "closed")
            for degrees in [110.0, 180] {
                hinge.angle = degrees * .pi / 180
                // The screen inside is wide when the device is upright.
                XCUIDevice.shared.orientation = .portrait
                try check(game, widest: 2, "open at \(degrees)") { $0 != closed }
            }
            hinge.angle = 0
            XCUIDevice.shared.orientation = .landscapeLeft
            try check(game, widest: 2, "closed again") { $0 == closed }
            #expect(try game.playing() == place)
            #expect(try game.process() == process)
        }
        #endif
    }

    #if !os(tvOS)
    /// The on-screen controls start 0.15 of a button inside the screen's safe area
    /// (`TouchControls.swift`), so their places tell where the camera is.
    @Test func theHudIsClearOfTheCamera() throws {
        let game = try start(.modern) { game, store in
            game.app.launchArguments[1] = "On"
            store.set(SettingsSchema.setting(.features, "MinimalHud"), to: "0")
        }
        // The gear is at the top, too.
        try game.wait("the gear to hide") { !game.button("Settings").exists }
        for (way, name) in [(UIDeviceOrientation.landscapeRight, "right"), (.landscapeLeft, "left")] {
            XCUIDevice.shared.orientation = way
            Thread.sleep(forTimeInterval: 1.5)
            let picture = Picture(XCUIScreen.main.screenshot().image), scale = Double(picture.width) / game.app.frame.width
            let (left, right) = (game.button("Left").frame, game.button("A").frame)
            let safe = ((left.minX - 0.15 * left.width) * scale, (right.maxX + 0.15 * right.width) * scale)
            let hud = try #require(picture.white)
            Attachment.record("\(picture.width) x \(picture.height), safe \(safe), HUD \(hud)", named: "hud \(name).txt")
            Attachment.record(XCUIScreen.main.screenshot().pngRepresentation, named: "hud \(name).png")
            #expect(Double(hud.first) >= safe.0 && Double(hud.last) <= safe.1, "\(name): \(hud) in \(safe)")
        }
    }

    /// iOS keeps a strip at one side of a closed iPhone Duo for its own bar, and the game takes it.
    @Test func theControlsAndTheSettingsAreInTheMiddle() throws {
        let game = try start(.modern) { game, store in
            game.app.launchArguments[1] = "On"
            store.set(SettingsSchema.setting(.features, "MinimalHud"), to: "0")
        }
        try game.wait("the gear to hide") { !game.button("Settings").exists }
        var hud: [Double] = []
        for way in [UIDeviceOrientation.landscapeRight, .landscapeLeft] {
            XCUIDevice.shared.orientation = way
            try game.wait("the controls in the middle") {
                abs(game.button("Left").frame.minX + game.button("A").frame.maxX - game.app.frame.width) < 1
            }
            Thread.sleep(forTimeInterval: 1.5)
            let picture = Picture(XCUIScreen.main.screenshot().image)
            hud.append(try Double(#require(picture.white).first) * game.app.frame.width / Double(picture.width))
        }
        // The camera of a closed iPhone Duo ends 67 points from the left, one way round.
        if XCUIDevice.shared.hinge != nil { #expect(hud.max()! > 67 && hud.min()! < 67, "\(hud)") }
        try game.openSettings()
        let bar = game.app.navigationBars.firstMatch.frame
        #expect(abs(bar.midX - game.app.frame.width / 2) < 1, "\(bar)")
    }
    #endif

    @Test func classicIsTheSNESPictureWithBars() throws {
        let game = try start(.classic)
        try check(game, widest: 256.0 / 224, "Classic")
    }
}
