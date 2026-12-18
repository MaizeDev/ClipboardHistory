import SwiftUI

struct OriginalFileCheck: ViewModifier {
    @Environment(HistoryPanelViewState.self) private var panel
    let item: HistoryRow
    let date: Date
    @Binding var status: FileAvailability

    private struct Key: Equatable {
        let item: HistoryRow
        let presentation: Int
        let date: Date
    }

    func body(content: Content) -> some View {
        content.task(id: Key(item: item, presentation: panel.showCount, date: date)) {
            guard !item.originalURLs.isEmpty else { status = .init(); return }
            if panel.cleanup?.manager.isSavingCopy(item) == true {
                status = .init(uncertain: Set(item.originalURLs.indices))
                return
            }
            let result = await FileInspector.check([item], timeout: 3)
            guard !Task.isCancelled else { return }
            panel.cleanup?.observe(item, status: result[item.id])
            status = result[item.id] ?? .init(uncertain: Set(item.originalURLs.indices))
        }
    }
}

struct ImagePathActions: View {
    @Environment(AppPreferences.self) private var preferences
    let url: URL
    var canReveal = true

    var body: some View {
        if preferences.showImagePaths {
            Button("复制路径", systemImage: "doc.on.doc") {
                let item = NSPasteboardItem()
                item.setString(url.path, forType: .string)
                item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([item])
            }.help("复制完整路径")
            Button("在访达中显示", systemImage: "folder") {
                guard FileManager.default.fileExists(atPath: url.path) else { NSSound.beep(); return }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }.disabled(!canReveal).help("在访达中显示")
        }
    }
}
