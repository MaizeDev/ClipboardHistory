import AppKit
import SwiftUI
import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class PanelRenderTests: XCTestCase {
    func testPanelAndSettingsFit() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let prefs = AppPreferences(defaults: defaults)
        let container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = HistoryStore(modelContext: container.mainContext)
        let state = HistoryPanelViewState()
        for (i, app) in ["Xcode", "Safari", "Messages", "Finder", "Notes", "Preview", "Mail", "Calendar"].enumerated() {
            let row = HistoryItem(contentData: Data("剪贴板历史与本机预览测试\n在这里显示第二行文字内容".utf8), contentType: .text,
                                  sourceAppName: app, sourceBundleID: "com.apple." + app)
            if i == 0 {
                row.contentType = ClipboardContentType.image.rawValue
                row.contentData = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.tiffRepresentation)
                row.formatsData = StoredFormats.encode([HistoryFiles.pathFormat(URL(fileURLWithPath: "/Users/demo/Desktop/非常非常非常长的路径/CleanShot 2026-12-13 at 12.36.21 PM@2x.png"))])
            }
            container.mainContext.insert(row)
            store.upsert(row)
        }
        try container.mainContext.save()
        let panel = HistoryPanelContentView(
            viewState: state, preferences: prefs, onDelete: { _ in }, onUndoDelete: {},
            onTogglePin: { _ in }, onToggleFavorite: { _ in }, onChoose: { _, _ in true },
            onClose: {}, onBeginDrag: { _, _, _ in false }
        ).environment(store)
        let size = CGSize(width: 680, height: 620)
        try check(panel, size, "list")
        state.selectedTypeFilter = .image
        state.selectedItemID = store.rows.last?.id
        prefs.useGlass = false
        prefs.previewMode = .always
        try check(panel, size, "detail")
        state.selectedTypeFilter = .app
        try check(panel, size, "apps")
        let settings = SettingsView(preferences: prefs, onClearHistory: { _ in }, unprotectedItemCount: { 0 }, expiredItemCount: { _ in 0 })
        try check(settings, CGSize(width: 800, height: 580), "prefs")
    }

    private func check(_ view: some View, _ size: CGSize, _ name: String) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, name == "apps" ? .dark : .light))
        host.appearance = NSAppearance(named: name == "apps" ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.bounds.size, size)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
    }
}
