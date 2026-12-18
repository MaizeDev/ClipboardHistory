// swift-tools-version: 6.2
import PackageDescription

// Standalone XCTest host. The distributed app is built by the Xcode project.
let package = Package(
    name: "CopyLune",
    platforms: [.macOS("15.6")],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.0.1")
    ],
    targets: [
        .executableTarget(
            name: "CopyLune", dependencies: ["KeyboardShortcuts"],
            path: "CopyLune", exclude: ["zh-Hans.lproj"],
            resources: [.copy("Assets.xcassets")],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "CopyLuneTests", dependencies: ["CopyLune"], path: "CopyLuneTests")
    ],
    swiftLanguageModes: [.v5]
)
