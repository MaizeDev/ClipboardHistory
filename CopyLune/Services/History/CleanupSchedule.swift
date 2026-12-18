import AppKit
import Observation

@Observable @MainActor
final class CleanupSchedule {
    private(set) var days: Int
    private(set) var minute: Int
    private(set) var lastResult: String?
    private(set) var next: Date?
    private var lastRun: Date?
    private let defaults: UserDefaults?
    @ObservationIgnored private weak var cleanup: InvalidCleanup?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        let saved = defaults?.integer(forKey: "invalidDays") ?? 0
        days = AppPreferences.retentionDayOptions.contains(saved) ? saved : 0
        let minutes = defaults?.object(forKey: "invalidMinute") as? Int ?? 540
        minute = (0..<1440).contains(minutes) ? minutes : 540
        lastResult = defaults?.string(forKey: "invalidLastResult")
        lastRun = defaults?.object(forKey: "invalidLastRun") as? Date
        next = defaults?.object(forKey: "invalidNext") as? Date
    }

    func start(_ service: InvalidCleanup) {
        guard service.available else { return }
        cleanup = service
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
                               (NotificationCenter.default, .NSSystemClockDidChange),
                               (NotificationCenter.default, .NSSystemTimeZoneDidChange)] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if name == .NSSystemClockDidChange {
                        self?.running?.cancel()
                        self?.cleanup?.ledger.resetAfterClockChange()
                    }
                    self?.resume()
                }
            }
            observers.append((center, observer))
        }
        resume()
    }

    func stop() {
        timer?.invalidate()
        running?.cancel()
        for (center, observer) in observers { center.removeObserver(observer) }
        observers.removeAll()
        cleanup = nil
    }

    func configure(days: Int, minute: Int, now: Date = .now) {
        guard AppPreferences.retentionDayOptions.contains(days), (0..<1440).contains(minute) else { return }
        running?.cancel()
        self.days = days
        self.minute = minute
        defaults?.set(days, forKey: "invalidDays")
        defaults?.set(minute, forKey: "invalidMinute")
        arm(after: now)
    }

    func nextTime(after now: Date, calendar: Calendar = .current) -> Date? {
        guard days > 0 else { return nil }
        let components = DateComponents(hour: minute / 60, minute: minute % 60)
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
    }

    private func arm(after now: Date) {
        timer?.invalidate()
        next = nextTime(after: now)
        defaults?.set(next, forKey: "invalidNext")
        guard let next, cleanup != nil else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func shouldRun(at now: Date, calendar: Calendar = .current) -> Bool {
        guard days > 0, let next, next <= now else { return false }
        guard let lastRun else { return true }
        return lastRun < now && !calendar.isDate(lastRun, inSameDayAs: now)
    }

    private func resume() {
        let now = Date()
        guard let cleanup, shouldRun(at: now) else { arm(after: now); return }
        // Reserve the day before awaiting IO, so concurrent wake/time notifications coalesce.
        lastRun = now
        defaults?.set(now, forKey: "invalidLastRun")
        arm(after: now)
        running = Task { [weak self] in
            await self?.run(cleanup, at: now)
        }
    }

    func run(_ cleanup: InvalidCleanup, at now: Date) async {
        guard days > 0, cleanup.available else { return }
        await cleanup.refresh(now: now)
        guard !Task.isCancelled, days > 0 else { return }
        let due = cleanup.candidates.filter { cleanup.ledger.due($0, days: days, now: now) }
        let result: String
        if due.isEmpty {
            result = "没有到期的记录。"
        } else if cleanup.deleting {
            result = "正在手动清理，本次跳过。"
        } else {
            await cleanup.remove(due, dueDays: days, now: now)
            guard !Task.isCancelled else { return }
            result = cleanup.message ?? "本次未清理。"
        }
        let skipped = cleanup.uncertainCount > 0 ? "另有 \(cleanup.uncertainCount) 条暂无法确认。" : ""
        lastResult = now.formatted(date: .abbreviated, time: .shortened) + " · " + result + skipped
        defaults?.set(lastResult, forKey: "invalidLastResult")
    }
}
