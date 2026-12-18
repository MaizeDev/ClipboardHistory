import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class LegacyHistoryImportTests: XCTestCase {
    private func write(_ items: [HistoryItem], to url: URL) throws {
        try autoreleasepool {
            let container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
            for item in items { container.mainContext.insert(item) }
            try container.mainContext.save()
        }
    }

    func testOlderAppRecreatesStoreAfterMigration() async throws {
        let fm = FileManager.default
        let name = UUID().uuidString
        let root = fm.temporaryDirectory.appendingPathComponent(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer {
            defaults.removePersistentDomain(forName: name)
            try? fm.removeItem(at: root)
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let legacy = root.appendingPathComponent("default.store")
        let app = root.appendingPathComponent("ClipboardHistory")
        let existing = UUID()
        let duplicate = Data("duplicate".utf8)
        try write([HistoryItem(id: existing, contentData: duplicate, contentType: .text, isFavorite: true)], to: legacy)
        let current = try HistoryStoreLocation.prepare(legacy: legacy, root: app, defaults: defaults)
        let blob = Data(repeating: 99, count: 2 * 1024 * 1024)
        let added = UUID()
        try write([
            HistoryItem(contentData: duplicate, contentType: .text),
            HistoryItem(id: existing, contentData: Data([1]), contentType: .image),
            HistoryItem(id: added, contentData: blob, contentType: .image, isPinned: true, formatsData: blob)
        ], to: legacy)
        let original = try Data(contentsOf: legacy)
        XCTAssertEqual(try HistoryStoreLocation.prepare(legacy: legacy, root: app, defaults: defaults), current)
        let recognized = await LegacyHistoryImport.recognized(legacy)
        XCTAssertTrue(recognized)
        let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: current))
        let manager = HistoryManager(modelContainer: db)
        XCTAssertEqual(manager.store.rows.count, 1)
        let count = try await manager.importLegacyHistory(from: legacy)
        XCTAssertEqual(count, 1)
        let repeated = try await manager.importLegacyHistory(from: legacy)
        XCTAssertEqual(repeated, 0)
        XCTAssertEqual(manager.store.rows.count, 2)
        XCTAssertTrue(try XCTUnwrap(manager.store.item(id: existing)).isFavorite)
        let saved = try ModelContext(db).fetch(FetchDescriptor<HistoryItem>())
        let item = try XCTUnwrap(saved.first { $0.id == added })
        XCTAssertTrue(item.isPinned)
        XCTAssertTrue(item.contentData == blob && item.formatsData == blob)
        XCTAssertTrue(try Data(contentsOf: legacy) == original)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: app.appendingPathComponent("Backups").path).count, 1)
    }

    func testImportRespectsRetentionAndRejectsInvalidSource() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let legacy = root.appendingPathComponent("default.store")
        let current = root.appendingPathComponent("current.store")
        let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: current))
        db.mainContext.insert(HistoryItem(contentData: Data([1]), contentType: .text))
        try db.mainContext.save()
        var limit = 1
        var days = 0
        let manager = HistoryManager(modelContainer: db, maximumUnpinnedItemCount: { limit }, retentionDays: { days })
        try Data([1, 2, 3]).write(to: legacy)
        let recognized = await LegacyHistoryImport.recognized(legacy)
        XCTAssertFalse(recognized)
        do { _ = try await manager.importLegacyHistory(from: legacy); XCTFail() } catch LegacyImportError.unavailable {}
        XCTAssertEqual(try Data(contentsOf: legacy), Data([1, 2, 3]))
        try fm.removeItem(at: legacy)
        try write([HistoryItem(contentData: Data([2]), contentType: .text, timestamp: .distantPast)], to: legacy)
        do { _ = try await manager.importLegacyHistory(from: legacy); XCTFail() } catch LegacyImportError.limit(2) {}
        limit = 2
        days = 7
        do { _ = try await manager.importLegacyHistory(from: legacy); XCTFail() } catch LegacyImportError.expired {}
        XCTAssertEqual(manager.store.rows.count, 1)
        XCTAssertEqual(try db.mainContext.fetchCount(FetchDescriptor<HistoryItem>()), 1)
        days = 0
        let count = try await manager.importLegacyHistory(from: legacy)
        XCTAssertEqual(count, 1)
        manager.cleanupIfNeeded()
        XCTAssertEqual(manager.store.rows.count, 2)
    }

    func testBrokenBatchRollsBackEarlierInsertions() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let legacy = root.appendingPathComponent("default.store")
        let current = root.appendingPathComponent("current.store")
        try write([
            HistoryItem(contentData: Data([1]), contentType: .text),
            HistoryItem(contentData: Data([2]), contentType: .text, timestamp: .distantPast, contentHash: "mismatch")
        ], to: legacy)
        let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: current))
        let manager = HistoryManager(modelContainer: db)
        do { _ = try await manager.importLegacyHistory(from: legacy); XCTFail() } catch LegacyImportError.unavailable {}
        XCTAssertFalse(db.mainContext.hasChanges)
        XCTAssertTrue(manager.store.rows.isEmpty)
        XCTAssertEqual(try ModelContext(db).fetchCount(FetchDescriptor<HistoryItem>()), 0)
        let memory = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let temporary = HistoryManager(modelContainer: memory)
        XCTAssertNil(temporary.storeURL)
        do { _ = try await temporary.importLegacyHistory(from: legacy); XCTFail() } catch LegacyImportError.unavailable {}
    }
}
