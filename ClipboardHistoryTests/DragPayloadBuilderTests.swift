//
//  DragPayloadBuilderTests.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI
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

    func testTextDragCardsFitShortAndLongContent() throws {
        _ = NSApplication.shared
        let samples = ["周五见", "周末出行计划\n上午十点在车站见面，记得带上相机。\n下午去海边散步。",
                       String(repeating: "Long preview 示例 ", count: 200), "  \n  "]
        for scheme in [ColorScheme.light, .dark] {
            var sizes: [CGSize] = []
            for (index, text) in samples.enumerated() {
                let item = HistoryItem(contentData: Data(text.utf8), contentType: .text,
                                       sourceBundleID: index == 1 ? "com.apple.Notes" : "")
                let card = try XCTUnwrap(DragImageRenderer.textCard(text, item: item, scheme: scheme))
                XCTAssertLessThanOrEqual(card.size.width, 304)
                XCTAssertTrue((50...85).contains(card.size.height))
                sizes.append(card.size)
                if let directory = ProcessInfo.processInfo.environment["CH_RENDER_DIRECTORY"] {
                    let path = URL(fileURLWithPath: directory).appendingPathComponent("drag-\(scheme)-\(index).png")
                    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(card.tiffRepresentation)))
                    try bitmap.representation(using: .png, properties: [:])?.write(to: path)
                }
            }
            XCTAssertLessThan(sizes[0].width, sizes[2].width)
            XCTAssertLessThan(sizes[0].height, sizes[1].height)
        }
    }

    func testPreviewTruncationDoesNotShortenDraggedText() throws {
        let text = String(repeating: "正文与换行\n", count: 150) + "末尾"
        let item = HistoryItem(contentData: Data(text.utf8), contentType: .text)
        let payload = try XCTUnwrap(DragPayloadBuilder.build(item: item, mode: .original, mouseLocation: .zero))
        let writer = try XCTUnwrap(payload.draggingItems.first?.item as? NSPasteboardItem)
        XCTAssertEqual(writer.string(forType: .string), text)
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
