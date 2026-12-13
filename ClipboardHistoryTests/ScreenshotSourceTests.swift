import AppKit
import XCTest
@testable import ClipboardHistory

@MainActor
final class ScreenshotSourceTests: XCTestCase {
    func testExplicitSourceAndFileCopiesTakePriority() {
        func source(_ declared: String?, _ hint: String?, active: Bool = true, file: Bool = false) -> String? {
            ScreenshotSource.imageSource(declared: declared, hint: hint, panelActive: active,
                                         fileCopy: file, ownID: "panel")
        }
        XCTAssertEqual(source("writer", "tool"), "writer")
        XCTAssertEqual(source(nil, "tool"), "tool")
        XCTAssertEqual(source(nil, nil), "panel")
        XCTAssertNil(source(nil, nil, active: false))
        XCTAssertNil(source(nil, nil, file: true))
    }

    func testPanelFallbackDoesNotOverridePrivacyOrText() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board, shouldIgnoreSourceApplication: { $0 == "private.app" })
        monitor.panelCaptureContext = { true }
        var captured: ClipboardCapture?
        monitor.onCapture = { captured = $0 }
        board.clearContents()
        board.setString("private.app", forType: .init("org.nspasteboard.source"))
        board.setData(Data([1]), forType: .png)
        monitor.checkPasteboard()
        XCTAssertNil(captured)
        board.clearContents()
        board.setString("text.app", forType: .init("org.nspasteboard.source"))
        board.setString("example", forType: .string)
        monitor.checkPasteboard()
        XCTAssertEqual(captured?.sourceBundleID, "text.app")
    }
}
