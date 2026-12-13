import SwiftUI

struct RecordingGuide: View {
    let access: RecordingAccess
    let privacy: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 4) {
                    Text("剪贴板历史").font(.title.bold())
                    Text("从菜单栏找回之前复制的内容").foregroundStyle(.secondary)
                }
            }
            point("internaldrive", "仅保存在这台 Mac 上", "开始记录后，复制的文字、图片和文件路径会以明文保存在本机。系统可能询问是否允许访问剪贴板。")
            point("menubar.rectangle", "从菜单栏打开历史", "单击图标浏览，双击记录重新复制。右键点按菜单栏图标可暂停记录。")
            point("hand.raised", "选择不记录的应用", "可以排除指定应用。未标记的密码等敏感文本仍可能被记录。")
            Divider()
            HStack {
                Button("查看隐私设置", action: privacy).buttonStyle(.link)
                Spacer()
                if access.state != .started {
                    Button("稍后开始", action: close).keyboardShortcut(.cancelAction)
                    Button("开始记录") { access.start(); close() }.buttonStyle(.borderedProminent)
                } else {
                    Button("完成", action: close).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(26).frame(width: 470)
    }

    private func point(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon).font(.title3).frame(width: 24).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

@MainActor
final class GuideWindowController {
    private let window: NSWindow

    init(access: RecordingAccess, privacy: @escaping () -> Void) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "使用引导"
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: RecordingGuide(access: access, privacy: { [weak window] in
            window?.close()
            privacy()
        }, close: { [weak window] in window?.close() }))
        window.contentView = view
        window.setContentSize(view.fittingSize)
        self.window = window
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
}

struct RecordingSettings: View {
    let access: RecordingAccess
    let paused: Bool

    var body: some View {
        Section {
            LabeledContent("剪贴板历史") {
                Text(access.status(paused: paused))
                if access.state != .started { Button("开始记录", action: access.start) }
            }
            LabeledContent("系统剪贴板访问", value: access.policyTitle)
            Button("重新查看使用引导…", action: access.showGuide)
        } header: { Text("记录与访问") } footer: {
            switch access.policy {
            case .alwaysDeny:
                Text("系统禁止后台读取。请在系统设置中搜索“剪贴板”，更改 ClipboardHistory 的访问策略。")
            case .default:
                Text("首次访问时系统可能询问。提示出现前，应用可能尚未列在系统设置中。")
            case .ask:
                Text("系统可能在后台读取时询问。可在系统设置中搜索“剪贴板”调整策略。")
            default:
                Text("历史以明文保存在本机。右键点按菜单栏图标可暂停记录。")
            }
        }
        .onAppear { access.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in access.refresh() }
    }
}
