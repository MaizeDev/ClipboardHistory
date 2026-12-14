import AppKit
import Observation

@MainActor @Observable
final class UpdateSchedule {
    private let defaults: UserDefaults?
    private(set) var enabled: Bool
    private(set) var minute: Int
    private(set) var next: Date?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    @ObservationIgnored private var check: (() -> Void)?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        enabled = defaults?.bool(forKey: "updates.daily") ?? false
        let saved = defaults?.object(forKey: "updates.minute") as? Int ?? 600
        minute = (0..<1440).contains(saved) ? saved : 600
        next = defaults?.object(forKey: "updates.next") as? Date
    }

    func start(check: @escaping () -> Void) {
        stop()
        self.check = check
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
                               (NotificationCenter.default, .NSSystemClockDidChange),
                               (NotificationCenter.default, .NSSystemTimeZoneDidChange)] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resume() }
            }
            observers.append((center, observer))
        }
        resume()
    }

    func stop() {
        timer?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        check = nil
    }

    func configure(enabled: Bool, minute: Int, now: Date = .now) {
        guard (0..<1440).contains(minute) else { return }
        self.enabled = enabled
        self.minute = minute
        defaults?.set(enabled, forKey: "updates.daily")
        defaults?.set(minute, forKey: "updates.minute")
        arm(after: now)
    }

    func resume(now: Date = .now) {
        let due = enabled && next.map { $0 <= now } == true
        arm(after: now)
        guard due, let check else { return }
        if let last = defaults?.object(forKey: "updates.lastAttempt") as? Date,
           Calendar.current.isDate(last, inSameDayAs: now) { return }
        defaults?.set(now, forKey: "updates.lastAttempt")
        check()
    }

    private func arm(after now: Date) {
        timer?.invalidate()
        let components = DateComponents(hour: minute / 60, minute: minute % 60)
        next = enabled ? Calendar.current.nextDate(after: now, matching: components, matchingPolicy: .nextTime) : nil
        defaults?.set(next, forKey: "updates.next")
        guard let next, check != nil else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.resume() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
