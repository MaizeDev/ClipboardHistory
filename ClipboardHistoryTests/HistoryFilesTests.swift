import AppKit
import XCTest
@testable import ClipboardHistory

@MainActor
final class HistoryFilesTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testImageSurvivesRemovalAndUndo() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board, shouldIgnoreSourceApplication: { _ in false })
        var result: ClipboardCapture?
        monitor.onCapture = { result = $0 }
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let url = try XCTUnwrap(DragTempFileStore(directory: try folder()).makePNGFile(for: image))
        board.clearContents()
        XCTAssertTrue(board.writeObjects([url as NSURL]))
        monitor.checkPasteboard()
        let capture = try XCTUnwrap(result)
        let item = HistoryItem(contentData: capture.contentData, contentType: capture.contentType, formatsData: capture.formatsData)
        let restored = HistoryItemSnapshot(item: item).makeItem()
        try FileManager.default.removeItem(at: url)
        let row = HistoryRow(item: restored)
        XCTAssertEqual(row.imageURL?.path, url.path)
        XCTAssertEqual(FileAvailability.inspect(row).missing, [0])
        XCTAssertTrue(PasteService(pasteboard: board).copy(item: restored, mode: .plainText))
        XCTAssertNotNil(NSImage(pasteboard: board))
    }

    func testOptionalCopiesPreserveOrderAndDoNotChangeOriginals() throws {
        let root = try folder()
        let urls = ["a.txt", "b.txt"].map { root.appendingPathComponent($0) }
        for url in urls { try Data(url.lastPathComponent.utf8).write(to: url) }
        let item = HistoryItem(contentData: try XCTUnwrap(FileURLPayload.encode(urls)), contentType: .fileURL)
        let formats = HistoryFiles.snapshots(urls + [root])
        XCTAssertEqual(formats.count, 2)
        try FileManager.default.removeItem(at: urls[0])
        XCTAssertEqual(HistoryFiles.pasteURLs(for: item), [urls[1]])
        try FileManager.default.removeItem(at: urls[1])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("retained", forType: .string)
        XCTAssertFalse(PasteService(pasteboard: board).copy(item: item, mode: .original))
        XCTAssertEqual(board.string(forType: .string), "retained")
        item.formatsData = StoredFormats.encode(formats)
        XCTAssertEqual(HistoryRow(item: item).copiedFileIndices, [0, 1])
        let copies = HistoryFiles.pasteURLs(for: item, directory: root)
        XCTAssertEqual(try copies.map { try String(contentsOf: $0, encoding: .utf8) }, ["a.txt", "b.txt"])
        XCTAssertEqual(FileAvailability.inspect(HistoryRow(item: item)).missing, [0, 1])
    }

    func testMatchRequiresUniqueRecentImage() throws {
        let root = try folder()
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let url = try XCTUnwrap(DragTempFileStore(directory: root).makePNGFile(for: image))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(ScreenshotMatcher.match(data, in: root, at: .now)?.resolvingSymlinksInPath(), url.resolvingSymlinksInPath())
        XCTAssertNil(ScreenshotMatcher.match(data, in: root, at: Date().addingTimeInterval(60)))
        try data.write(to: root.appendingPathComponent("second.png"))
        XCTAssertNil(ScreenshotMatcher.match(data, in: root, at: .now))
    }
}
