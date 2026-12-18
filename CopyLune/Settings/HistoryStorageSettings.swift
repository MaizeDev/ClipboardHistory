import AppKit
import SwiftUI

struct HistoryStorageSettings: View {
    let manager: HistoryManager
    @State private var usage: StorageUsage?
    @State private var backups: [BackupIndex]?
    @State private var activation = 0
    @State private var openFailed = false
    private struct Refresh: Equatable { let activation: Int; let revision: Int }

    private func size(_ bytes: Int64?) -> String {
        guard let bytes else { return usage == nil ? "正在统计…" : "不可用" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        Section {
            if manager.limitRecoveryPending { Text(LegacyImportError.pending.localizedDescription) }
            if let storeURL = manager.storeURL {
                folderRow("历史数据库 · \(size(usage?.current))", folder: storeURL.deletingLastPathComponent())
            } else {
                Label("本次历史仅保存在内存中，退出后会消失。", systemImage: "exclamationmark.triangle")
            }
            if let count = usage?.count, count > 0 {
                folderRow("自动备份（\(count) 份）· \(size(usage?.backup))", folder: StoreBackup.backupsDirectory)
            } else {
                LabeledContent("自动备份", value: usage?.count == 0 ? "暂无备份" : size(nil))
            }
            if manager.storeURL != nil { LabeledContent("主库与备份合计", value: size(usage?.total)) }
            if usage?.recognizedLegacy == true {
                LabeledContent("旧版记录（不计入合计）", value: size(usage?.legacy))
            }
        } header: { Text("本机存储") } footer: {
            Text("容量为估算值，删除记录后数据库可能延迟缩小。迁移、数据库升级或恢复时最多保留 \(StoreBackup.maximumBackupCount) 份备份。备份可能包含已删除的内容。请勿直接移动或替换数据库文件。")
        }
        .task(id: Refresh(activation: activation, revision: manager.store.revision)) {
            let store = manager.storeURL
            if usage != nil { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            let result = await StorageUsage.measure(store: store, backups: StoreBackup.backupsDirectory,
                                                    source: LegacyHistoryImport.source)
            guard !Task.isCancelled else { return }
            usage = result
            let entries = try? await BackupIndex.scan(in: StoreBackup.backupsDirectory, rows: manager.store.rows)
            if !Task.isCancelled { backups = entries ?? [] }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            activation &+= 1
        }
        .alert("无法打开文件夹", isPresented: $openFailed) {
            Button("好") {}
        }
        BackupSettings(manager: manager, recognizedLegacy: usage?.recognizedLegacy == true, backups: backups)
    }

    private func folderRow(_ title: String, folder: URL) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(verbatim: (folder.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(folder.path).textSelection(.enabled)
            }
            Spacer()
            Button("在访达中打开") { openFailed = !NSWorkspace.shared.open(folder) }
                .fixedSize().accessibilityLabel("在访达中打开\(title)")
        }
    }
}
