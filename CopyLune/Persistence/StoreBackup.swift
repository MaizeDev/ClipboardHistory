//
//  StoreBackup.swift
//  CopyLune
//

import Foundation
import OSLog

private let backupLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "CopyLune",
    category: "StoreBackup"
)

/// 数据库文件的备份和恢复保护。
///
/// 备份都放在 `~/Library/Application Support/ClipboardHistory/Backups/` 下，
/// 每次一个带时间的文件夹，只保留最近几份。
/// 注意：只能在数据库还没有被打开的时候做（App 启动、创建 ModelContainer 之前）。
enum StoreBackup {

    static let maximumBackupCount = 5

    static var backupsDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            // 保留更名前的历史库和备份目录。
            .appendingPathComponent("ClipboardHistory", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    static func storeExists(at storeURL: URL) -> Bool {
        FileManager.default.fileExists(atPath: storeURL.path)
    }

    /// 当前保留的备份数量。备份文件夹下的隐藏文件不算。
    static func backupCount() -> Int {
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: backupsDirectory.path
        ) else {
            return 0
        }

        return names.filter { !$0.hasPrefix(".") }.count
    }

    /// 删除全部数据库备份。
    ///
    /// 备份里可能包含用户早已在应用内清空的剪贴板内容，因此
    /// “清空全部历史”时应当允许一并删除。返回删除的备份数量。
    @discardableResult
    static func deleteAllBackups() throws -> Int {
        let fileManager = FileManager.default
        try checkForInterruptedMove(in: backupsDirectory)

        guard fileManager.fileExists(atPath: backupsDirectory.path) else {
            return 0
        }

        let names = try fileManager.contentsOfDirectory(
            atPath: backupsDirectory.path
        )
        .filter { !$0.hasPrefix(".") }

        try fileManager.removeItem(at: backupsDirectory)

        backupLogger.info("已删除全部数据库备份，共 \(names.count) 份")

        return names.count
    }

    /// 复制一份数据库的完整备份（数据库文件、-wal、-shm，以及外部存储的大文件目录）。
    @discardableResult
    static func backup(storeURL: URL, label: String, root: URL = backupsDirectory,
                       availableBytes: Int64? = nil) throws -> URL {
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".pending-" + UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        try copyVerified(storeURL, to: staging, availableBytes: availableBytes)
        let destination = backupURL(label: label, root: root)
        try fm.moveItem(at: staging, to: destination)
        pruneOldBackups(in: root, keeping: destination)
        backupLogger.info("历史数据库备份已核对完成")
        return destination
    }

    nonisolated static func copyVerified(_ storeURL: URL, to staging: URL, availableBytes: Int64? = nil) throws {
        let fm = FileManager.default
        let files = try relatedItems(of: storeURL)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try StorageUsage.requireSpace(at: staging, bytes: StorageUsage.storeBytes(storeURL), available: availableBytes)
        for file in files {
            try fm.copyItem(at: file, to: staging.appendingPathComponent(file.lastPathComponent))
        }
        guard try relatedItems(of: storeURL) == files, try matches(storeURL, in: staging)
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    nonisolated static func matches(_ store: URL, in folder: URL) throws -> Bool {
        let original = try relatedItems(of: store)
        let copy = try relatedItems(of: folder.appendingPathComponent(store.lastPathComponent))
        return original.map(\.lastPathComponent) == copy.map(\.lastPathComponent) && zip(original, copy).allSatisfy {
            FileManager.default.contentsEqual(atPath: $0.path, andPath: $1.path)
        }
    }

    /// 把打不开的数据库整体移走（不删除），让 App 可以新建一个空的数据库。
    @discardableResult
    static func moveAside(
        storeURL: URL,
        label: String,
        root: URL = backupsDirectory,
        move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
    ) throws -> URL {
        let fm = FileManager.default
        let files = try relatedItems(of: storeURL)
        let staging = root.appendingPathComponent(".moving-" + UUID().uuidString)
        let destination = backupURL(label: label, root: root)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        var moved: [URL] = []
        do {
            for file in files {
                try move(file, staging.appendingPathComponent(file.lastPathComponent))
                moved.append(file)
            }
            guard try relatedItems(of: staging.appendingPathComponent(storeURL.lastPathComponent)).map(\.lastPathComponent)
                    == files.map(\.lastPathComponent) else { throw CocoaError(.fileReadCorruptFile) }
            try fm.moveItem(at: staging, to: destination)
        } catch {
            for file in moved.reversed() {
                try? fm.moveItem(at: staging.appendingPathComponent(file.lastPathComponent), to: file)
            }
            // 回滚不完整时保留现场，后续启动不得把它当作一次新安装。
            if try fm.contentsOfDirectory(atPath: staging.path).isEmpty { try fm.removeItem(at: staging) }
            throw error
        }
        pruneOldBackups(in: root, keeping: destination)
        backupLogger.info("历史数据库已移入备份目录")
        return destination
    }

    static func checkForInterruptedMove(in root: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return }
        if try fm.contentsOfDirectory(atPath: root.path).contains(where: { $0.hasPrefix(".moving-") }) {
            throw CocoaError(.fileWriteFileExists)
        }
    }

    // MARK: - Private

    /// 和数据库相关的所有文件：
    /// `default.store`、`default.store-wal`、`default.store-shm`，
    /// 以及外部存储目录 `.default_SUPPORT`（如果存在）。
    nonisolated static func relatedItems(of storeURL: URL) throws -> [URL] {
        let directory = storeURL.deletingLastPathComponent()
        let storeName = storeURL.lastPathComponent
        let supportName = "."
            + storeURL.deletingPathExtension().lastPathComponent
            + "_SUPPORT"

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let allowed = [storeName + "-wal", storeName + "-shm", storeName + "-journal", supportName, storeName]
        guard names.contains(storeName) else { throw CocoaError(.fileNoSuchFile) }
        return try allowed.filter(names.contains).map { name in
            let url = directory.appendingPathComponent(name)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isSymbolicLink != true, name == supportName ? values.isDirectory == true : values.isRegularFile == true,
                  name != storeName || (values.fileSize ?? 0) > 0 else { throw CocoaError(.fileReadCorruptFile) }
            return url
        }
    }

    private static func backupURL(label: String, root: URL) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmssSSS"
        return root.appendingPathComponent("\(formatter.string(from: Date()))-\(label)-\(UUID())", isDirectory: true)
    }

    /// 只保留最近 `maximumBackupCount` 份备份。
    /// 文件夹名以时间开头，按名字排序就是按时间排序。
    private static func pruneOldBackups(in root: URL, keeping latest: URL) {
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: root.path
        ) else {
            return
        }

        let sortedNames = names
            .filter { !$0.hasPrefix(".") && $0 != latest.lastPathComponent }
            .sorted(by: >)

        for name in sortedNames.dropFirst(maximumBackupCount - 1) {
            let url = root.appendingPathComponent(name)

            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                backupLogger.error(
                    "删除旧备份失败：\(error.localizedDescription, privacy: .private)"
                )
            }
        }
    }
}
