//
//  HistoryPanelSection.swift
//  ClipboardHistory
//

import Foundation

enum HistoryPanelSection: String, CaseIterable, Identifiable, Equatable {
    case history
    case favorites

    var id: Self {
        self
    }

    func includes(_ row: HistoryRow, type: HistoryPanelTypeFilter = .all, app: String? = nil) -> Bool {
        (self == .history || row.isFavorite) && type.includes(row)
            && (app == nil || row.sourceBundleID == app)
    }

    func rows(in rows: [HistoryRow]) -> [HistoryRow] {
        self == .favorites ? rows.filter { includes($0) } : rows
    }

    var title: String {
        switch self {
        case .history:
            "历史"
        case .favorites:
            "收藏"
        }
    }

    var systemImage: String {
        switch self {
        case .history:
            "clock.arrow.circlepath"
        case .favorites:
            "star.fill"
        }
    }
}

enum HistoryPanelTypeFilter: String, CaseIterable, Identifiable, Equatable {
    case all
    case text
    case image
    case link
    case file
    case other
    case app

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "全部"
        case .text: "文字"
        case .image: "图片"
        case .link: "链接"
        case .file: "文件"
        case .other: "其他"
        case .app: "App"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .text: "text.alignleft"
        case .image: "photo"
        case .link: "link"
        case .file: "doc"
        case .other: "ellipsis"
        case .app: "app"
        }
    }

    /// Cheap candidates only. The link filter checks full text in batches.
    func includes(_ row: HistoryRow) -> Bool {
        switch self {
        case .all: true
        case .text, .link: row.supportsPlainText
        case .image: row.type == .image
        case .file: row.type == .fileURL
        case .other: row.type == .unknown
        case .app: true
        }
    }

}
