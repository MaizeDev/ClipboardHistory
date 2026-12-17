import AppKit
import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class RecordingAccessTests: XCTestCase {
    func testMigrationOnlyArchivesRecognizedHistoryAndPreservesExternalData() throws {
        let fm = FileManager.default
        for known in [false, true] {
            let name = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
            let root = fm.temporaryDirectory.appendingPathComponent(name)
            defer {
                defaults.removePersistentDomain(forName: name)
                try? fm.removeItem(at: root)
            }
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let app = root.appendingPathComponent("ClipboardHistory")
            let legacy = root.appendingPathComponent("default.store")
            let blob = Data(repeating: 17, count: 2 * 1024 * 1024)
            if known {
                try autoreleasepool {
                    let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: legacy))
                    db.mainContext.insert(HistoryItem(contentData: blob, contentType: .image, isFavorite: true))
                    try db.mainContext.save()
                }
            } else {
                defaults.set(2, forKey: "storeSchemaVersion")
                try Data([1, 2, 3]).write(to: legacy)
            }
            let target = try HistoryStoreLocation.prepare(legacy: legacy, root: app, defaults: defaults)
            XCTAssertEqual(try HistoryStoreLocation.prepare(legacy: legacy, root: app, defaults: defaults), target)
            XCTAssertEqual(RecordingAccess(defaults: defaults).state, known ? .started : .firstLaunch)
            if known {
                XCTAssertFalse(fm.fileExists(atPath: legacy.path))
                XCTAssertEqual(try fm.contentsOfDirectory(atPath: app.appendingPathComponent("Backups").path).count, 1)
                let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: target))
                let row = try XCTUnwrap(db.mainContext.fetch(FetchDescriptor<HistoryItem>()).first)
                XCTAssertTrue(row.isFavorite)
                XCTAssertTrue(row.contentData == blob)
            } else {
                XCTAssertEqual(try Data(contentsOf: legacy), Data([1, 2, 3]))
                XCTAssertFalse(fm.fileExists(atPath: app.appendingPathComponent("Backups").path))
            }
        }
    }

    func testBackupsVerifyFilesAndRollbackPartialMove() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backups = root.appendingPathComponent("Backups")
        let store = root.appendingPathComponent("default.store")
        let wal = root.appendingPathComponent("default.store-wal")
        let support = root.appendingPathComponent(".default_SUPPORT")
        defer { try? fm.removeItem(at: root) }
        XCTAssertThrowsError(try StoreBackup.backup(storeURL: store, label: "missing", root: backups))
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        try Data([1]).write(to: store)
        try Data([2]).write(to: wal)
        try Data([3]).write(to: support.appendingPathComponent("blob"))
        for _ in 0..<6 {
            let backup = try StoreBackup.backup(storeURL: store, label: "test", root: backups)
            XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent(".default_SUPPORT/blob")), Data([3]))
        }
        let before = try fm.contentsOfDirectory(atPath: backups.path).sorted()
        XCTAssertEqual(before.count, 5)
        XCTAssertThrowsError(try StoreBackup.moveAside(storeURL: store, label: "failed", root: backups) { src, dst in
            if src.lastPathComponent == store.lastPathComponent { throw CocoaError(.fileWriteOutOfSpace) }
            try fm.moveItem(at: src, to: dst)
        })
        XCTAssertEqual(try Data(contentsOf: wal), Data([2]))
        XCTAssertEqual(try Data(contentsOf: support.appendingPathComponent("blob")), Data([3]))
        try fm.removeItem(at: store)
        XCTAssertThrowsError(try StoreBackup.backup(storeURL: store, label: "partial", root: backups))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: backups.path).sorted(), before)
    }

    func testFirstLaunchDeferralDoesNotBecomeUpgrade() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        RecordingAccess.bootstrap(defaults: defaults, storeExists: false)
        let first = RecordingAccess(defaults: defaults)
        XCTAssertEqual(first.state, .firstLaunch)
        first.deferStart()
        defaults.set(2, forKey: "storeSchemaVersion")
        RecordingAccess.bootstrap(defaults: defaults, storeExists: true)
        let next = RecordingAccess(defaults: defaults)
        XCTAssertEqual(next.state, .deferred)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board)
        var captures = 0
        monitor.onCapture = { _ in captures += 1 }
        next.onStart = { monitor.start() }
        board.clearContents()
        board.setString("before", forType: .string)
        XCTAssertFalse(monitor.isRunning)
        next.start()
        defer { monitor.stop() }
        monitor.checkPasteboard()
        XCTAssertEqual(captures, 0)
        XCTAssertTrue(monitor.isRunning)
        XCTAssertEqual(RecordingAccess(defaults: defaults).state, .started)
        XCTAssertEqual(next.status(paused: true), "已暂停，下次启动恢复")
    }

    func testResumeSkipsUnpolledChangesAndAcceptsNextCopy() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var paused = true
        let monitor = ClipboardMonitor(pasteboard: board, isRecordingPaused: { paused })
        var captures = 0
        monitor.onCapture = { _ in captures += 1 }
        for index in 0...2 {
            board.clearContents()
            board.setString(String(index), forType: .string)
            if index == 1 {
                paused = false
                monitor.resetRecordingBaseline()
            }
            monitor.checkPasteboard()
            XCTAssertEqual(captures, index == 2 ? 1 : 0)
        }
    }

    func testUpgradeAndAccessPolicies() throws {
        for existing in [true, false] {
            let name = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            if !existing { defaults.set(2, forKey: "storeSchemaVersion") }
            RecordingAccess.bootstrap(defaults: defaults, storeExists: existing)
            let access = RecordingAccess(defaults: defaults)
            XCTAssertEqual(access.state, .started)
            access.refresh(.default)
            XCTAssertEqual(access.policyTitle, "系统默认")
            access.refresh(.ask)
            XCTAssertEqual(access.policyTitle, "访问时询问")
            access.refresh(.alwaysDeny)
            XCTAssertEqual(access.status(paused: false), "系统已阻止后台记录")
            access.refresh(.alwaysAllow)
            XCTAssertEqual(access.policyTitle, "始终允许")
            XCTAssertEqual(access.status(paused: false), "记录已开启")
        }
    }
}
