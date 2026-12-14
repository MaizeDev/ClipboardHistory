import SwiftUI

struct AboutSettingsView: View {
    let updates: SoftwareUpdateChecker
    private let project = SoftwareUpdateChecker.project
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 76, height: 76).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("ClipboardHistory").font(.title.bold())
                    Text("版本 \(updates.currentVersion)（\(build)）")
                        .foregroundStyle(.secondary).textSelection(.enabled)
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
                Text("© 2026 ClipboardHistory contributors")
                Spacer()
                Link("MIT 许可证", destination: project.appending(path: "blob/main/LICENSE"))
            }
        }
    }

    @ViewBuilder private var updateStatus: some View {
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
            Label {
                Text(message)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder private var updateAction: some View {
        if case let .available(_, page) = updates.state {
            Button("重新检查", systemImage: "arrow.clockwise", action: checkForUpdates)
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("重新检查")
            Link("前往下载…", destination: page).buttonStyle(.borderedProminent)
        } else {
            if updates.state == .checking {
                ProgressView().controlSize(.small)
            }
            Button("检查更新", action: checkForUpdates)
                .buttonStyle(.borderedProminent)
                .disabled(updates.state == .checking)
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
