import Foundation
import Observation

@MainActor @Observable
final class InvalidCleanup {
    let manager: HistoryManager
    var available: Bool { manager.initialLoadSucceeded }
    private(set) var candidates: [HistoryRow] = []
    private(set) var uncertainCount = 0
    private(set) var checking = false
    private(set) var deleting = false
    private(set) var hasChecked = false
    private(set) var message: String?
    @ObservationIgnored private var scan: Task<Void, Never>?

    let ledger: InvalidAgeLedger
    let schedule: CleanupSchedule

    init(manager: HistoryManager, defaults: UserDefaults? = nil) {
        ledger = InvalidAgeLedger(defaults: defaults)
        schedule = CleanupSchedule(defaults: defaults)
        self.manager = manager
        if available { ledger.reconcile(manager.store.rows, now: .now) }
        manager.store.onChange = { [weak self] ids in
            guard let self else { return }
            candidates.removeAll { ids.contains($0.id) }
            ledger.reset(ids)
            ledger.save()
        }
    }

    func inspect(_ row: HistoryRow) async -> FileAvailability? {
        guard available, row.type == .fileURL, !manager.isSavingCopy(row) else { return nil }
        let status = await FileInspector.check([row], timeout: 3)[row.id]
        guard !Task.isCancelled, !manager.isSavingCopy(row),
              manager.store.rows.contains(row) else { return nil }
        observe(row, status: status)
        return status
    }

    func observe(_ row: HistoryRow, status: FileAvailability?) {
        guard available, row.type == .fileURL, manager.store.rows.contains(row) else { return }
        let invalid = status?.isInvalid == true && !manager.isSavingCopy(row)
        if !invalid { candidates.removeAll { $0.id == row.id } }
        ledger.update(row, invalid: invalid, now: .now)
        ledger.save()
    }

    func refresh(now: Date = .now) async {
        guard available else { return }
        if let scan { await scan.value; return }
        checking = true
        let rows = manager.store.rows.filter { $0.canBeInvalid && !$0.isProtected && !manager.isSavingCopy($0) }
        let task = Task {
            let results = await FileInspector.check(rows)
            let current = Dictionary(uniqueKeysWithValues: manager.store.rows.map { ($0.id, $0) })
            var unknown = 0
            candidates = rows.filter { row in
                guard current[row.id] == row, !manager.isSavingCopy(row) else { return false }
                guard let status = results[row.id], status.uncertain.isEmpty else {
                    unknown += 1
                    return false
                }
                return status.isInvalid
            }
            let invalid = Set(candidates.map(\.id))
            for row in rows where current[row.id] == row {
                ledger.update(row, invalid: invalid.contains(row.id), now: now)
            }
            ledger.save()
            uncertainCount = unknown
            hasChecked = true
            checking = false
            scan = nil
        }
        scan = task
        await task.value
    }

    /// The frozen selection may shrink during revalidation. It must never grow.
    @discardableResult
    func remove(_ selection: [HistoryRow], single: Bool = false,
                dueDays: Int? = nil, now: Date = .now, stillAllowed: () -> Bool = { true }) async -> HistoryItemSnapshot? {
        guard available, !deleting, !selection.isEmpty, !single || selection.count == 1 else { return nil }
        deleting = true
        defer { deleting = false }
        let checks = await FileInspector.check(selection)
        guard !Task.isCancelled, stillAllowed() else { return nil }
        let valid = selection.filter { row in
            guard checks[row.id]?.isInvalid == true else { ledger.reset([row.id]); return false }
            return dueDays.map { ledger.due(row, days: $0, now: now) } ?? true
        }
        ledger.save()
        do {
            let (count, snapshot) = try manager.deleteInvalid(valid, single: single)
            message = "已清理 \(count) 条，跳过 \(selection.count - count) 条。"
            let checked = Set(selection.map(\.id))
            candidates.removeAll { checked.contains($0.id) }
            return snapshot
        } catch {
            message = "清理失败，未保存更改。请检查磁盘空间后重试。"
            return nil
        }
    }
}
