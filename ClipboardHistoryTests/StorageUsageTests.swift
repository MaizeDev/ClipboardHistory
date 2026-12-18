import XCTest
@testable import ClipboardHistory

@MainActor
final class StorageUsageTests: XCTestCase {
    func testLogicalSizesAndCopySafety() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let store = root.appendingPathComponent("Store/default.store")
        let support = root.appendingPathComponent("Store/.default_SUPPORT/_EXTERNAL_DATA")
        let backups = root.appendingPathComponent("Backups")
        let saved = backups.appendingPathComponent("past")
        let outside = root.appendingPathComponent("outside")
        for url in [support, saved] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        try Data([1]).write(to: store)
        try Data([1, 2]).write(to: URL(fileURLWithPath: store.path + "-wal"))
        try Data([3]).write(to: URL(fileURLWithPath: store.path + "-shm"))
        try Data([1, 2, 3]).write(to: support.appendingPathComponent("file"))
        try Data([4, 5]).write(to: saved.appendingPathComponent("old"))
        try Data(repeating: 1, count: 512).write(to: outside)
        try fm.linkItem(at: store, to: saved.appendingPathComponent("link"))
        XCTAssertThrowsError(try StoreBackup.backup(storeURL: store, label: "full", root: backups, availableBytes: 0)) {
            XCTAssertTrue(StorageUsage.isOutOfSpace($0))
        }
        XCTAssertEqual(try Data(contentsOf: store), Data([1]))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134030,
                              userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC)])
        XCTAssertTrue(StorageUsage.isOutOfSpace(wrapped))
        XCTAssertFalse(StorageUsage.isOutOfSpace(CocoaError(.fileReadCorruptFile)))
        try fm.createSymbolicLink(at: support.appendingPathComponent("unsafe"), withDestinationURL: outside)
        let usage = await StorageUsage.measure(store: store, backups: backups, source: outside)
        XCTAssertEqual(usage.current, 7)
        XCTAssertEqual(usage.backup, 2)
        XCTAssertEqual(usage.count, 1)
        XCTAssertEqual(usage.total, 9)
        XCTAssertNil(usage.legacy)
        XCTAssertThrowsError(try StorageUsage.storeBytes(store))
        XCTAssertThrowsError(try StorageUsage.requireSpace(at: root, bytes: 4096, available: 1024)) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileWriteOutOfSpace)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: backups.path), ["past"])
    }
}
