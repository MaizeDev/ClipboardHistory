//
//  HistoryPanelSection.swift
//  ClipboardHistory
//

enum HistoryPanelSection: String, CaseIterable, Identifiable, Equatable {
    case history
    case favorites

    var id: Self {
        self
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
    case file
    case other

    var id: Self { self }

    var title: String {
        switch self {
        case .all: "全部"
        case .text: "文字"
        case .image: "图片"
        case .file: "文件"
        case .other: "其他"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .text: "text.alignleft"
        case .image: "photo"
        case .file: "doc"
        case .other: "ellipsis"
        }
    }

    func includes(_ type: ClipboardContentType) -> Bool {
        switch self {
        case .all: true
        case .text: type == .text || type == .rtf
        case .image: type == .image
        case .file: type == .fileURL
        case .other: type == .unknown
        }
    }
}
