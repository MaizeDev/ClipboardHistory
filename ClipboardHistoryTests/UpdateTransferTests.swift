import XCTest
@testable import ClipboardHistory

@MainActor
final class UpdateTransferTests: XCTestCase {
    private let digest = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    private func checker(version: String = "1.3.0") async throws -> SoftwareUpdateChecker {
        let checker = SoftwareUpdateChecker(currentVersion: "1.2.0")
        await checker.check { request in
            let json = """
            {"tag_name":"v\(version)","draft":false,"prerelease":false,"assets":[
            {"name":"ClipboardHistory-\(version).dmg","size":3,"digest":"\(digest)","browser_download_url":"https://example.com/"}]}
            """
            let response = try XCTUnwrap(HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(json.utf8), response)
        }
        XCTAssertEqual(checker.package?.url.absoluteString,
                       "https://github.com/MaizeDev/ClipboardHistory/releases/download/v\(version)/ClipboardHistory-\(version).dmg")
        return checker
    }

    private func temporaryImage() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let url = dir.appending(component: "test.dmg")
        try Data("abc".utf8).write(to: url)
        return url
    }

    private func waitUntil(_ predicate: () -> Bool) async throws {
        for _ in 0..<100 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for transfer")
    }

    func testAssetAndIntegrity() async throws {
        let checker = try await checker()
        let package = try XCTUnwrap(checker.package)
        let file = try temporaryImage()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try package.verify(file)
        try package.markAsDownloaded(file)
        XCTAssertNotNil(try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
        for text in ["abd", "ab"] {
            try Data(text.utf8).write(to: file)
            XCTAssertThrowsError(try package.verify(file))
        }
        for asset in [UpdatePackage.Asset(name: "Other.dmg", size: 3, digest: digest),
                      .init(name: "ClipboardHistory-1.3.0.dmg", size: 3, digest: nil),
                      .init(name: "ClipboardHistory-1.3.0.dmg", size: 0, digest: digest)] {
            XCTAssertNil(UpdatePackage(version: "1.3.0", tag: "v1.3.0", assets: [asset]))
        }
    }

    func testLegacyDownloadOnlyOffersManualInstallation() async throws {
        let checker = try await checker(version: "1.2.1")
        defer { checker.stop() }
        let file = try temporaryImage()
        checker.install = { _, _ in XCTFail("Legacy package must never replace the app") }
        checker.automaticRestart = true
        var reminder: String?
        checker.onReminder = { reminder = $0 }
        checker.download { _, _ in file }
        try await waitUntil { checker.transfer == .ready }
        XCTAssertEqual(checker.manualImage, file)
        XCTAssertEqual(reminder, "手动安装 1.2.1…")
        XCTAssertFalse(checker.automaticRestart)
        XCTAssertFalse(checker.showRestartPrompt)
        checker.installAndRestart()
        XCTAssertEqual(checker.transfer, .ready)
        checker.discard()
        XCTAssertNil(checker.manualImage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testCorruptPackageCannotBeRetriedAndRecoveryPathSurvivesRecheck() async throws {
        let checker = try await checker()
        defer { checker.stop() }
        for error in [UpdateError.integrity, .invalidApp, .rollback(URL(fileURLWithPath: "/tmp/backup.app"))] {
            let file = try temporaryImage()
            checker.install = { _, _ in throw error }
            checker.automaticRestart = true
            checker.download { _, _ in file }
            try await waitUntil { checker.issue != nil }
            if case .rollback = error {
                XCTAssertEqual(checker.transfer, .recoveryRequired)
                await checker.check { _ in XCTFail("Keep recovery details visible"); throw CancellationError() }
                XCTAssertTrue(checker.issue?.contains("backup.app") == true)
            } else {
                XCTAssertEqual(checker.transfer, .idle)
                XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
            }
        }
    }

    func testCancelThenDeferAndManualInstall() async throws {
        let checker = try await checker()
        let file = try temporaryImage()
        defer { checker.stop() }
        checker.download { _, progress in
            progress(0.5)
            try await Task.sleep(for: .seconds(30))
            return file
        }
        try await waitUntil { checker.transfer == .downloading(0.5) }
        checker.cancelDownload()
        try await waitUntil { checker.transfer == .idle }
        XCTAssertNil(checker.issue)
        var installs = 0
        checker.install = { _, _ in installs += 1; throw UpdateError.busy }
        checker.download { _, _ in file }
        try await waitUntil { checker.showRestartPrompt }
        checker.showRestartPrompt = false
        await checker.check { _ in XCTFail("Must preserve pending download"); throw CancellationError() }
        XCTAssertEqual(installs, 0)
        XCTAssertEqual(checker.transfer, .ready)
        checker.installAndRestart()
        try await waitUntil { checker.issue != nil }
        XCTAssertEqual(installs, 1)
        checker.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testExplicitAutomaticInstallOnlyOnce() async throws {
        let checker = try await checker()
        defer { checker.stop() }
        checker.automaticRestart = true
        let file = try temporaryImage()
        var installs = 0
        checker.install = { _, _ in installs += 1; throw UpdateError.launch }
        checker.download { _, _ in file }
        checker.download { _, _ in XCTFail("duplicate"); return file }
        try await waitUntil { checker.issue != nil }
        XCTAssertFalse(checker.showRestartPrompt)
        XCTAssertFalse(checker.automaticRestart)
        XCTAssertEqual(installs, 1)
        XCTAssertEqual(checker.transfer, .ready)
    }

    func testAppExchangeAndRollbackOnLaunchFailure() async throws {
        for failure in [true, false] {
            let dir = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            let target = dir.appending(component: "Test App.app")
            let source = dir.appending(path: ".ClipboardHistory-test/Test App.app")
            for (url, name) in [(target, "old"), (source, "new")] {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try Data(name.utf8).write(to: url.appending(component: "version"))
            }
            do {
                try await UpdateInstaller.install(source, at: target) { installed in
                    XCTAssertEqual(try Data(contentsOf: installed.appending(component: "version")), Data("new".utf8))
                    if failure { throw UpdateError.launch }
                }
                XCTAssertFalse(failure)
            } catch UpdateError.launch { XCTAssertTrue(failure) }
            XCTAssertEqual(try Data(contentsOf: target.appending(component: "version")), Data((failure ? "old" : "new").utf8))
            XCTAssertFalse(FileManager.default.fileExists(atPath: source.deletingLastPathComponent().path))
        }
    }
}
