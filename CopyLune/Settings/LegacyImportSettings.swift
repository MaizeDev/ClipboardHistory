import AppKit
import SwiftUI

struct LegacyImportSettings: View {
    let manager: HistoryManager
    let source: URL
    @State private var review: LegacyImportReview?
    @State private var selectedLimit = 0
    @State private var confirming = false
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Section {
            LabeledContent("旧版剪贴板记录") {
                if importing { ProgressView().controlSize(.small) }
                Button("导入记录…") { confirming = true }.disabled(importing)
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        } footer: {
            Text("发现旧版 ClipboardHistory 单独保存的记录。导入前请退出其他版本。清空当前历史或删除备份不会影响旧版记录。")
        }
        .alert("要导入旧版的剪贴板记录吗？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("导入") { startImport() }
        } message: {
            Text("新记录会添加到当前历史中，重复记录会跳过。旧版记录会保留。你在当前版本中删除过的内容可能会重新出现。")
        }
        .sheet(item: $review) { batch in
            let options = batch.options(from: AppPreferences.historyCountOptions)
            VStack(alignment: .leading, spacing: 16) {
                Text("导入将超过保留上限").font(.headline)
                Text("当前上限为 \(batch.limit) 条。去重后共有 \(batch.count) 条普通记录，超出 \(batch.count - batch.limit) 条。固定和收藏不计入上限。")
                if options.isEmpty {
                    Text("最多只能保留 \(AppPreferences.historyCountOptions.max() ?? 0) 条普通记录。当前和旧版的记录均未修改，请先管理历史记录。")
                    HStack { Spacer(); Button("返回管理") { review = nil }.keyboardShortcut(.cancelAction) }
                } else {
                    Picker("新的保留上限", selection: $selectedLimit) {
                        ForEach(options, id: \.self) { Text("\($0) 条").tag($0) }
                    }
                    Text("此设置将长期生效，今后超过上限会自动删除最旧的普通记录。")
                        .foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("取消") { review = nil }.keyboardShortcut(.cancelAction)
                        Button("调整上限并导入") {
                            review = nil
                            startImport(approval: (batch, selectedLimit))
                        }.keyboardShortcut(.defaultAction).disabled(importing || !options.contains(selectedLimit))
                    }
                }
            }.padding(24).frame(width: 420).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func onlyRunningVersion() -> Bool {
        guard let id = Bundle.main.bundleIdentifier,
              !NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
                  $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
              }) else { return false }
        return true
    }

    private func startImport(approval: (LegacyImportReview, Int)? = nil) {
        guard !importing else { return }
        guard onlyRunningVersion() else {
            message = "请先退出其他正在运行的 CopyLune 或 ClipboardHistory。"
            return
        }
        importing = true
        message = nil
        Task {
            defer { importing = false }
            do {
                let count = try await manager.importLegacyHistory(from: source, approval: approval, canImport: onlyRunningVersion)
                message = count == 0 ? "没有需要导入的新记录。" : "已导入 \(count) 条记录，旧版记录已保留。"
            } catch where StorageUsage.isOutOfSpace(error) {
                message = "磁盘空间不足，未能导入。请腾出空间后重试。"
            } catch LegacyImportError.limit(let batch) {
                selectedLimit = batch.options(from: AppPreferences.historyCountOptions).first ?? 0
                review = batch
            } catch let error as LegacyImportError {
                message = error.errorDescription
            } catch {
                message = "未能导入，请检查磁盘空间并重试。旧版记录已保留。"
            }
        }
    }
}
