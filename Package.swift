// swift-tools-version: 6.2
import PackageDescription

// Standalone XCTest host. The distributed app is built by the Xcode project.
let package = Package(
    name: "ClipboardHistory",
    platforms: [.macOS("15.6")],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.0.1")
    ],
    targets: [
        .executableTarget(
            name: "ClipboardHistory", dependencies: ["KeyboardShortcuts"],
            path: "ClipboardHistory", exclude: ["Assets.xcassets", "zh-Hans.lproj"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "ClipboardHistoryTests", dependencies: ["ClipboardHistory"], path: "ClipboardHistoryTests")
    ],
    swiftLanguageModes: [.v5]
)
