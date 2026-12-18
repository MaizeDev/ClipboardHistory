import AppKit
import SwiftUI

struct LegacyImportSettings: View {
    let manager: HistoryManager
    let source: URL
    @State private var confirming = false
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Section {
            LabeledContent("检测到独立的旧版历史") {
                if importing { ProgressView().controlSize(.small) }
                Button("导入旧版历史…") { confirming = true }.disabled(importing)
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        } footer: {
            Text("请先退出其他版本。清空当前历史或备份不会删除旧版数据库。")
        }
        .alert("将旧版历史导入当前数据库？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("导入") { startImport() }
        } message: {
            Text("跳过相同内容或相同 ID 的记录，保留旧版数据库。曾在当前版本中删除的内容可能会重新出现。")
        }
    }

    private func startImport() {
        guard let id = Bundle.main.bundleIdentifier,
              !NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
                  $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
              }) else {
            message = "请先退出其他版本的 ClipboardHistory。"
            return
        }
        importing = true
        message = nil
        Task {
            defer { importing = false }
            do {
                let count = try await manager.importLegacyHistory(from: source)
                message = count == 0 ? "没有需要导入的新记录。" : "已导入 \(count) 条记录，旧版数据库仍保留。"
            } catch let error as LegacyImportError {
                message = error.errorDescription
            } catch {
                message = "未能导入，请检查磁盘空间并重试。旧版数据库仍保留。"
            }
        }
    }
}
