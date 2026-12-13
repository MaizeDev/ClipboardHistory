import XCTest
@testable import ClipboardHistory

@MainActor
final class PanelStateTests: XCTestCase {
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
