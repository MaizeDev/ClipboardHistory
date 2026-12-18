//
//  DragImageRenderer.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI

@MainActor
enum DragImageRenderer {

    static func image(for item: HistoryItem) -> NSImage? {
        switch item.type {
        case .text, .rtf:
            guard let text = item.textContent else {
                return nil
            }
            let dark = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return textCard(text, item: item, scheme: dark ? .dark : .light)

        case .image:
            guard let image = item.imageContent else {
                return nil
            }
            return imageThumbnail(image)

        case .fileURL:
            let row = HistoryRow(item: item)
            let existingURLs = row.fileURLs.enumerated().compactMap { index, url in
                row.copiedFileIndices.contains(index) || FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
            guard let first = existingURLs.first else {
                return nil
            }
            return fileCard(first: first, count: existingURLs.count)

        case .unknown:
            return nil
        }
    }

    static func textCard(_ text: String, item: HistoryItem, scheme: ColorScheme) -> NSImage? {
        // Limit layout work to a short excerpt. The pasteboard still gets the original content.
        let lines = text.prefix(512).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let card = TextDragCard(title: lines.first ?? "文字内容",
                                summary: lines.dropFirst().joined(separator: "\n"),
                                bundleID: item.sourceBundleID, source: item.sourceAppName)
        let renderer = ImageRenderer(content: card.environment(\.colorScheme, scheme))
        renderer.scale = 2
        // App icons can introduce HDR color profiles. Composite into an SDR drag image.
        guard let pixels = renderer.cgImage else { return nil }
        let size = CGSize(width: CGFloat(pixels.width) / renderer.scale, height: CGFloat(pixels.height) / renderer.scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels.width, height: pixels.height,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return NSImage(cgImage: pixels, size: size)
        }
        context.draw(pixels, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        return NSImage(cgImage: context.makeImage() ?? pixels, size: size)
    }

    private static func imageThumbnail(_ source: NSImage) -> NSImage {
        let longest: CGFloat = 160
        let sourceSize = source.size
        let scale = min(
            longest / max(sourceSize.width, 1),
            longest / max(sourceSize.height, 1),
            1
        )
        let imageSize = NSSize(
            width: max(1, sourceSize.width * scale),
            height: max(1, sourceSize.height * scale)
        )
        let padding: CGFloat = 6
        let size = NSSize(
            width: imageSize.width + padding * 2,
            height: imageSize.height + padding * 2
        )

        return draw(size: size) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
            path.fill()

            source.draw(
                in: NSRect(
                    x: padding,
                    y: padding,
                    width: imageSize.width,
                    height: imageSize.height
                ),
                from: .zero,
                operation: .sourceOver,
                fraction: 1,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high]
            )
        }
    }

    private static func fileCard(first: URL, count: Int) -> NSImage {
        let size = NSSize(width: 240, height: 58)
        let icon = NSWorkspace.shared.icon(forFile: first.path)
        icon.size = NSSize(width: 36, height: 36)
        let title = count > 1
            ? "\(first.lastPathComponent) 等 \(count) 个文件"
            : first.lastPathComponent
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]

        return draw(size: size) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
            NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
            path.fill()
            NSColor.separatorColor.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 1
            path.stroke()

            icon.draw(in: NSRect(x: 11, y: 11, width: 36, height: 36))
            (title as NSString).draw(
                in: NSRect(x: 57, y: 20, width: 170, height: 20),
                withAttributes: attributes
            )
        }
    }

    private static func draw(
        size: NSSize,
        drawing: (NSRect) -> Void
    ) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }
        drawing(NSRect(origin: .zero, size: size))
        return image
    }
}

private struct TextDragCard: View {
    let title: String
    let summary: String
    let bundleID: String
    let source: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightTheme.rowRadius, style: .continuous)
        HStack(spacing: 10) {
            if bundleID.isEmpty {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Image(nsImage: HistoryPreviewCache.shared.sourceIcon(bundleID: bundleID, fallbackDescription: source))
                    .resizable().scaledToFit().frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title)
                    .font(SpotlightTheme.titleFont)
                    .lineLimit(summary.isEmpty ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                if !summary.isEmpty {
                    Text(verbatim: summary)
                        .font(SpotlightTheme.subtitleFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 238, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize()
        .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
    }
}
