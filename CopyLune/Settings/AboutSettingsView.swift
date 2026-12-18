import SwiftUI

struct AboutSettingsView: View {
    @Bindable var updates: SoftwareUpdateChecker
    let appIcon: AppIcon
    private let project = SoftwareUpdateChecker.project
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: appIcon.image ?? NSApp.applicationIconImage)
                    .resizable().frame(width: 76, height: 76).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("贴月 CopyLune").font(.title.bold())
                    Text("剪贴板管理器").foregroundStyle(.secondary)
                    Text("版本 \(updates.currentVersion)（\(build)）")
                        .foregroundStyle(.secondary).textSelection(.enabled)
                    Text(verbatim: (Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(Bundle.main.bundlePath).textSelection(.enabled)
                }
            }
            .padding(.vertical, 4)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("软件更新").fontWeight(.medium)
                    updateStatus.font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                updateAction
            }
            .padding(.vertical, 4)
            .alert("更新已下载，安装并重启 CopyLune？", isPresented: $updates.showRestartPrompt) {
                Button("稍后", role: .cancel) {}
                Button("安装并重启", action: updates.installAndRestart)
            } message: {
                Text("安装时会短暂中断记录。选择稍后，可在退出应用前回到“关于”继续安装。")
            }
            transferDetails
        }

        Section {
            Toggle("每天自动检查更新", isOn: Binding(
                get: { updates.schedule.enabled },
                set: { updates.schedule.configure(enabled: $0, minute: updates.schedule.minute) }
            ))
            if updates.schedule.enabled {
                DatePicker("检查时间", selection: checkTime, displayedComponents: .hourAndMinute)
            }
        } footer: {
            Text("发现新版时，菜单栏图标旁会显示 ↑。右键点按图标查看更新。")
        }

        Section {
            projectLink("项目主页", icon: "chevron.left.forwardslash.chevron.right", path: "")
            projectLink("版本记录", icon: "clock.arrow.circlepath", path: "releases")
            projectLink("反馈问题", icon: "bubble.left.and.bubble.right", path: "issues")
            projectLink("隐私说明", icon: "hand.raised", path: "blob/main/PRIVACY.md")
        } header: {
            Text("项目与支持")
        } footer: {
            HStack {
                Text("© 2026 CopyLune contributors")
                Spacer()
                Link("MIT 许可证", destination: project.appending(path: "blob/main/LICENSE"))
            }
        }
    }

    private var checkTime: Binding<Date> {
        Binding {
            let minute = updates.schedule.minute
            return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let calendar = Calendar.current
            let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
            updates.schedule.configure(enabled: true, minute: minute)
        }
    }

    @ViewBuilder private var transferDetails: some View {
        if let package = updates.package, updates.transfer != .installing {
            if package.requiresManualInstall {
                Label("此旧版缺少完整的应用资源签名，仅支持手动安装。安装后将失去应用内更新和首次记录确认。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if updates.transfer == .ready {
                    Text("请先在 Finder 中打开 DMG，再退出应用并拖动安装。退出时会移除临时下载。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            } else if updates.transfer == .idle || isDownloading {
                Toggle("本次下载完成后自动安装并重启应用", isOn: $updates.automaticRestart)
                    .toggleStyle(.checkbox)
            }
            if let issue = updates.issue {
                Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            if case let .available(_, page) = updates.state {
                HStack {
                    Link("查看发布说明与手动下载", destination: page)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: package.size, countStyle: .file))
                        .foregroundStyle(.secondary)
                }.font(.callout)
            }
        }
    }

    private var isDownloading: Bool {
        if case .downloading = updates.transfer { return true }
        return false
    }

    @ViewBuilder private var updateStatus: some View {
        switch updates.transfer {
        case .downloading(let progress):
            HStack {
                ProgressView(value: progress).progressViewStyle(.linear)
                Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
        case .ready:
            Text("\(updates.package?.version ?? "") 安装包校验通过")
        case .recoveryRequired:
            Text("请手动恢复应用备份")
        case .installing:
            Text("正在验证应用并安装，请稍候…")
        case .idle:
            switch updates.state {
            case .idle:
                Text("从 GitHub 检查最新正式版。")
            case .checking:
                Text("正在检查最新正式版…")
            case .upToDate:
                Label("已是最新版本", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case let .available(version, _):
                Label("发现新版本 \(version)", systemImage: "arrow.down.circle.fill").foregroundStyle(.tint)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
            }
        }
    }

    @ViewBuilder private var updateAction: some View {
        switch updates.transfer {
        case .downloading:
            Button("取消下载", action: updates.cancelDownload)
        case .ready:
            Button("移除下载", action: updates.discard)
            if let image = updates.manualImage {
                Button("在 Finder 中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([image])
                }.buttonStyle(.borderedProminent)
            } else {
                Button("安装并重启", action: updates.installAndRestart).buttonStyle(.borderedProminent)
            }
        case .recoveryRequired:
            EmptyView()
        case .installing:
            ProgressView().controlSize(.small)
        case .idle:
            if case let .available(_, page) = updates.state {
                Button("重新检查", systemImage: "arrow.clockwise", action: checkForUpdates)
                    .labelStyle(.iconOnly).buttonStyle(.borderless).help("重新检查")
                if let package = updates.package {
                    Button(package.requiresManualInstall ? "下载安装包" : "更新") { updates.download() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Link("手动下载…", destination: page).buttonStyle(.borderedProminent)
                }
            } else {
                if updates.state == .checking { ProgressView().controlSize(.small) }
                Button("检查更新", action: checkForUpdates)
                    .buttonStyle(.borderedProminent).disabled(updates.state == .checking)
            }
        }
    }

    private func checkForUpdates() {
        Task { await updates.check() }
    }

    private func projectLink(_ title: String, icon: String, path: String) -> some View {
        Link(destination: project.appending(path: path)) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
                Text(title)
                Spacer()
                Image(systemName: "arrow.up.right").font(.callout).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
