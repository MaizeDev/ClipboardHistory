//
//  HistoryPanelListRow.swift
//  ClipboardHistory
//

import SwiftUI

struct HistoryPanelListRow: View {

    @Environment(HistoryStore.self)
    private var store

    let item: HistoryRow
    let isSelected: Bool
    let referenceDate: Date
    let shortcutNumber: Int?

    var body: some View {
        HStack(spacing: 11) {
            Circle()
                .fill(typeColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    if item.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.yellow)
                    }

                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                HStack(spacing: 5) {
                    Text(item.sourceAppName.isEmpty ? "未知来源" : item.sourceAppName)
                        .lineLimit(1)

                    Text("·")

                    Text(
                        HistoryRelativeTimeFormatter.string(
                            from: item.timestamp,
                            relativeTo: referenceDate
                        )
                    )
                    .lineLimit(1)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 3)

            if let shortcutNumber {
                Text("⌘\(shortcutNumber)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 53)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.13) : .clear)
        }
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 3, height: 28)
                    .padding(.leading, 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(item.sourceAppName)，\(item.type.displayName)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var title: String {
        switch item.type {
        case .text, .rtf:
            let preview = store.previewText(for: item)?
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let preview, !preview.isEmpty {
                return preview
            }
            return "文字内容"
        case .image:
            return "图片"
        case .fileURL:
            guard let firstFile = item.fileURLs.first?.lastPathComponent else {
                return "文件"
            }
            if item.fileURLs.count > 1 {
                return "\(firstFile) 等 \(item.fileURLs.count) 个文件"
            }
            return firstFile
        case .unknown:
            return "剪贴板内容"
        }
    }

    private var typeColor: Color {
        switch item.type {
        case .text, .rtf: Color.accentColor
        case .image: Color.purple
        case .fileURL: Color.orange
        case .unknown: Color.secondary
        }
    }
}

private extension ClipboardContentType {
    var displayName: String {
        switch self {
        case .text: "文字"
        case .rtf: "富文本"
        case .image: "图片"
        case .fileURL: "文件"
        case .unknown: "其他"
        }
    }
}
