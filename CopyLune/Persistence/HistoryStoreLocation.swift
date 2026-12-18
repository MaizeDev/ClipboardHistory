import Foundation
import SQLite3

/// Only the first migration can move a legacy store.
enum HistoryStoreLocation {
    static func prepare(legacy: URL, root: URL, defaults: UserDefaults,
                        didArchive: (URL) -> Void = { _ in }) throws -> URL {
        let fm = FileManager.default
        let backups = root.appendingPathComponent("Backups")
        let folder = root.appendingPathComponent("Store")
        let target = folder.appendingPathComponent(legacy.lastPathComponent)
        let staged = root.appendingPathComponent(".verified-import")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try StoreBackup.checkForInterruptedMove(in: backups)
        if !StoreBackup.storeExists(at: target) {
            if fm.fileExists(atPath: staged.path), StoreBackup.storeExists(at: legacy) {
                // The original is still in place. Revalidate it instead of trusting a stale copy.
                guard try belongsToHistory(legacy, root: root) else { throw CocoaError(.fileWriteFileExists) }
                try fm.removeItem(at: staged)
            }
            if fm.fileExists(atPath: staged.path) {
                // Interrupted after archiving the originals but before publishing the copy.
                guard try belongsToHistory(staged.appendingPathComponent(legacy.lastPathComponent), root: root)
                else { throw CocoaError(.fileReadCorruptFile) }
                try fm.moveItem(at: staged, to: folder)
            } else if !fm.fileExists(atPath: folder.path), StoreBackup.storeExists(at: legacy) {
                if try belongsToHistory(legacy, root: root) {
                    let pending = root.appendingPathComponent(".import-" + UUID().uuidString)
                    defer { try? fm.removeItem(at: pending) }
                    try StoreBackup.copyVerified(legacy, to: pending)
                    guard try belongsToHistory(pending.appendingPathComponent(legacy.lastPathComponent), root: root)
                    else { throw CocoaError(.fileReadCorruptFile) }
                    try StorageUsage.requireSpace(at: root, bytes: 2 * StorageUsage.storeBytes(legacy))
                    try fm.moveItem(at: pending, to: staged)
                    do {
                        let archive = try StoreBackup.moveAside(storeURL: legacy, label: "legacy", root: backups)
                        didArchive(archive)
                    } catch {
                        try? fm.removeItem(at: staged)
                        throw error
                    }
                    try fm.moveItem(at: staged, to: folder)
                } else {
                    // An unrelated default.store is not evidence of an upgrade.
                    RecordingAccess.bootstrap(defaults: defaults, storeExists: false, allowVersionMarker: false)
                }
            }
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        RecordingAccess.bootstrap(defaults: defaults, storeExists: StoreBackup.storeExists(at: target))
        return target
    }

    /// Inspect a disposable copy: SQLite may create shared memory even for a read-only WAL connection.
    nonisolated static func belongsToHistory(_ url: URL, root: URL) throws -> Bool {
        try withProbe(url, root: root) { isHistoryCopy($0) } ?? false
    }

    nonisolated static func withProbe<T>(_ url: URL, root: URL, inspect: (URL) throws -> T) throws -> T? {
        let fm = FileManager.default
        let probe = root.appendingPathComponent(".probe-" + UUID().uuidString)
        try fm.createDirectory(at: probe, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: probe) }
        let copy = probe.appendingPathComponent(url.lastPathComponent)
        for suffix in ["", "-wal"] {
            let file = URL(fileURLWithPath: url.path + suffix)
            guard fm.fileExists(atPath: file.path) else { continue }
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            try fm.copyItem(at: file, to: URL(fileURLWithPath: copy.path + suffix))
        }
        return try inspect(copy)
    }

    nonisolated static func isHistoryCopy(_ copy: URL) -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
        func strings(_ sql: String) -> Set<String> {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
            var result = Set<String>()
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                if let text = sqlite3_column_text(statement, 0) { result.insert(String(cString: text)) }
                status = sqlite3_step(statement)
            }
            return status == SQLITE_DONE ? result : []
        }
        let required: Set<String> = ["ZID", "ZCONTENTDATA", "ZCONTENTTYPE", "ZCONTENTHASH", "ZTIMESTAMP",
                                     "ZSOURCEAPPNAME", "ZSOURCEBUNDLEID", "ZISPINNED"]
        let entities = strings("SELECT Z_NAME FROM Z_PRIMARYKEY")
        return entities.subtracting(["TRANSACTIONSTRING", "TRANSACTION", "CHANGE"]) == ["HistoryItem"]
            && required.isSubset(of: strings("SELECT name FROM pragma_table_info('ZHISTORYITEM')"))
    }
}
