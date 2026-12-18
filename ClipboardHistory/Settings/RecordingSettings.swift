import SwiftUI

struct RecordingSettings: View {
    let access: RecordingAccess
    let paused: Bool

    var body: some View {
        Section {
            LabeledContent("剪贴板历史") {
                Text(access.status(paused: paused))
                if access.state != .started {
                    Button("开始记录", action: access.start).buttonStyle(.borderedProminent)
                }
            }
            LabeledContent("系统剪贴板访问", value: access.policyTitle)
        } header: { Text("记录与访问") } footer: {
            if access.state != .started {
                Text("开始记录后，复制的文字、图片和文件路径会以明文保存在这台 Mac 上。可在“历史记录”中查看存放位置，在下方选择忽略的应用。")
            }
            switch access.policy {
            case .alwaysDeny:
                Text("系统禁止后台读取。请在系统设置中搜索“剪贴板”，更改 ClipboardHistory 的访问策略。")
            case .default:
                Text("首次访问时系统可能询问。提示出现前，应用可能尚未列在系统设置中。")
            case .ask:
                Text("系统可能在后台读取时询问。可在系统设置中搜索“剪贴板”调整策略。")
            default:
                if access.state == .started {
                    Text("历史以明文保存在本机。右键点按菜单栏图标可暂停记录。")
                }
            }
        }
        .onAppear { access.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in access.refresh() }
    }
}
