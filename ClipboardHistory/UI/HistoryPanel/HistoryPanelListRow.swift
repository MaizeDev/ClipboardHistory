//
//  HistoryPanelListRow.swift
//  ClipboardHistory
//

import SwiftUI

struct HistoryPanelListRow: View {

    @Environment(HistoryStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: HistoryRow
    let isSelected: Bool
    let referenceDate: Date
    let shortcutNumber: Int?

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 14) {
            leadingVisual
                .frame(width: SpotlightTheme.iconSize, height: SpotlightTheme.iconSize)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if item.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Color.accentColor)
                    }
                    Text(title)
                        .font(SpotlightTheme.titleFont)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if item.isFavorite {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow)
                    }
                }

                Text(summary)
                    .font(SpotlightTheme.subtitleFont)
                    .foregroundStyle(SpotlightTheme.secondary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(item.sourceAppName.isEmpty ? "未知来源" : item.sourceAppName)
                    Text("·")
                    Text(HistoryRelativeTimeFormatter.string(from: item.timestamp, relativeTo: referenceDate))
                }
                .font(.system(size: 11))
                .foregroundStyle(SpotlightTheme.tertiary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let shortcutNumber {
                Text("⌘\(shortcutNumber)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SpotlightTheme.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: SpotlightTheme.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: SpotlightTheme.rowRadius, style: .continuous)
                .fill(isSelected ? SpotlightTheme.rowSelected : isHovered ? SpotlightTheme.rowHover : .clear)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(item.sourceAppName)，\(item.type.displayName)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var leadingVisual: some View {
        Image(nsImage: HistoryPreviewCache.shared.sourceIcon(bundleID: item.sourceBundleID, fallbackDescription: item.sourceAppName))
            .resizable()
            .scaledToFit()
            .padding(3)
    }

    private var title: String {
        switch item.type {
        case .text, .rtf:
            let firstLine = store.previewText(for: item)?
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return firstLine.flatMap { $0.isEmpty ? nil : $0 } ?? "文字内容"
        case .image: return "图片"
        case .fileURL:
            guard let fileName = item.fileURLs.first?.lastPathComponent else { return "文件" }
            return item.fileURLs.count > 1 ? "\(fileName) 等 \(item.fileURLs.count) 个文件" : fileName
        case .unknown: return "剪贴板内容"
        }
    }

    private var summary: String {
        switch item.type {
        case .text, .rtf:
            let text = store.previewText(for: item) ?? ""
            let firstLine = text.components(separatedBy: .newlines).first ?? ""
            if firstLine == title {
                return text.components(separatedBy: .newlines).dropFirst().first ?? "文字记录"
            }
            return firstLine
        case .image: return "图片记录 · 选择以预览"
        case .fileURL: return item.fileURLs.first?.path ?? "文件记录"
        case .unknown: return "其他剪贴板内容"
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
