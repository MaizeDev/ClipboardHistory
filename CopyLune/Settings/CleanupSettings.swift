import SwiftUI

struct CleanupSettings: View {
    let cleanup: InvalidCleanup
    @State private var selection: [HistoryRow] = []
    @State private var confirming = false

    private var busy: Bool { cleanup.checking || cleanup.deleting || !cleanup.hasChecked }

    var body: some View {
        Section {
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    Text(cleanup.deleting ? "正在复查并清理…" : "正在检查…")
                } else {
                    Text("\(cleanup.candidates.count) 条可清理")
                }
                Spacer()
                Button("重新检查") { Task { await cleanup.refresh() } }
                Button(busy ? "清理…" : "清理 \(cleanup.candidates.count) 条…", role: .destructive) {
                    selection = cleanup.candidates
                    confirming = true
                }.disabled(cleanup.candidates.isEmpty)
            }
            .disabled(busy)
            if let message = cleanup.message { Text(message).foregroundStyle(.secondary) }
        } header: { Text("失效记录") } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("仅清理所有原件都已缺失且没有副本的普通文件记录。图片、部分可用、固定和收藏的记录会保留。")
                if !busy && cleanup.uncertainCount > 0 { Text("另有 \(cleanup.uncertainCount) 条暂时无法确认，已跳过。") }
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

struct AutomatedCleanupSettings: View {
    let cleanup: InvalidCleanup
    @State private var pendingDays = 0
    @State private var affected = 0
    @State private var confirming = false
    private var schedule: CleanupSchedule { cleanup.schedule }

    var body: some View {
        Section {
            Picker("自动清理失效记录", selection: Binding(get: { schedule.days }, set: propose)) {
                ForEach(AppPreferences.retentionDayOptions, id: \.self) { days in
                    Text(days == 0 ? "永不" : "失效满 \(days) 天").tag(days)
                }
            }.disabled(cleanup.checking || cleanup.deleting || !cleanup.hasChecked)
            if schedule.days > 0 {
                DatePicker("每日检查时间", selection: time, displayedComponents: .hourAndMinute)
            }
            if let result = schedule.lastResult {
                LabeledContent("上次自动检查", value: result)
            }
        } header: { Text("定时清理") } footer: {
            Text("从首次确认失效起算，恢复或无法确认时重新计时。退出期间不运行，下次启动或唤醒时最多补查一次。历史记录的条数和期限限制仍可能更早移除普通记录。")
        }
        .alert("改为失效满 \(pendingDays) 天后清理？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("更改期限") { schedule.configure(days: pendingDays, minute: schedule.minute) }
        } message: {
            Text("当前有 \(affected) 条记录已达到新期限。下次计划检查时会复查并清理，届时无法撤销。")
        }
    }

    private func propose(_ days: Int) {
        if days > 0 && (schedule.days == 0 || days < schedule.days) {
            pendingDays = days
            affected = cleanup.candidates.filter { cleanup.ledger.due($0, days: days, now: .now) }.count
            confirming = true
        } else {
            schedule.configure(days: days, minute: schedule.minute)
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: schedule.minute / 60, minute: schedule.minute % 60,
                                  second: 0, of: Date()) ?? Date()
        } set: { date in
            let calendar = Calendar.current
            let minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            schedule.configure(days: schedule.days, minute: minutes)
        }
    }
}
