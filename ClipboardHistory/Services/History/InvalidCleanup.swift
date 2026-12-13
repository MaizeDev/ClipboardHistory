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

    init(manager: HistoryManager) {
        self.manager = manager
        manager.store.onChange = { [weak self] ids in
            guard let self else { return }
            candidates.removeAll { ids.contains($0.id) }
        }
    }

    func inspect(_ row: HistoryRow) async -> FileAvailability? {
        guard available, row.type == .fileURL, !manager.isSavingCopy(row) else { return nil }
        let status = await FileInspector.check([row], timeout: 3)[row.id]
        guard !Task.isCancelled, !manager.isSavingCopy(row),
              manager.store.rows.contains(row) else { return nil }
        return status
    }

    func refresh() async {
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
                stillAllowed: () -> Bool = { true }) async -> HistoryItemSnapshot? {
        guard available, !deleting, !selection.isEmpty, !single || selection.count == 1 else { return nil }
        deleting = true
        defer { deleting = false }
        let checks = await FileInspector.check(selection)
        guard !Task.isCancelled, stillAllowed() else { return nil }
        let valid = selection.filter { checks[$0.id]?.isInvalid == true }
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
