import XCTest
@testable import ClipboardHistory

@MainActor
final class PanelStateTests: XCTestCase {
    func testOffsetStaysInsideNegativeOriginDisplay() {
        let screen = CGRect(x: -1600, y: 100, width: 1600, height: 1000)
        let frame = HistoryPanelPlacement.frame(panelSize: CGSize(width: 680, height: 620),
            visibleFrame: screen, offset: CGSize(width: -3000, height: 3000))
        XCTAssertEqual(frame.minX, screen.minX)
        XCTAssertEqual(frame.maxY, screen.maxY)
    }

    func testClickingAppAgainReturnsToGrid() {
        let panel = HistoryPanelViewState()
        panel.selectCategory(.app)
        XCTAssertNil(panel.selectedAppBundleID)
        panel.openApp("editor")
        panel.focusList()
        panel.selectedItemID = UUID()
        panel.searchText = "test"
        panel.selectCategory(.app)
        XCTAssertEqual(panel.selectedTypeFilter, .app)
        XCTAssertNil(panel.selectedAppBundleID)
        XCTAssertNil(panel.selectedItemID)
        XCTAssertEqual(panel.searchText, "")
        XCTAssertFalse(panel.isListFocused)
        panel.openApp("editor")
        panel.selectCategory(.image)
        XCTAssertNil(panel.selectedAppBundleID)
    }

    func testGridGroupsByIdentifierAndResetsSearch() {
        let rows = ["one", "one", "other"].map { id in
            HistoryRow(item: HistoryItem(contentData: Data(), contentType: .text,
                                         sourceAppName: "Editor", sourceBundleID: id))
        }
        XCTAssertEqual(SourceApp.grouped(rows, query: "edIT").map(\.count), [2, 1])
        XCTAssertEqual(SourceApp.grouped(rows, query: "other").map(\.id), ["other"])
        let panel = HistoryPanelViewState()
        panel.searchText = "one"
        panel.focusList()
        panel.openApp("one")
        XCTAssertEqual(panel.searchText, "")
        XCTAssertFalse(panel.isListFocused)
        panel.openApp(nil)
        XCTAssertNil(panel.selectedAppBundleID)
    }

    func testPreviewDoesNotGrantDeletionFocus() {
        let state = HistoryPanelViewState()
        XCTAssertFalse(state.showsPreview(.automatic))
        XCTAssertTrue(state.showsPreview(.always))
        XCTAssertFalse(state.isListFocused)
        state.focusList()
        XCTAssertTrue(state.showsPreview(.automatic))
        XCTAssertFalse(state.showsPreview(.never))
        state.previewOverride = true
        XCTAssertTrue(state.showsPreview(.never))
        state.prepareForNextPresentation()
        XCTAssertFalse(state.showsPreview(.never))
        XCTAssertFalse(state.isListFocused)
    }
}
