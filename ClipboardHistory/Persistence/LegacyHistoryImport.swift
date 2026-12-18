import Foundation
import SwiftData

enum LegacyImportError: LocalizedError {
    case unavailable, changed, expired, pins, limit(Int)

    var errorDescription: String? {
        switch self {
        case .unavailable: "无法验证旧版历史，请保留原文件。"
        case .changed: "当前历史已变化，请重新导入。"
        case .expired: "旧库有超出保留期限的记录，请先调整自动删除设置。"
        case .pins: "导入后会超过 3 条固定记录，请先减少固定记录。"
        case .limit(let count): "导入后将有 \(count) 条普通记录，超过当前上限。请先调整保留条数。"
        }
    }
}

enum LegacyHistoryImport {
    static var source: URL { ModelConfiguration(schema: Schema([HistoryItem.self])).url }

    @concurrent static func recognized(_ source: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: source.path) else { return false }
        return (try? HistoryStoreLocation.belongsToHistory(source, root: FileManager.default.temporaryDirectory)) == true
    }

    /// 旧版在迁移后可能重新创建同名文件。仅在用户确认后复制完整文件组。
    @concurrent static func verifiedCopy(of source: URL) async throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            guard try HistoryStoreLocation.belongsToHistory(source, root: folder) else { throw LegacyImportError.unavailable }
            try StoreBackup.copyVerified(source, to: folder)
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
