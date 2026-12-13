import XCTest
@testable import ClipboardHistory

@MainActor
final class PanelStateTests: XCTestCase {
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
