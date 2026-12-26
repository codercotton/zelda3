import Foundation

/// The setup of an app that has no launcher screens: the iPad app.
extension GameInstall {
    /// Checks the ROM and copies a valid one to `zelda3.sfc`, then writes the first settings.
    /// Only a `.valid` result changed the folder.
    public func install(rom: URL) throws -> RomCheck {
        let check = RomCheck.check(rom)
        guard check == .valid else { return check }
        let destination = folder.appending(path: "zelda3.sfc")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: rom, to: destination)
        try writeFirstSettings()
        return check
    }

    /// `install(rom:)` for a file that the player chose in a file picker. Returns the problem in
    /// words for the player, or nil.
    public func install(chosen rom: URL) -> String? {
        let scoped = rom.startAccessingSecurityScopedResource()
        defer { if scoped { rom.stopAccessingSecurityScopedResource() } }
        // The file can be in iCloud Drive or another cloud folder and not on this device yet. The
        // coordinated read brings it here first.
        var check = Result<RomCheck, Error>.success(.unreadable)
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: rom, options: [], error: &failure) { file in
            check = Result { try install(rom: file) }
        }
        if let failure { return failure.localizedDescription }
        switch check {
        case .success(.valid): return nil
        case .success(.wrongVersion): return "This is not the US version, so the game cannot use it."
        case .success(.unreadable): return "This file cannot be read."
        case .failure(let error): return error.localizedDescription
        }
    }

    /// Writes `zelda3.user.ini` from `zelda3.ini` with what a first setup applies
    /// (`Preset.firstLaunchValues`). A settings file that is already there stays as it is.
    public func writeFirstSettings() throws {
        guard !FileManager.default.fileExists(atPath: userIni.path(percentEncoded: false)) else { return }
        var document = IniDocument(text: try String(contentsOf: templateIni, encoding: .utf8))
        let values = Preset.firstLaunchValues { document.value(section: $0.section.rawValue, key: $0.key) ?? $0.builtInDefault }
        for (setting, value) in values {
            document.setValue(value, section: setting.section.rawValue, key: setting.key)
        }
        try document.text.write(to: userIni, atomically: true, encoding: .utf8)
    }

    /// Copies `zelda3.user.ini` to the app's defaults, or writes the file from that copy when
    /// it is gone. For the Apple TV: tvOS can empty the game's folder, and it keeps the
    /// defaults (up to 512 KB; the file has about 12).
    public func keepSettings(in defaults: UserDefaults = .standard) {
        let key = "zelda3.user.ini"
        if let settings = try? Data(contentsOf: userIni) {
            defaults.set(settings, forKey: key)
        } else {
            try? defaults.data(forKey: key)?.write(to: userIni, options: .atomic)
        }
    }
}
