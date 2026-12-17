import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class InvalidCleanupTests: XCTestCase {
    private var container: ModelContainer!
    func testDeletionAndClearInvalidateCachedTextForRetainedRows() throws {
        container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for value in ["first", "second"] {
            container.mainContext.insert(HistoryItem(contentData: Data(value.utf8), contentType: .text))
        }
        try container.mainContext.save()
        let manager = HistoryManager(modelContainer: container)
        let store = manager.store
        let rows = store.rows
        for row in rows {
            XCTAssertNotNil(store.previewText(for: row))
            XCTAssertNotNil(store.fullText(for: row))
        }
        XCTAssertNotNil(manager.delete(id: rows[0].id))
        XCTAssertNil(store.previewText(for: rows[0]))
        XCTAssertNil(store.fullText(for: rows[0]))
        XCTAssertTrue(manager.deleteAll())
        XCTAssertNil(store.previewText(for: rows[1]))
        XCTAssertNil(store.fullText(for: rows[1]))
    }

    func testStartupTrimsPinsInBothStoreAndList() throws {
        container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for i in 0..<4 {
            container.mainContext.insert(HistoryItem(contentData: Data([UInt8(i)]), contentType: .text,
                isPinned: true, pinnedAt: Date(timeIntervalSince1970: Double(i))))
        }
        try container.mainContext.save()
        let manager = HistoryManager(modelContainer: container)
        let rows = manager.store.rows
        XCTAssertEqual(rows.filter(\.isPinned).count, 3)
        for row in rows { XCTAssertEqual(try manager.store.fetchItem(id: row.id)?.isPinned, row.isPinned) }
    }

    private func makeCleanup(count: Int, defaults: UserDefaults? = nil) throws -> InvalidCleanup {
        container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for _ in 0..<count {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            container.mainContext.insert(HistoryItem(contentData: Data(url.path.utf8), contentType: .fileURL))
        }
        try container.mainContext.save()
        return InvalidCleanup(manager: HistoryManager(modelContainer: container), defaults: defaults)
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

    func testPromptCountsAndDismissal() async throws {
        let cleanup = try makeCleanup(count: 3)
        let panel = HistoryPanelViewState()
        panel.cleanup = cleanup
        let rows = cleanup.manager.store.rows
        panel.selectedItemID = rows[0].id
        XCTAssertNil(panel.filePrompt)
        await cleanup.refresh()
        panel.inspectFile(rows[0], explicit: true)
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(panel.filePrompt?.others(in: cleanup.candidates), 2)
        panel.dismissPrompt()
        panel.inspectFile(rows[0], explicit: false)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(panel.filePrompt)
        panel.selectedItemID = rows[1].id
        panel.inspectFile(rows[1], explicit: false)
        panel.prepareForNextPresentation()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(panel.filePrompt)
    }

    func testAgeSurvivesRestartAndResetsOnProtectionOrUncertainty() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let cleanup = try makeCleanup(count: 3, defaults: defaults)
        let now = Date()
        let day = 86_400.0
        await cleanup.refresh(now: now.addingTimeInterval(-2 * day))
        let rows = cleanup.candidates
        XCTAssertEqual(rows.count, 3)
        let service = InvalidCleanup(manager: cleanup.manager, defaults: defaults)
        XCTAssertTrue(service.ledger.due(rows[0], days: 1, now: now))
        service.manager.setPinned(true, id: rows[0].id)
        service.manager.setPinned(false, id: rows[0].id)
        service.observe(rows[1], status: nil)
        await service.schedule.run(service, at: now)
        XCTAssertEqual(service.manager.store.rows.count, 3)
        service.schedule.configure(days: 1, minute: 540, now: now)
        await service.schedule.run(service, at: now)
        XCTAssertEqual(service.manager.store.rows.count, 2)
        XCTAssertNil(service.manager.store.item(id: rows[2].id))
        await service.schedule.run(service, at: now.addingTimeInterval(day - 1))
        XCTAssertEqual(service.manager.store.rows.count, 2)
        await service.schedule.run(service, at: now.addingTimeInterval(day + 1))
        XCTAssertTrue(service.manager.store.rows.isEmpty)
    }

    func testFiveThousandRowsWithoutBlockingMainActor() async throws {
        let cleanup = try makeCleanup(count: 5000)
        let task = Task { await cleanup.refresh() }
        await Task.yield()
        let started = ContinuousClock.now
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertLessThan(started.duration(to: .now), .seconds(1))
        await task.value
        XCTAssertEqual(cleanup.candidates.count, 5000)
    }

    func testClockChangesAndRestoredFilesInvalidatePriorEvidence() async throws {
        let cleanup = try makeCleanup(count: 1)
        let now = Date()
        await cleanup.refresh(now: now.addingTimeInterval(-172800))
        let row = try XCTUnwrap(cleanup.candidates.first)
        XCTAssertTrue(cleanup.ledger.due(row, days: 1, now: now))
        cleanup.ledger.resetAfterClockChange()
        XCTAssertFalse(cleanup.ledger.due(row, days: 1, now: now))
        cleanup.observe(row, status: .init())
        XCTAssertTrue(cleanup.candidates.isEmpty)
        cleanup.schedule.configure(days: 1, minute: 90, now: now)
        for zone in ["Asia/Shanghai", "America/Los_Angeles"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let next = try XCTUnwrap(cleanup.schedule.nextTime(after: now, calendar: calendar))
            XCTAssertGreaterThan(next, now)
            XCTAssertEqual(calendar.component(.hour, from: next), 1)
            XCTAssertEqual(calendar.component(.minute, from: next), 30)
        }
    }

    func testScheduleRestartsAndCatchesUpOnlyOnce() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let cleanup = try makeCleanup(count: 0, defaults: defaults)
        let schedule = cleanup.schedule
        XCTAssertEqual(schedule.days, 0)
        XCTAssertEqual(schedule.minute, 540)
        let now = Date()
        schedule.configure(days: 7, minute: 765, now: now.addingTimeInterval(-4 * 86400))
        let resumed = CleanupSchedule(defaults: defaults)
        XCTAssertTrue(resumed.shouldRun(at: now))
        XCTAssertEqual(resumed.minute, 765)
        resumed.start(cleanup)
        defer { resumed.stop() }
        XCTAssertFalse(resumed.shouldRun(at: now))
        XCTAssertFalse(CleanupSchedule(defaults: defaults).shouldRun(at: now))
        resumed.configure(days: 0, minute: 765)
        XCTAssertNil(resumed.next)
        XCTAssertFalse(resumed.shouldRun(at: .distantFuture))
    }
}
