import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class InvalidCleanupTests: XCTestCase {
    private var container: ModelContainer!
    private func makeCleanup(count: Int) throws -> InvalidCleanup {
        container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for _ in 0..<count {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            container.mainContext.insert(HistoryItem(contentData: Data(url.path.utf8), contentType: .fileURL))
        }
        try container.mainContext.save()
        return InvalidCleanup(manager: HistoryManager(modelContainer: container))
    }

    func testFrozenIDsRecheckedAndProtected() async throws {
        let cleanup = try makeCleanup(count: 7)
        let manager = cleanup.manager
        let rows = manager.store.rows
        manager.setPinned(true, id: rows[0].id)
        manager.setFavorite(true, id: rows[1].id)
        await cleanup.refresh()
        let selection = cleanup.candidates
        XCTAssertEqual(selection.count, 5)
        manager.setPinned(false, id: rows[0].id)
        manager.setFavorite(true, id: rows[2].id)
        let url = try XCTUnwrap(rows[3].fileURL)
        try Data().write(to: url, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: url) }
        manager.beginCopy(id: rows[4].id, date: rows[4].timestamp)
        manager.attachMetadata([StoredFormat(type: HistoryFiles.snapshot + "0", data: Data())], id: rows[5].id, capturedAt: rows[5].timestamp)
        await cleanup.remove(selection)
        XCTAssertEqual(manager.store.rows.count, 6)
        XCTAssertNil(manager.store.item(id: rows[6].id))
        let pinned = try XCTUnwrap(manager.store.rows.first { $0.id == rows[1].id })
        let undo = await cleanup.remove([pinned], single: true)
        XCTAssertTrue(manager.restore(snapshot: try XCTUnwrap(undo)))
        XCTAssertEqual(manager.store.item(id: pinned.id)?.isFavorite, true)
    }

    func testRollbackAndCancel() async throws {
        let cleanup = try makeCleanup(count: 2)
        await cleanup.refresh()
        let manager = cleanup.manager
        let rows = cleanup.candidates
        XCTAssertEqual(rows.count, 2)
        XCTAssertThrowsError(try manager.deleteInvalid(rows, single: false) { _ in throw CocoaError(.fileWriteOutOfSpace) })
        XCTAssertEqual(manager.store.rows, rows)
        await cleanup.remove(rows, stillAllowed: { false })
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<HistoryItem>()), 2)
        await cleanup.remove(rows)
        await cleanup.refresh()
        XCTAssertTrue(cleanup.candidates.isEmpty)
        XCTAssertTrue(manager.store.rows.isEmpty)
    }
}
