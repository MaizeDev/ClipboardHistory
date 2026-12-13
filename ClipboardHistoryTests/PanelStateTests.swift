import XCTest
@testable import ClipboardHistory

@MainActor
final class PanelStateTests: XCTestCase {
    func testNotchUsesTargetDisplayAndRequiresCameraHousing() {
        let screen = CGRect(x: -1600, y: 100, width: 1600, height: 1000)
        let size = CGSize(width: 680, height: 620)
        let left = CGRect(x: -1600, y: 1060, width: 710, height: 40)
        let right = CGRect(x: -710, y: 1060, width: 710, height: 40)
        let origin = HistoryPanelPlacement.notchOrigin(screen: screen, topInset: 40, left: left, right: right, panelSize: size)
        XCTAssertEqual(origin, CGPoint(x: -1140, y: 440))
        XCTAssertNil(HistoryPanelPlacement.notchOrigin(screen: screen, topInset: 0, left: nil, right: nil, panelSize: size))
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
