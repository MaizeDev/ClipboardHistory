//
//  DragImageRenderer.swift
//  ClipboardHistory
//

import AppKit

@MainActor
enum DragImageRenderer {

    static func image(for item: HistoryItem) -> NSImage? {
        switch item.type {
        case .text, .rtf:
            guard let text = item.textContent else {
                return nil
            }
            return textCard(text)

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

    private static func textCard(_ text: String) -> NSImage {
        let width: CGFloat = 260
        let horizontalPadding: CGFloat = 14
        let verticalPadding: CGFloat = 11
        let font = NSFont.systemFont(ofSize: 13)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.maximumLineHeight = 18
        paragraph.minimumLineHeight = 18

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
        let attributed = NSAttributedString(
            string: normalized.isEmpty ? "文字内容" : normalized,
            attributes: attributes
        )
        let textWidth = width - horizontalPadding * 2
        let textHeight = min(
            ceil(attributed.boundingRect(
                with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height),
            54
        )
        let size = NSSize(
            width: width,
            height: max(40, textHeight + verticalPadding * 2)
        )

        return draw(size: size) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
            NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
            path.fill()
            NSColor.separatorColor.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 1
            path.stroke()

            attributed.draw(
                with: NSRect(
                    x: horizontalPadding,
                    y: verticalPadding,
                    width: textWidth,
                    height: textHeight
                ),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            )
        }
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
