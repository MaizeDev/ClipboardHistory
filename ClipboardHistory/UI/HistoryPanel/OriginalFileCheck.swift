import SwiftUI

struct OriginalFileCheck: ViewModifier {
    @Environment(HistoryPanelViewState.self) private var panel
    let urls: [URL]
    let date: Date
    @Binding var missing: Set<Int>

    private struct Key: Equatable {
        let urls: [URL]
        let presentation: Int
        let date: Date
    }

    func body(content: Content) -> some View {
        content.task(id: Key(urls: urls, presentation: panel.showCount, date: date)) {
            guard !urls.isEmpty else { missing = []; return }
            let result = await Task.detached(priority: .utility) { [urls] in HistoryFiles.missing(urls) }.value
            guard !Task.isCancelled else { return }
            missing = result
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
