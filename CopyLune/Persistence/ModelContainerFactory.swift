//
//  ModelContainerFactory.swift
//  CopyLune
//

import Foundation
import OSLog
import SwiftData

private let factoryLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "CopyLune",
    category: "ModelContainer"
)

/// 创建数据库容器，并在出问题时尽量保住用户的数据。
///
/// 1. 数据库结构的版本发生变化时，先备份再打开；
/// 2. 原来的数据库打不开时，把它整体移到备份文件夹（不删除），再新建一个空的；
/// 3. 连新数据库也建不了时，退回到只存在内存里的数据库，App 仍然可以运行；
/// 4. 出现 2、3 时，把问题记录下来，由 App 在启动后告诉用户。
enum ModelContainerFactory {

    struct Outcome {
        let container: ModelContainer
        let issue: PersistenceIssue?
    }

    /// 数据库结构的版本号。
    /// 每次修改 `@Model` 的结构（增加、删除、修改属性或模型）时，把它加一。
    /// 版本变化后的第一次启动，会在打开数据库之前先做一次完整备份。
    ///
    /// 版本 2：`HistoryItem` 新增 `formatsData`（附加保存的剪贴板格式）。
    /// 版本 3：可重建的链接标记与文件副本索引，共用一次备份。
    static let currentSchemaVersion = 3

    private static let schemaVersionKey = "storeSchemaVersion"

    /// 整个 App 只创建一次。
    static let outcome: Outcome = make()

    // MARK: - Creation

    private static func make() -> Outcome {
        let schema = Schema([HistoryItem.self])
        let storeURL: URL
        do {
            storeURL = try prepareStore(
                legacy: ModelConfiguration(schema: schema).url,
                root: StoreBackup.backupsDirectory.deletingLastPathComponent(), defaults: .standard
            )
        } catch where StorageUsage.isOutOfSpace(error) {
            return temporaryStore(schema: schema, errorDescription: "磁盘空间不足，原库已保留。请腾出空间后重启。")
        } catch {
            return temporaryStore(schema: schema, errorDescription: "数据库备份未完成，请保留原文件并重启重试。")
        }

        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: storeURL)]
            )

            UserDefaults.standard.set(
                currentSchemaVersion,
                forKey: schemaVersionKey
            )

            return Outcome(container: container, issue: nil)
        } catch {
            factoryLogger.error(
                "无法打开历史数据库：\(error.localizedDescription, privacy: .private)"
            )

            if StorageUsage.isOutOfSpace(error) {
                return temporaryStore(schema: schema, errorDescription: "磁盘空间不足，请腾出空间后重启。")
            }
            // SwiftData may omit the underlying SQLite error. Never archive the live
            // store as unreadable if there is no space to create a replacement.
            do { try StorageUsage.requireSpace(at: storeURL.deletingLastPathComponent(), bytes: 0) }
            catch { return temporaryStore(schema: schema, errorDescription: "无法确认有足够可用空间，已保留原库。请检查磁盘后重启。") }
            return recover(
                schema: schema,
                storeURL: storeURL,
                originalError: error
            )
        }
    }

    // MARK: - Backup

    static func prepareStore(legacy: URL, root: URL, defaults: UserDefaults) throws -> URL {
        var migrationArchive: URL?
        let store = try HistoryStoreLocation.prepare(legacy: legacy, root: root, defaults: defaults) {
            migrationArchive = $0
        }
        let previousVersion = defaults.object(forKey: schemaVersionKey) as? Int ?? 1
        guard previousVersion != currentSchemaVersion, StoreBackup.storeExists(at: store) else { return store }

        // Reuse only this migration's archive, and only if the whole file group still matches.
        if let migrationArchive, (try? StoreBackup.matches(store, in: migrationArchive)) == true { return store }
        try StorageUsage.requireSpace(at: store.deletingLastPathComponent(), bytes: 2 * StorageUsage.storeBytes(store))
        try StoreBackup.backup(storeURL: store, label: "schema-v\(previousVersion)-to-v\(currentSchemaVersion)",
                               root: root.appendingPathComponent("Backups"))
        return store
    }

    // MARK: - Recovery

    private static func recover(
        schema: Schema,
        storeURL: URL,
        originalError: Error
    ) -> Outcome {
        let errorDescription = originalError.localizedDescription

        let backupURL: URL

        do {
            backupURL = try StoreBackup.moveAside(
                storeURL: storeURL,
                label: "unreadable"
            )
        } catch {
            factoryLogger.error(
                "移走打不开的数据库失败：\(error.localizedDescription, privacy: .private)"
            )
            return temporaryStore(schema: schema, errorDescription: "无法安全移走旧数据库。请保留原文件并重启重试。")
        }

        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [
                    ModelConfiguration(schema: schema, url: storeURL)
                ]
            )

            UserDefaults.standard.set(
                currentSchemaVersion,
                forKey: schemaVersionKey
            )

            return Outcome(
                container: container,
                issue: .recoveredWithNewStore(
                    backupURL: backupURL,
                    errorDescription: errorDescription
                )
            )
        } catch {
            factoryLogger.error(
                "无法新建历史数据库：\(error.localizedDescription, privacy: .private)"
            )
        }

        return temporaryStore(schema: schema, errorDescription: errorDescription)
    }

    private static func temporaryStore(schema: Schema, errorDescription: String) -> Outcome {
        do {
            let container = try ModelContainer(
                for: schema,
                configurations: [
                    ModelConfiguration(
                        schema: schema,
                        isStoredInMemoryOnly: true
                    )
                ]
            )

            return Outcome(
                container: container,
                issue: .temporaryStore(errorDescription: errorDescription)
            )
        } catch {
            // 连内存数据库都建不了，App 无法继续运行。
            fatalError("无法创建任何 SwiftData ModelContainer：\(error)")
        }
    }
}
