import XCTest
@testable import ClipboardHistory

@MainActor
final class UpdateScheduleTests: XCTestCase {
    func testOptInCatchUpAndDisable() throws {
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let first = UpdateSchedule(defaults: defaults)
        XCTAssertFalse(first.enabled)
        let now = Date()
        first.configure(enabled: true, minute: 615, now: now.addingTimeInterval(-3 * 86400))
        let next = UpdateSchedule(defaults: defaults)
        var attempts = 0
        next.start { attempts += 1 }
        defer { next.stop() }
        XCTAssertEqual(next.minute, 615)
        XCTAssertEqual(attempts, 1)
        next.resume(now: now)
        XCTAssertEqual(attempts, 1)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        next.resume(now: tomorrow)
        XCTAssertEqual(attempts, 2)
        next.configure(enabled: false, minute: 615)
        next.resume(now: tomorrow.addingTimeInterval(86400))
        XCTAssertNil(next.next)
        XCTAssertEqual(attempts, 2)
    }
}
