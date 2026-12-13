import Foundation

/// Separate from the history schema. No paths, filenames or clipboard content in defaults.
@MainActor
final class InvalidAgeLedger {
    private struct Stamp: Codable, Equatable {
        let captured: Date
        let since: Date
    }
    private let key = "missingFileAges.v1"
    private let defaults: UserDefaults?
    private var stamps: [UUID: Stamp] = [:]
    private var dirty = false

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: key),
           let decoded = try? PropertyListDecoder().decode([UUID: Stamp].self, from: data) {
            stamps = decoded
        }
    }

    func update(_ row: HistoryRow, invalid: Bool, now: Date) {
        guard invalid, row.canBeInvalid, !row.isProtected else { reset([row.id]); return }
        if let old = stamps[row.id], old.captured == row.timestamp, old.since <= now { return }
        stamps[row.id] = Stamp(captured: row.timestamp, since: now)
        dirty = true
    }

    func reset(_ ids: Set<UUID>) {
        for id in ids where stamps.removeValue(forKey: id) != nil { dirty = true }
    }

    // A manual wall-clock jump cannot prove that a full retention interval elapsed.
    func resetAfterClockChange() {
        reset(Set(stamps.keys))
        save()
    }

    func reconcile(_ rows: [HistoryRow], now: Date) {
        let retained = Set(rows.lazy.filter { row in
            row.canBeInvalid && !row.isProtected && self.stamps[row.id]?.captured == row.timestamp
                && (self.stamps[row.id]?.since ?? .distantFuture) <= now
        }.map(\.id))
        reset(Set(stamps.keys).subtracting(retained))
        save()
    }

    func due(_ row: HistoryRow, days: Int, now: Date) -> Bool {
        guard days > 0, !row.isProtected, row.canBeInvalid,
              let stamp = stamps[row.id], stamp.captured == row.timestamp else { return false }
        return now.timeIntervalSince(stamp.since) >= Double(days) * 86_400
    }

    func save() {
        guard dirty else { return }
        defaults?.set(try? PropertyListEncoder().encode(stamps), forKey: key)
        dirty = false
    }
}
