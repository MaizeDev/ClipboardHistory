import AppKit
import SwiftUI

struct HistoryStorageSettings: View {
    let manager: HistoryManager
    @State private var backupCount = 0
    @State private var openFailed = false
    @State private var legacyURL: URL?

    var body: some View {
        Section {
            if manager.limitRecoveryPending { Text(LegacyImportError.pending.localizedDescription) }
            if let storeURL = manager.storeURL {
                folderRow("历史数据库", folder: storeURL.deletingLastPathComponent())
            } else {
                Label("本次历史仅保存在内存中，退出后会消失。", systemImage: "exclamationmark.triangle")
            }
            if backupCount > 0 {
                folderRow("自动备份（\(backupCount) 份）", folder: StoreBackup.backupsDirectory)
            } else {
                LabeledContent("自动备份", value: "暂无备份")
            }
        } header: { Text("本机存储") } footer: {
            Text("迁移、数据库升级或恢复时最多保留 \(StoreBackup.maximumBackupCount) 份备份。备份可能包含已删除的内容。请勿直接移动或替换数据库文件。")
        }
        .task {
            guard manager.initialLoadSucceeded, manager.storeURL != nil else { return }
            let url = LegacyHistoryImport.source
            legacyURL = await LegacyHistoryImport.recognized(url) ? url : nil
        }
        .onAppear { backupCount = StoreBackup.backupCount() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            backupCount = StoreBackup.backupCount()
        }
        .alert("无法打开文件夹", isPresented: $openFailed) {
            Button("好") {}
        }
        if let legacyURL {
            LegacyImportSettings(manager: manager, source: legacyURL)
        }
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
