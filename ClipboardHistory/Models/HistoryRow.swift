//
//  HistoryRow.swift
//  ClipboardHistory
//

import CryptoKit
import Foundation

/// 一条历史记录在界面上用到的轻量副本。
///
/// 界面（列表、卡片）只读取它，不再直接持有 SwiftData 的 `HistoryItem`：
/// - 记录被删除后，界面里不会残留指向“已失效对象”的引用；
/// - 它不包含图片、文字等大数据，列表常驻内存的开销很小；
/// - 界面和数据库解耦之后，以后重新设计界面也不会碰到数据层。
///
/// 需要文字预览、缩略图或者执行操作时，用 `id` 到 `HistoryStore` 里按需取回。
struct HistoryRow: Identifiable, Equatable, Sendable {

    let id: UUID
    let type: ClipboardContentType
    let timestamp: Date
    let sourceAppName: String
    let sourceBundleID: String
    let isPinned: Bool
    let pinnedAt: Date?
    let isFavorite: Bool
    let favoritedAt: Date?
    let contentHash: String
    let previewKey: String

    /// 文件类型记录里的所有文件。其他类型为空数组。
    let fileURLs: [URL]
    let imageURL: URL?
    let copiedFileIndices: Set<Int>
    let hasPreviousCopies: Bool
    let canBeInvalid: Bool
    var isProtected: Bool { isPinned || isFavorite }
    nonisolated var originalURLs: [URL] { imageURL.map { [$0] } ?? fileURLs }

    init(item: HistoryItem) {
        id = item.id
        type = item.type
        timestamp = item.timestamp
        sourceAppName = item.sourceAppName
        sourceBundleID = item.sourceBundleID
        isPinned = item.isPinned
        pinnedAt = item.pinnedAt
        isFavorite = item.isFavorite
        favoritedAt = item.favoritedAt
        contentHash = item.contentHash
        let metadata = item.type == .image ? item.formats : []
        imageURL = metadata.first(where: { $0.type == HistoryFiles.imagePath })
            .flatMap { String(data: $0.data, encoding: .utf8) }
            .flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
        let types = item.type == .fileURL ? StoredFormats.types(item.formatsData) : []
        hasPreviousCopies = types.contains(HistoryFiles.previousBatch)
        copiedFileIndices = Set(types.compactMap { type -> Int? in
            guard type.hasPrefix(HistoryFiles.snapshot) else { return nil }
            return Int(type.dropFirst(HistoryFiles.snapshot.count))
        })
        if item.type != .fileURL, let formatsData = item.formatsData {
            // 附加格式会改变富文本预览；摘要用于在轻量行模型中识别其变化。
            let digest = SHA256.hash(data: formatsData).prefix(8)
            previewKey = item.contentHash + ":" + digest.map {
                String(format: "%02x", $0)
            }.joined()
        } else {
            previewKey = item.contentHash
        }
        fileURLs = item.fileURLs
        // Never infer absence of a snapshot from failed decoding or a partial path payload.
        canBeInvalid = item.type == .fileURL && item.formatsData == nil && !fileURLs.isEmpty
            && FileURLPayload.encode(fileURLs) == item.contentData
    }

    /// 第一个文件。
    var fileURL: URL? {
        fileURLs.first
    }

    /// 只有文字和富文本才能“纯文本复制”。
    var supportsPlainText: Bool {
        type == .text || type == .rtf
    }
}
