import SwiftUI

struct CleanupSettings: View {
    let cleanup: InvalidCleanup
    @State private var selection: [HistoryRow] = []
    @State private var confirming = false

    var body: some View {
        Section {
            HStack {
                if cleanup.checking || cleanup.deleting || !cleanup.hasChecked {
                    ProgressView().controlSize(.small)
                    Text(cleanup.deleting ? "正在复查并清理…" : "正在检查…")
                } else {
                    Text("\(cleanup.candidates.count) 条可清理")
                }
                Spacer()
                Button("重新检查") { Task { await cleanup.refresh() } }
                Button("清理 \(cleanup.candidates.count) 条…", role: .destructive) {
                    selection = cleanup.candidates
                    confirming = true
                }.disabled(cleanup.candidates.isEmpty)
            }
            .disabled(cleanup.checking || cleanup.deleting)
            if let message = cleanup.message { Text(message).foregroundStyle(.secondary) }
        } header: { Text("失效记录") } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("仅清理所有原件都已缺失且没有副本的普通文件记录。图片、部分可用、固定和收藏的记录会保留。")
                if cleanup.uncertainCount > 0 { Text("另有 \(cleanup.uncertainCount) 条暂时无法确认，已跳过。") }
            }
        }
        .task { await cleanup.refresh() }
        .alert("清理 \(selection.count) 条失效记录？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("清理 \(selection.count) 条", role: .destructive) {
                Task { [selection] in await cleanup.remove(selection) }
            }
        } message: {
            Text("将从全部历史中移除这些普通文件记录，无法撤销。不会更改文件、固定或收藏的记录及当前剪贴板。")
        }
    }
}
