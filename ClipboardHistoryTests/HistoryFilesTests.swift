import AppKit
import SwiftData
import XCTest
@testable import ClipboardHistory

@MainActor
final class HistoryFilesTests: XCTestCase {
    func testRepeatedPathsKeepLastCompleteBatchUntilReplacement() throws {
        let container = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let manager = HistoryManager(modelContainer: container)
        let root = try folder()
        let urls = ["a", "b"].map { root.appendingPathComponent($0) }
        let data = try XCTUnwrap(FileURLPayload.encode(urls))
        let item = HistoryItem(contentData: data, contentType: .fileURL, isPinned: true, isFavorite: true)
        for url in urls { try Data([1]).write(to: url) }
        item.replaceFormats(StoredFormats.encode(HistoryFiles.snapshots(urls)))
        container.mainContext.insert(item)
        try container.mainContext.save()
        let old = item.timestamp
        let date = old.addingTimeInterval(1)
        manager.add(capture: ClipboardCapture(contentData: data, contentType: .fileURL, sourceAppName: "",
            sourceBundleID: "", contentHash: item.contentHash, formatsData: nil, capturedAt: date))
        XCTAssertTrue(item.isPinned && item.isFavorite)
        XCTAssertTrue(try XCTUnwrap(manager.store.rows.first).hasPreviousCopies)
        for url in urls { try Data([2]).write(to: url) }
        let next = HistoryFiles.snapshots(urls)
        manager.attachMetadata(next, id: item.id, capturedAt: old)
        manager.attachMetadata(Array(next.prefix(1)), id: item.id, capturedAt: date)
        for url in urls { try FileManager.default.removeItem(at: url) }
        func recovered() throws -> [Data] {
            try HistoryFiles.pasteURLs(for: item, directory: root).map { try Data(contentsOf: $0) }
        }
        XCTAssertEqual(try recovered(), [Data([1]), Data([1])])
        manager.attachMetadata(next, id: item.id, capturedAt: date)
        XCTAssertEqual(try recovered(), [Data([2]), Data([2])])
        XCTAssertFalse(try XCTUnwrap(manager.store.rows.first).hasPreviousCopies)
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testOversizeTIFFUsesBoundedImageInsteadOfOriginalBytes() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3200, pixelsHigh: 2400,
            bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let data = try XCTUnwrap(bitmap.representation(using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.none.rawValue]))
        let limit = 20 * 1024 * 1024
        XCTAssertGreaterThan(data.count, limit)
        let url = try folder().appendingPathComponent("test.tiff")
        try data.write(to: url)
        let result = try XCTUnwrap(ClipboardImageFile.imageData(from: url))
        XCTAssertLessThanOrEqual(result.count, limit)
        XCTAssertLessThanOrEqual(try XCTUnwrap(NSBitmapImageRep(data: result)).pixelsWide, 2560)
    }

    func testPendingFileImageIsDroppedOnPauseAndNewCopy() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var paused = false
        let monitor = ClipboardMonitor(pasteboard: board, isRecordingPaused: { paused })
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let url = try XCTUnwrap(DragTempFileStore(directory: try folder()).makePNGFile(for: image))
        var results: [ClipboardContentType] = []
        monitor.onCapture = { results.append($0.contentType) }
        board.clearContents()
        XCTAssertTrue(board.writeObjects([url as NSURL]))
        monitor.checkPasteboard()
        paused = true
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(results.isEmpty)
        paused = false
        monitor.resetRecordingBaseline()
        board.clearContents()
        XCTAssertTrue(board.writeObjects([url as NSURL]))
        monitor.checkPasteboard()
        board.clearContents()
        board.setString("new", forType: .string)
        monitor.checkPasteboard()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(results, [.text])
    }

    func testImageSurvivesRemovalAndUndo() async throws {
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
        for _ in 0..<100 where result == nil { try await Task.sleep(for: .milliseconds(10)) }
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
        item.replaceFormats(StoredFormats.encode(formats))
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

extension HistoryFilesTests {
    func testUnindexedExternalCopiesSurviveReloadAndUndo() throws {
        let root = try folder()
        let url = root.appendingPathComponent("history.store")
        let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
        let bytes = Data(repeating: 14, count: 2 * 1024 * 1024)
        let formats = StoredFormats.encode([StoredFormat(type: HistoryFiles.snapshot + "0", data: bytes)])
        let item = HistoryItem(contentData: Data(root.appendingPathComponent("gone").path.utf8),
                               contentType: .fileURL, formatsData: formats)
        item.fileCopyIndex = nil
        db.mainContext.insert(item)
        try db.mainContext.save()
        let manager = HistoryManager(modelContainer: db)
        let id = item.id
        XCTAssertNotNil(try ModelContext(db).fetch(FetchDescriptor<HistoryItem>()).first?.fileCopyIndex)
        XCTAssertEqual(manager.store.rows.first?.copiedFileIndices, [0])
        let removed = try XCTUnwrap(manager.delete(id: id))
        XCTAssertTrue(manager.restore(snapshot: removed))
        let restored = try XCTUnwrap(manager.store.item(id: id))
        XCTAssertEqual(manager.store.rows.first?.copiedFileIndices, [0])
        let copy = try XCTUnwrap(HistoryFiles.pasteURLs(for: restored, directory: root).first)
        XCTAssertTrue(try Data(contentsOf: copy) == bytes)
    }
}
