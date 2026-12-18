import SwiftData
import XCTest
@testable import ClipboardHistory

/// Run separately with CH_INDEX_BENCHMARK=1 swift test --filter IndexPerformanceTests.
@MainActor
final class IndexPerformanceTests: XCTestCase {
    func testDiskSamples() async throws {
        guard ProcessInfo.processInfo.environment["CH_INDEX_BENCHMARK"] == "1" else { return }
        for count in [1000, 5000, 32] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let url = root.appendingPathComponent("bench.store")
            try autoreleasepool {
                let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
                for index in 0..<count {
                    let item: HistoryItem
                    if count == 32 {
                        let formats = StoredFormats.encode([StoredFormat(type: HistoryFiles.snapshot + "0",
                            data: Data(repeating: UInt8(index), count: 4 * 1024 * 1024))])
                        item = HistoryItem(contentData: Data("/tmp/sample-\(index)".utf8), contentType: .fileURL, formatsData: formats)
                    } else {
                        let body = String(repeating: "a", count: 650) + String(index) + (index % 10 == 0 ? " https://example.org" : "")
                        item = HistoryItem(contentData: Data(body.utf8), contentType: .text)
                    }
                    db.mainContext.insert(item)
                    if count == 32 { try db.mainContext.save() }
                }
                try db.mainContext.save()
            }
            HistoryPreviewCache.shared.removeAll()
            let start = ContinuousClock.now
            let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
            let store = HistoryStore(modelContext: db.mainContext)
            XCTAssertTrue(store.reload())
            XCTAssertEqual(store.rows.count, count)
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            print("BENCH rows=\(count) cold=\(start.duration(to: .now)) peakRSS=\(usage.ru_maxrss)")
            if count == 32 {
                XCTAssertTrue(store.rows.allSatisfy { $0.copiedFileIndices == [0] })
                let items = try db.mainContext.fetch(FetchDescriptor<HistoryItem>())
                for full in [false, true] {
                    let begin = ContinuousClock.now
                    for item in items { XCTAssertEqual(full ? item.formats.count : StoredFormats.types(item.formatsData).count, 1) }
                    print("BENCH decodeFull=\(full) \(begin.duration(to: .now))")
                }
            } else {
                for pass in 1...2 {
                    let begin = ContinuousClock.now
                    let ids = await HistorySearch.matchingIDs(in: store.rows, query: "", linksOnly: true, store: store)
                    XCTAssertEqual(ids?.count, count / 10)
                    print("BENCH links=\(count) pass=\(pass) \(begin.duration(to: .now))")
                }
            }
        }
    }
}

extension IndexPerformanceTests {
    func testRebuildStaleAndMissingLinksAcrossReload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("index.store")
        let db = try ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(url: url))
        let rich = HistoryItem(contentData: Data(#"{\rtf1\ansi www.example.org}"#.utf8), contentType: .rtf)
        XCTAssertEqual(rich.linkIndex, 1)
        rich.linkIndex = -2
        db.mainContext.insert(rich)
        for n in 0..<68 {
            let item = HistoryItem(contentData: Data("no link \(n)".utf8), contentType: .text)
            item.linkIndex = nil
            db.mainContext.insert(item)
        }
        try db.mainContext.save()
        let store = HistoryStore(modelContext: db.mainContext)
        XCTAssertTrue(store.reload())
        XCTAssertTrue(store.reload()) // Cancel the previous pending batch.
        let results = await HistorySearch.matchingIDs(in: store.rows, query: "", linksOnly: true, store: store)
        XCTAssertEqual(results, [rich.id])
        await store.waitForIndexing()
        let second = HistoryStore(modelContext: ModelContext(db))
        XCTAssertTrue(second.reload())
        for row in second.rows { XCTAssertEqual(second.linkFlag(for: row), row.id == rich.id) }
    }
}
