import Foundation
import CryptoKit
import SwiftData

enum LegacyImportError: LocalizedError {
    case unavailable, changed, expired, pins, limit(LegacyImportReview), pending

    var errorDescription: String? {
        switch self {
        case .unavailable: "无法验证旧版历史，请保留原文件。"
        case .changed: "历史或保留策略已变化，请重新确认导入。"
        case .expired: "旧库有超出保留期限的记录，请先调整自动删除设置。"
        case .pins: "导入后会超过 3 条固定记录，请先减少固定记录。"
        case .limit: "导入后将超过普通记录上限。"
        case .pending: "保留设置未能保存，已暂停自动清理。请检查磁盘空间并重启。"
        }
    }
}

enum HistoryRetention {
    static let countOptions = [
        5, 10, 25, 50,
        100, 250, 500, 1_000, 2_000, 5_000
    ]
}

struct LegacyImportReview: Equatable, Identifiable {
    var id: Int { revision }
    let revision: Int
    let limit: Int
    let days: Int
    let count: Int
    let fingerprint: Data

    func options(from presets: [Int]) -> [Int] { presets.filter { $0 >= count } }
}

/// 在一次 SwiftData 保存前写入。重启时用该批次的新 ID 判断事务是否已提交。
struct PendingImportLimit: Codable {
    let insertedID: UUID
    let limit: Int

    static func url(for store: URL) -> URL { store.appendingPathExtension("pending-limit") }

    func stage(for store: URL) throws {
        try JSONEncoder().encode(self).write(to: Self.url(for: store), options: .atomic)
    }
}

enum LegacyHistoryImport {
    static func batch(copy: URL, rows: [HistoryRow], revision: Int, limit: Int, days: Int) throws
        -> (items: [HistoryItemSnapshot], review: LegacyImportReview) {
        let old = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: copy))
        let descriptor = FetchDescriptor<HistoryItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        var ids = Set(rows.map(\.id))
        var hashes = Set(rows.map(\.contentHash))
        let additions = try old.mainContext.fetch(descriptor).filter { item in
            guard !ids.contains(item.id), !hashes.contains(item.contentHash) else { return false }
            ids.insert(item.id)
            hashes.insert(item.contentHash)
            return true
        }
        let cutoff = HistoryManager.retentionCutoff(days: days)
        var count = rows.count { !$0.isProtected }
        var pins = rows.count { $0.isPinned }
        for item in additions {
            if item.isPinned { pins += 1 }
            if !item.isPinned && !item.isFavorite {
                count += 1
                if days > 0 && item.timestamp < cutoff { throw LegacyImportError.expired }
            }
        }
        guard pins <= HistoryManager.maximumPinnedItemCount else { throw LegacyImportError.pins }

        var digest = SHA256()
        let items = try additions.map { item in
            guard item.type != .unknown,
                  item.contentHash == HistoryItem.generateContentHash(data: item.contentData, type: item.type)
            else { throw LegacyImportError.unavailable }
            let snapshot = HistoryItemSnapshot(item: item)
            digest.update(data: try PropertyListEncoder().encode(snapshot))
            return snapshot
        }
        return (items, LegacyImportReview(revision: revision, limit: limit, days: days,
                                          count: count, fingerprint: Data(digest.finalize())))
    }

    static var source: URL { ModelConfiguration(schema: Schema([HistoryItem.self])).url }

    @concurrent static func recognized(_ source: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: source.path) else { return false }
        return (try? HistoryStoreLocation.belongsToHistory(source, root: FileManager.default.temporaryDirectory)) == true
    }

    /// 旧版在迁移后可能重新创建同名文件。仅在用户确认后复制完整文件组。
    @concurrent static func verifiedCopy(of source: URL, destination: URL) async throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            guard try HistoryStoreLocation.belongsToHistory(source, root: folder) else { throw LegacyImportError.unavailable }
            try StoreBackup.copyVerified(source, to: folder)
            try StorageUsage.requireSpace(at: destination.deletingLastPathComponent(),
                                          bytes: 2 * StorageUsage.storeBytes(source))
            guard HistoryStoreLocation.isHistoryCopy(folder.appendingPathComponent(source.lastPathComponent)) else {
                throw LegacyImportError.unavailable
            }
            try Task.checkCancellation()
            return folder
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
