import Foundation
import GameMode
import LauncherCore

/// The app as RecompLauncher starts it (docs/recomplauncher.md): the game with no launcher and no
/// iCloud. `RECOMPLAUNCHER_DATA` names the folder for all that it writes.
@MainActor enum RecompLauncher {
    static var install: GameInstall? {
        guard let data = ProcessInfo.processInfo.environment["RECOMPLAUNCHER_DATA"], !data.isEmpty else { return nil }
        return .bundled(in: .main, folder: URL(filePath: data, directoryHint: .isDirectory))
    }

    /// `--prepare [rom]` is the setup with no window, as `Prepare` in pc/main.c. With no ROM it takes the one it kept.
    static func run(_ install: GameInstall, _ arguments: [String]) -> Int32 {
        do {
            try install.prepare()
            chdir(install.folder.path(percentEncoded: false))
            guard arguments.first == "--prepare" else { return game() }
            print("progress 0.1 Building the game data from your ROM")
            fflush(stdout)
            let kept = install.folder.appending(path: "zelda3.sfc")
            let rom = arguments.dropFirst().first.map { URL(filePath: $0) } ?? kept
            guard RomCheck.check(rom) == .valid else {
                print("wrong-input game This is not the US ROM of A Link to the Past (SHA-1 \(RomCheck.usSHA1))")
                return 1
            }
            if rom != kept { try Data(contentsOf: rom).write(to: kept, options: .atomic) }
            guard game("--extract-assets") == 0 else { return 1 }
            let store = SettingsStore(install: install)
            if !store.hasUserFile { store.applyFirstLaunch() }
            if let error = store.lastError {
                print(error)
                return 1
            }
            print("progress 1 The game is ready")
            return 0
        } catch {
            print(error.localizedDescription)
            return 1
        }
    }

    private static func game(_ arguments: String...) -> Int32 {
        var argv = ([CommandLine.arguments[0], GameInstall.gameArgument] + arguments).map { strdup($0) } + [nil]
        return GameMode_Run(Int32(argv.count - 1), &argv)
    }
}
