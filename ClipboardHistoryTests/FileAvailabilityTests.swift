import XCTest
@testable import ClipboardHistory

@MainActor
final class FileAvailabilityTests: XCTestCase {
    func testOnlyWhollyMissingFilesQualify() throws {
        let urls = ["/a", "/b"].map { URL(fileURLWithPath: $0) }
        let item = HistoryItem(contentData: try XCTUnwrap(FileURLPayload.encode(urls)), contentType: .fileURL)
        func inspect(_ second: OriginalStatus) -> FileAvailability {
            .inspect(HistoryRow(item: item)) { $0 == urls.first ? .missing : second }
        }
        XCTAssertTrue(inspect(.missing).isInvalid)
        XCTAssertFalse(inspect(.present).isInvalid)
        XCTAssertFalse(inspect(.uncertain).isInvalid)
        item.replaceFormats(StoredFormats.encode([StoredFormat(type: HistoryFiles.snapshot + "1", data: Data())]))
        XCTAssertFalse(inspect(.missing).isInvalid)
        item.replaceFormats(Data([1]))
        XCTAssertFalse(inspect(.missing).isInvalid)
        item.replaceFormats(nil)
        item.contentData = Data("broken".utf8)
        XCTAssertFalse(inspect(.missing).isInvalid)
        item.type = .image
        item.replaceFormats(StoredFormats.encode([HistoryFiles.pathFormat(urls[0])]))
        XCTAssertFalse(inspect(.missing).isInvalid)
    }

    func testAmbiguousLocationsAreSkipped() {
        for path in ["/Volumes/unmounted/a", "/Network/share/b", "/Users/demo/Library/CloudStorage/drop/a", "/nonexistent-\(UUID())/c"] {
            XCTAssertEqual(OriginalStatus.probe(URL(fileURLWithPath: path)), .uncertain)
        }
    }
}
