//
//  HistorySearch.swift
//  ClipboardHistory
//

import Foundation

@MainActor
enum HistorySearch {

    /// 一次过滤整个列表。
    /// 搜索词只在开头整理一次；搜索词为空时直接返回原列表，不读取任何记录内容。
    ///
    /// - Parameter fullText: 取一条记录的完整文字（需要时才会调用，调用方负责缓存）。
    static func filter(
        _ rows: [HistoryRow],
        query: String,
        fullText: (HistoryRow) -> String?
    ) -> [HistoryRow] {
        let trimmedQuery = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard !trimmedQuery.isEmpty else {
            return rows
        }

        return rows.filter { row in
            matches(row, query: trimmedQuery, fullText: fullText)
        }
    }

    /// 单条记录是否命中搜索词。`query` 需要是调用方已经去掉首尾空白的文本。
    /// 搜索会逐条读取完整内容，可能很慢；调用方应当分片调用并允许取消，
    /// 不要把一次搜索的全部工作都压在一个主线程循环里。
    static func matches(
        _ row: HistoryRow,
        query: String,
        fullText: (HistoryRow) -> String?
    ) -> Bool {
        if matchesMetadata(row, query: query) { return true }
        guard let text = fullText(row) else { return false }
        if text.localizedCaseInsensitiveContains(query) { return true }

        // 搜索分段标识符时允许省略连字符。显式输入的连字符仍按原文匹配。
        guard !query.dropFirst().isEmpty, !query.contains("-"),
              text.utf8.contains(UInt8(ascii: "-")) else { return false }
        return text.replacingOccurrences(of: "-", with: "", options: .literal)
            .localizedCaseInsensitiveContains(query)
    }

    static func matchesMetadata(_ row: HistoryRow, query: String) -> Bool {
        row.sourceAppName.localizedCaseInsensitiveContains(query)
            || row.originalURLs.map(\.lastPathComponent).joined(separator: " ").localizedCaseInsensitiveContains(query)
    }

    nonisolated static let linkVersion = 1

    nonisolated static func linkIndex(for text: String) -> Int {
        containsLink(text) ? linkVersion : -linkVersion
    }

    @concurrent static func indexBatch(_ values: [String]) async -> [Int] {
        var indices: [Int] = []
        for value in values {
            if Task.isCancelled { break }
            indices.append(linkIndex(for: value))
        }
        return indices
    }

    nonisolated static func containsLink(_ text: String) -> Bool {
        text.range(of: #"https?://\S+|www\.\S+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func matchingIDs(in rows: [HistoryRow], query: String, linksOnly: Bool, store: HistoryStore) async -> Set<UUID>? {
        var result = Set<UUID>()
        let revision = store.revision
        for start in stride(from: 0, to: rows.count, by: 32) {
            guard !Task.isCancelled, revision == store.revision else { return nil }
            let batch = rows[start..<min(start + 32, rows.count)]
            let missing = batch.filter { row in
                guard row.supportsPlainText else { return false }
                if linksOnly {
                    guard let linked = store.linkFlag(for: row) else { return true }
                    if !linked { return false }
                }
                return !query.isEmpty && !matchesMetadata(row, query: query)
            }
            store.prefetchText(missing)
            let candidates = linksOnly ? batch.filter { store.containsLink($0) } : Array(batch)
            result.formUnion(filter(candidates, query: query, fullText: store.fullText(for:)).map(\.id))
            await Task.yield()
        }
        return result
    }
}
