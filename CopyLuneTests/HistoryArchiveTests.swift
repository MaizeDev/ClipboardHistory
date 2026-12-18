import SwiftData
import XCTest
@testable import CopyLune

@MainActor
final class HistoryArchiveTests: XCTestCase {
    private func database(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
    }

    func testPortableBackupReviewMergeAndCorruption() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let db = try database(root.appendingPathComponent("original.store"))
        let large = Data(repeating: 19, count: 2_000_000)
        let item = HistoryItem(contentData: large, contentType: .image, isFavorite: true, formatsData: large)
        db.mainContext.insert(item)
        db.mainContext.insert(HistoryItem(contentData: Data([1]), contentType: .text, isPinned: true))
        db.mainContext.insert(HistoryItem(contentData: Data([2]), contentType: .text))
        try db.mainContext.save()
        let source = HistoryManager(modelContainer: db)
        let url = root.appendingPathComponent("export.copylune")
        try await HistoryArchive.export(source.store, to: url)
        let bytes = try Data(contentsOf: url)
        XCTAssertLessThan(bytes.count, large.count)
        do { try await HistoryArchive.export(source.store, to: url); XCTFail() } catch CocoaError.fileWriteFileExists {}
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        let target = try database(root.appendingPathComponent("new.store"))
        target.mainContext.insert(HistoryItem(contentData: Data([2]), contentType: .text))
        try target.mainContext.save()
        let manager = HistoryManager(modelContainer: target)
        let review = try await manager.reviewImport(from: url)
        XCTAssertEqual(review.sourceCount, 3)
        XCTAssertEqual(review.additions, 2)
        XCTAssertEqual(manager.store.rows.count, 1)
        for broken in [bytes.dropLast(), bytes + Data([3]), Data([0]), bytes.dropLast(32) + Data(repeating: 0, count: 32)] {
            try broken.write(to: url)
            do { _ = try await manager.importLegacyHistory(from: url, approval: (review, review.limit)); XCTFail() } catch {}
            XCTAssertEqual(manager.store.rows.count, 1)
        }
        try bytes.write(to: url)
        let imported = try await manager.importLegacyHistory(from: url, approval: (review, review.limit))
        XCTAssertEqual(imported, 2)
        let restored = try XCTUnwrap(manager.store.item(id: item.id))
        XCTAssertEqual(restored.contentData, large)
        XCTAssertEqual(restored.formatsData, large)
        XCTAssertTrue(restored.isFavorite)
        XCTAssertEqual(manager.store.rows.filter(\.isPinned).count, 1)
        let repeatReview = try await manager.reviewImport(from: url)
        XCTAssertEqual(repeatReview.additions, 0)
    }
}

extension HistoryArchiveTests {
    func testBackupSummaryMatchesReviewAndSuppressesRepeatReminders() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let folder = root.appendingPathComponent("Backups")
        let store = root.appendingPathComponent("default.store")
        let db = try database(store)
        let sameID = UUID()
        db.mainContext.insert(HistoryItem(id: sameID, contentData: Data([88]), contentType: .text))
        for n in UInt8(0)...10 { db.mainContext.insert(HistoryItem(contentData: Data([n]), contentType: .text)) }
        try db.mainContext.save()
        let backup = try withExtendedLifetime(db) { try StoreBackup.backup(storeURL: store, label: "legacy", root: folder) }
        let target = try database(root.appendingPathComponent("new.store"))
        target.mainContext.insert(HistoryItem(id: sameID, contentData: Data([99]), contentType: .text))
        target.mainContext.insert(HistoryItem(contentData: Data([0]), contentType: .text))
        try target.mainContext.save()
        let manager = HistoryManager(modelContainer: target)
        try fm.createDirectory(at: folder.appendingPathComponent("broken"), withIntermediateDirectories: false)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("link"), withDestinationURL: backup)
        let entries = try await BackupIndex.scan(in: folder, rows: manager.store.rows)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.filter { $0.count == nil }.count, 1)
        let entry = try XCTUnwrap(BackupIndex.reminder(in: entries, current: 2, seen: []))
        XCTAssertEqual(entry.reason, "旧库迁移")
        XCTAssertEqual(entry.count, 12)
        XCTAssertEqual(entry.additions, 10)
        XCTAssertNil(BackupIndex.reminder(in: entries, current: 2, seen: [entry.id]))
        XCTAssertNil(BackupIndex.reminder(in: entries, current: 12, seen: []))
        let batch = try await manager.reviewImport(from: entry.source)
        XCTAssertEqual(batch.additions, entry.additions)
        let inserted = try await manager.importLegacyHistory(from: entry.source, approval: (batch, batch.limit))
        XCTAssertEqual(inserted, 10)
        let updated = try await BackupIndex.scan(in: folder, rows: manager.store.rows)
        XCTAssertTrue(updated.allSatisfy { $0.additions == 0 })
    }
}
