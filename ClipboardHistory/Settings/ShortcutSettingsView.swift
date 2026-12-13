//
//  ShortcutSettingsView.swift
//  ClipboardHistory
//

import SwiftUI

struct ShortcutSettingsView: View {

    /// 恢复默认后递增，强制重建录制控件以刷新显示。
    @State
    private var resetVersion = 0

    var body: some View {
        Section("可自定义") {
            ForEach(EditableClipboardShortcut.allCases) { shortcut in
                ShortcutRecorderRow(shortcut: shortcut)
            }
            Button("恢复默认快捷键") {
                EditableClipboardShortcut.resetAll()
                resetVersion += 1
            }
        }
        .id(resetVersion)

        Section("浮窗基本操作") {
            ShortcutReferenceRow(title: "移动选择", keys: "↑ / ↓")
            ShortcutReferenceRow(title: "复制并关闭", keys: "Enter")
            ShortcutReferenceRow(title: "选择第 1–9 条", keys: "⌘1–9")
            ShortcutReferenceRow(title: "删除选中记录", keys: "Delete")
            ShortcutReferenceRow(title: "清空搜索、返回或关闭", keys: "Esc")
            ShortcutReferenceRow(title: "鼠标快速复制", keys: "双击")
        }
    }
}
