import Foundation
import SQLite3

/// Read only identifiers and hashes from a private database/WAL copy. Full validation happens on import.
nonisolated struct BackupIndex: Identifiable, Sendable {
    let source: URL
    let date: Date?
    let count: Int?
    let additions: Int
    var id: String { source.deletingLastPathComponent().lastPathComponent }
    var reason: String {
        if id.contains("-legacy-") { return "旧库迁移" }
        if id.contains("-schema-") { return "数据库升级" }
        if id.contains("-unreadable-") { return "数据库修复前" }
        return "自动备份"
    }

    static let reminderKey = "history.reviewedBackups.v1"
    static func reminder(in backups: [Self], current: Int, seen: [String]) -> Self? {
        backups.filter {
            !seen.contains($0.id) && $0.additions > 0 &&
            (current == 0 || ($0.additions >= 10 && ($0.count ?? 0) >= current * 2))
        }.max { $0.additions < $1.additions }
    }

    static func folders(in root: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard try root.resourceValues(forKeys: keys).isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
            .filter { folder in
                guard !folder.lastPathComponent.hasPrefix(".") else { return false }
                let info = try folder.resourceValues(forKeys: keys)
                return info.isDirectory == true && info.isSymbolicLink != true
            }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    @concurrent static func scan(in root: URL, rows: [HistoryRow]) async throws -> [Self] {
        let folders: [URL]
        do { folders = try Self.folders(in: root) } catch CocoaError.fileReadNoSuchFile { return [] }
        let ids = Set(rows.map { $0.id.uuidString.replacingOccurrences(of: "-", with: "") })
        let hashes = Set(rows.map(\.contentHash))
        return try folders.map { folder in
            try Task.checkCancellation()
            let url = folder.appendingPathComponent("default.store")
            let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate
            let counts = try? HistoryStoreLocation.withProbe(url, root: FileManager.default.temporaryDirectory) { copy in
                try compare(copy, ids: ids, hashes: hashes)
            }
            return Self(source: url, date: date, count: counts?.total, additions: counts?.new ?? 0)
        }
    }

    private static func compare(_ copy: URL, ids: Set<String>, hashes: Set<String>) throws -> (total: Int, new: Int) {
        var db: OpaquePointer?, statement: OpaquePointer?
        defer { sqlite3_finalize(statement); sqlite3_close(db) }
        let sql = "SELECT hex(ZID), ZCONTENTHASH FROM ZHISTORYITEM ORDER BY ZTIMESTAMP DESC"
        guard HistoryStoreLocation.isHistoryCopy(copy), sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
        var ids = ids, hashes = hashes, total = 0, new = 0
        while true {
            try Task.checkCancellation()
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return (total, new) }
            guard status == SQLITE_ROW, let rawID = sqlite3_column_text(statement, 0),
                  let rawHash = sqlite3_column_text(statement, 1) else { throw CocoaError(.fileReadCorruptFile) }
            let id = String(cString: rawID), hash = String(cString: rawHash)
            total += 1
            if ids.contains(id) || hashes.contains(hash) { continue }
            ids.insert(id)
            hashes.insert(hash)
            new += 1
        }
    }
}
