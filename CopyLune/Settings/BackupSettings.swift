import AppKit
import SwiftUI

struct BackupSettings: View {
    let manager: HistoryManager
    let recognizedLegacy: Bool
    let backups: [BackupIndex]?
    @State private var review: LegacyImportReview?
    @State private var source: URL?
    @State private var selectedLimit = 0
    @State private var busy = false
    @State private var message: String?
    @State private var expanded = false

    var body: some View {
        Section {
            LabeledContent("当前历史 · \(manager.store.rows.count) 条") {
                if busy { ProgressView().controlSize(.small) }
                Button("导入记录…", action: chooseSource)
                Button("导出备份…", action: export).disabled(manager.store.rows.isEmpty)
            }
            if recognizedLegacy {
                LabeledContent("旧版剪贴板记录") {
                    Button("检查旧版记录…") { inspect(LegacyHistoryImport.source) }
                }
            }
            if let backups, !backups.isEmpty {
                DisclosureGroup(isExpanded: $expanded) {
                    ForEach(backups) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.reason)
                                if let date = entry.date {
                                    Text(date.formatted(date: .numeric, time: .standard)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let count = entry.count {
                                Text("\(count) 条 · 可补充 \(entry.additions) 条").foregroundStyle(.secondary)
                                Button("检查…") { inspect(entry.source) }.disabled(entry.additions == 0)
                            } else {
                                Text("无法读取").foregroundStyle(.secondary)
                                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([entry.source.deletingLastPathComponent()]) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } label: {
                    let extra = backups.filter { $0.additions > 0 }.count
                    Text(extra > 0 ? "查看自动备份（\(extra) 份含其他记录）" : "查看自动备份（\(backups.count) 份）")
                }
                .onAppear { expanded = backups.contains { $0.additions > 0 } }
            } else if backups == nil {
                Text("正在检查自动备份…").foregroundStyle(.secondary)
            }
            if let message { Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        } header: { Text("备份与恢复") } footer: {
            Text("可导入 .copylune 文件或完整数据库文件夹。合并前会检查重复记录，已删除的内容可能重新出现。导出的压缩备份未加密，请保存在应用数据目录以外的安全位置。")
        }
        .disabled(busy || !manager.initialLoadSucceeded || manager.storeURL == nil || manager.limitRecoveryPending)
        .sheet(item: $review) { batch in confirmation(batch) }
    }

    private func confirmation(_ batch: LegacyImportReview) -> some View {
        let overflow = batch.count > batch.limit
        let options = batch.options(from: AppPreferences.historyCountOptions)
        return VStack(alignment: .leading, spacing: 14) {
            Text("合并到当前历史？").font(.headline)
            Text("来源共 \(batch.sourceCount) 条，将添加 \(batch.additions) 条，跳过 \(batch.sourceCount - batch.additions) 条重复记录。现有记录和源文件都会保留。")
            Text("合并可能恢复你曾经删除的内容。").foregroundStyle(.secondary)
            if overflow {
                Text("合并后共有 \(batch.count) 条普通记录，超过当前上限 \(batch.limit) 条。固定和收藏不计入上限。")
                if options.isEmpty {
                    Text("最多保留 \(AppPreferences.historyCountOptions.max() ?? 0) 条普通记录。请先管理历史记录。")
                } else {
                    Picker("新的保留上限", selection: $selectedLimit) {
                        ForEach(options, id: \.self) { Text("\($0) 条").tag($0) }
                    }
                    Text("此设置将长期生效，今后超过上限会自动删除最旧的普通记录。").foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button("取消") { review = nil }.keyboardShortcut(.cancelAction)
                Button(overflow ? "调整上限并合并" : "合并记录") {
                    review = nil
                    if let source { inspect(source, approval: (batch, selectedLimit)) }
                }.keyboardShortcut(.defaultAction).disabled(busy || (overflow && !options.contains(selectedLimit)))
            }
        }.padding(24).frame(width: 420).fixedSize(horizontal: false, vertical: true)
    }

    private func chooseSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "检查"
        panel.message = "请选择 .copylune 备份、含 default.store 的文件夹或其上级数据目录。"
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.hasDirectoryPath {
            let direct = url.appendingPathComponent("default.store")
            url = FileManager.default.fileExists(atPath: direct.path) ? direct : url.appendingPathComponent("Store/default.store")
        }
        guard ["store", HistoryArchive.suffix].contains(url.pathExtension.lowercased()),
              FileManager.default.fileExists(atPath: url.path) else {
            message = "未找到可导入的备份，请选择 .copylune 文件或完整的数据库文件夹。"
            return
        }
        inspect(url)
    }

    private func export() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "导出到此处"
        panel.message = "选择保存位置。压缩备份包含全部当前记录，未加密。"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let root = StoreBackup.backupsDirectory.deletingLastPathComponent().resolvingSymlinksInPath()
        let destination = folder.resolvingSymlinksInPath()
        guard destination.path != root.path, !destination.path.hasPrefix(root.path + "/") else {
            message = "请在应用数据目录以外保存备份，以免卸载或清理时一同删除。"
            return
        }
        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let target = destination.appendingPathComponent("CopyLune-\(stamp).copylune")
        perform {
            try await HistoryArchive.export(manager.store, to: target)
            message = "备份已导出至 \(target.path)"
        }
    }

    private func onlyRunningVersion() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
    }

    private func inspect(_ url: URL, approval: (LegacyImportReview, Int)? = nil) {
        guard onlyRunningVersion() else {
            message = "请先退出其他正在运行的 CopyLune 或 ClipboardHistory。"
            return
        }
        perform {
            if let approval {
                let count = try await manager.importLegacyHistory(from: url, approval: approval, canImport: onlyRunningVersion)
                message = "已合并 \(count) 条记录。"
            } else {
                let batch = try await manager.reviewImport(from: url)
                guard batch.additions > 0 else { message = "没有需要导入的新记录。"; return }
                selectedLimit = batch.options(from: AppPreferences.historyCountOptions).first ?? batch.limit
                source = url
                review = batch
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do { try await action() }
            catch where StorageUsage.isOutOfSpace(error) { message = "磁盘空间不足，请腾出空间后重试。" }
            catch let error as LegacyImportError { message = error.errorDescription }
            catch { message = "操作未完成，请检查文件是否完整及所在目录的读写权限。" }
        }
    }
}
