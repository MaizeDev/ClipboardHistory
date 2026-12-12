//
//  HistoryPanelListRow.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI

struct HistoryPanelListRow: View {

    @Environment(HistoryStore.self) private var store

    let item: HistoryRow
    let isSelected: Bool
    let referenceDate: Date
    let shortcutNumber: Int?

    @State private var imageThumbnail: NSImage?

    var body: some View {
        HStack(spacing: 14) {
            leadingVisual
                .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if item.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Color.accentColor)
                    }
                    Text(title)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if item.isFavorite {
                        Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow)
                    }
                }

                Text(summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(item.sourceAppName.isEmpty ? "未知来源" : item.sourceAppName)
                    Text("·")
                    Text(HistoryRelativeTimeFormatter.string(from: item.timestamp, relativeTo: referenceDate))
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let shortcutNumber {
                Text("⌘\(shortcutNumber)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 78)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.13) : .clear)
        }
        .contentShape(RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(item.sourceAppName)，\(item.type.displayName)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: item.contentHash) {
            guard item.type == .image, store.cachedThumbnail(for: item) == nil else { return }
            imageThumbnail = await store.thumbnail(for: item)
        }
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if item.type == .image, let thumbnail = store.cachedThumbnail(for: item) ?? imageThumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 9))
        } else {
            Image(nsImage: HistoryPreviewCache.shared.sourceIcon(bundleID: item.sourceBundleID, fallbackDescription: item.sourceAppName))
                .resizable()
                .scaledToFit()
                .padding(3)
        }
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
