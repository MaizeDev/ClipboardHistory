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
