// swift-tools-version: 6.0
import PackageDescription

// Prints the settings list of LauncherCore for the platforms that are not Swift. See export.sh.
let package = Package(
    name: "export-settings",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../launcher")],
    targets: [.executableTarget(name: "export-settings", dependencies: [.product(name: "LauncherCore", package: "launcher")])]
)
