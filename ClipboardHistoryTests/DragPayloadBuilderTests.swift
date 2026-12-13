//
//  DragPayloadBuilderTests.swift
//  ClipboardHistory
//

import AppKit
import XCTest
@testable import ClipboardHistory

@MainActor
final class DragPayloadBuilderTests: XCTestCase {

    func testDragPreviewFrameIsAnchoredAtMouseDownPoint() {
        let frame = DragPayloadBuilder.draggingFrame(
            imageSize: NSSize(width: 120, height: 80),
            centeredAt: NSPoint(x: 37, y: 24)
        )

        XCTAssertEqual(frame.midX, 37)
        XCTAssertEqual(frame.midY, 24)
        XCTAssertEqual(frame.size, NSSize(width: 120, height: 80))
    }
}
