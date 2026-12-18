import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ClipboardHistory

@MainActor
final class ScreenshotSourceTests: XCTestCase {
    private func screenshotPNG() throws -> Data {
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        let options = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Screenshot"]]
        CGImageDestinationAddImage(dest, cg, options as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testUndeclaredScreenshotAfterPanelCloses() throws {
        let data = try screenshotPNG()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board)
        var capture: ClipboardCapture?
        monitor.onCapture = { capture = $0 }
        board.clearContents()
        board.setData(data, forType: .png)
        monitor.checkPasteboard()
        XCTAssertEqual(capture?.sourceBundleID, ScreenshotSource.unidentified)
        XCTAssertEqual(capture?.sourceAppName, "截图")
    }

    private func captureFile(named filename: String, inline: Bool = true,
                             declared: String? = nil) async throws -> ClipboardCapture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(filename)
        let data = try screenshotPNG()
        try data.write(to: url)
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if inline { item.setData(data, forType: .png) }
        if let declared { item.setString(declared, forType: .init("org.nspasteboard.source")) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board)
        var result: ClipboardCapture?
        monitor.onCapture = { result = $0 }
        board.clearContents()
        XCTAssertTrue(board.writeObjects([item]))
        monitor.checkPasteboard()
        for _ in 0..<100 where result == nil { try await Task.sleep(for: .milliseconds(10)) }
        let capture = try XCTUnwrap(result)
        XCTAssertEqual(capture.contentType, .image)
        XCTAssertEqual(capture.contentData, data)
        XCTAssertEqual(StoredFormats.decode(capture.formatsData), [HistoryFiles.pathFormat(url)])
        return capture
    }

    func testScreenshotWithPathUsesToolOrGenericScreenshot() async throws {
        let capture = try await captureFile(named: "CleanShot 2025-01-01 at 1.00.00 PM@2x.png")
        XCTAssertEqual(capture.sourceBundleID, ScreenshotSource.cleanShot)
        XCTAssertFalse(capture.hasDeclaredSource)
        let custom = try await captureFile(named: "custom.png")
        XCTAssertEqual(custom.sourceBundleID, ScreenshotSource.unidentified)
    }

    func testScreenshotFileNameDoesNotOverrideFileCopyOrDeclaredWriter() async throws {
        let file = try await captureFile(named: "CleanShot example.png", inline: false)
        XCTAssertNotEqual(file.sourceBundleID, ScreenshotSource.cleanShot)
        XCTAssertNotEqual(file.sourceBundleID, ScreenshotSource.unidentified)
        let declared = try await captureFile(named: "CleanShot example.png", declared: "com.example.writer")
        XCTAssertEqual(declared.sourceBundleID, "com.example.writer")
        XCTAssertTrue(declared.hasDeclaredSource)
    }

    func testOrdinaryImageDoesNotAcquireScreenshotSource() throws {
        let image = try XCTUnwrap(NSImage(systemSymbolName: "photo", accessibilityDescription: nil))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let monitor = ClipboardMonitor(pasteboard: board)
        var result: ClipboardCapture?
        monitor.onCapture = { result = $0 }
        board.clearContents()
        board.setData(try XCTUnwrap(image.tiffRepresentation), forType: .tiff)
        monitor.checkPasteboard()
        let capture = try XCTUnwrap(result)
        XCTAssertEqual(capture.contentType, .image)
        XCTAssertNotEqual(capture.sourceBundleID, ScreenshotSource.unidentified)
    }

    func testIgnoredCleanShotIsFilteredBeforeLoadingFile() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var checkedTool = false
        let monitor = ClipboardMonitor(pasteboard: board, shouldIgnoreSourceApplication: { id in
            guard id == ScreenshotSource.cleanShot else { return false }
            checkedTool = true
            return true
        })
        monitor.onCapture = { _ in XCTFail("Ignored screenshot was captured") }
        let item = NSPasteboardItem()
        item.setString("file:///tmp/CleanShot%20example.png", forType: .fileURL)
        item.setData(try screenshotPNG(), forType: .png)
        board.clearContents()
        XCTAssertTrue(board.writeObjects([item]))
        monitor.checkPasteboard()
        XCTAssertTrue(checkedTool)
    }

    func testExplicitSourceAndFileCopiesTakePriority() {
        func source(_ declared: String?, _ hint: String?, active: Bool = true, file: Bool = false) -> String? {
            ScreenshotSource.imageSource(declared: declared, hint: hint, panelActive: active,
                                         fileCopy: file, ownID: "panel")
        }
        XCTAssertEqual(source("writer", "tool"), "writer")
        XCTAssertEqual(source(nil, "tool"), "tool")
        XCTAssertEqual(source(nil, "tool", file: true), "tool")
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
