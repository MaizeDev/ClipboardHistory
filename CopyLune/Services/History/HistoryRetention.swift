import Foundation

enum HistoryRetention {
    static let countOptions = [
        5, 10, 25, 50,
        100, 250, 500, 1_000, 2_000, 5_000
    ]
    /// “自动删除超过 N 天的记录”的分界时间。早于它的普通记录会被删除。
    /// 设置页统计“将删除多少条”时也用这个方法，保证两边一致。
    static func cutoff(
        days: Int,
        now: Date = .now
    ) -> Date {
        now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
    }

    static func ordinaryCount(_ rows: [HistoryRow]) -> Int {
        rows.count { !$0.isProtected }
    }

    static func expiredCount(_ rows: [HistoryRow], days: Int) -> Int {
        guard days > 0 else { return 0 }
        let date = cutoff(days: days)
        return rows.count { !$0.isProtected && $0.timestamp < date }
    }

    static func excess(total: Int, limit: Int) -> Int {
        limit < 0 ? 0 : max(0, total - limit)
    }
}
