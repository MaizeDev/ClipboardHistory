//
//  DragPayloadBuilderTests.swift
//  ClipboardHistory
//

import AppKit
import XCTest
@testable import ClipboardHistory

@MainActor
final class DragPayloadBuilderTests: XCTestCase {

    func testDropTargetCanReadPNGAfterSessionEnds() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DragTempFileStore(directory: folder)
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let url = try XCTUnwrap(store.makePNGFile(for: image))
        store.cleanupAfterDrag(succeeded: true)
        XCTAssertNotNil(NSImage(contentsOf: url))
        let cancelled = try XCTUnwrap(store.makePNGFile(for: image))
        store.cleanupAfterDrag(succeeded: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cancelled.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        store.cleanupExpiredFiles(now: Date().addingTimeInterval(3700))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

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
