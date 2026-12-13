//
//  RichTextPreviewConverter.swift
//  ClipboardHistory
//

import AppKit
import Foundation

struct RichTextPreviewContent: @unchecked Sendable {
    let attributedString: NSAttributedString
    let backgroundColor: NSColor
}

enum RichTextPreviewConverter {

    // 限制富文本解析输入，避免超大 RTF/RTFD 在后台解析时占用过多内存。
    nonisolated private static let maximumRichTextBytes = 2 * 1024 * 1024
    nonisolated static let maximumCharacters = 20_000

    nonisolated private static let targetBodyFontSize: CGFloat = 13
    nonisolated private static let darkBackground = NSColor(calibratedWhite: 0.10, alpha: 1)
    nonisolated private static let lightBackground = NSColor(calibratedWhite: 0.96, alpha: 1)

    static func convert(
        primaryType: ClipboardContentType,
        primaryData: Data,
        formats: [StoredFormat]
    ) async -> RichTextPreviewContent? {
        if let source = richTextSource(
            primaryType: primaryType,
            primaryData: primaryData,
            formats: formats
        ) {
            return await convertRichText(source)
        }

        guard let html = formats.first(where: { $0.type == "public.html" }) else {
            return nil
        }

        let htmlData = html.data
        return await Task { @MainActor in
            convertHTML(htmlData)
        }.value
    }

    private enum RichTextSource: Sendable {
        case rtf(Data)
        case rtfd(Data)
    }

    nonisolated private static func richTextSource(
        primaryType: ClipboardContentType,
        primaryData: Data,
        formats: [StoredFormat]
    ) -> RichTextSource? {
        if primaryType == .rtf {
            return .rtf(primaryData)
        }

        if let rtf = formats.first(where: { $0.type == "public.rtf" }) {
            return .rtf(rtf.data)
        }

        if let rtfd = formats.first(where: {
            $0.type == "public.rtfd"
                || $0.type == "com.apple.rtfd"
                || $0.type == "com.apple.flat-rtfd"
        }) {
            return .rtfd(rtfd.data)
        }

        return nil
    }

    nonisolated private static func convertRichText(
        _ source: RichTextSource
    ) async -> RichTextPreviewContent? {
        switch source {
        case .rtf(let data), .rtfd(let data):
            guard data.count <= maximumRichTextBytes else {
                return nil
            }
        }

        return await Task.detached(priority: .userInitiated) {
            let parsed: (NSAttributedString, [NSAttributedString.DocumentAttributeKey: Any])?

            switch source {
            case .rtf(let data):
                var attributes: NSDictionary?
                guard let value = NSAttributedString(
                    rtf: data,
                    documentAttributes: &attributes
                ) else {
                    return nil
                }
                parsed = (value, documentAttributes(from: attributes))

            case .rtfd(let data):
                var attributes: NSDictionary?
                guard let value = NSAttributedString(
                    rtfd: data,
                    documentAttributes: &attributes
                ) else {
                    return nil
                }
                parsed = (value, documentAttributes(from: attributes))
            }

            guard let parsed else {
                return nil
            }

            return makePreview(
                attributedString: parsed.0,
                documentAttributes: parsed.1
            )
        }.value
    }

    @MainActor
    private static func convertHTML(_ data: Data) -> RichTextPreviewContent? {
        let limitedData = limitedHTMLData(data)
        var attributes: NSDictionary?

        guard let parsed = try? NSAttributedString(
            data: limitedData,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue
            ],
            documentAttributes: &attributes
        ) else {
            return nil
        }

        return makePreview(
            attributedString: parsed,
            documentAttributes: documentAttributes(from: attributes)
        )
    }

    private static func limitedHTMLData(_ data: Data) -> Data {
        guard let html = String(data: data, encoding: .utf8) else {
            return Data(data.prefix(maximumCharacters * 8))
        }

        let inputLimit = maximumCharacters * 8
        guard html.count > inputLimit else {
            return data
        }

        let prefix = String(html.prefix(inputLimit))
        let safePrefix: String
        if let lastTagStart = prefix.lastIndex(of: "<"),
           prefix[lastTagStart...].contains(where: { !$0.isWhitespace && $0 != "<" && $0 != "/" }) {
            safePrefix = String(prefix[..<lastTagStart])
        } else {
            safePrefix = prefix
        }
        return Data(safePrefix.utf8)
    }

    nonisolated private static func makePreview(
        attributedString: NSAttributedString,
        documentAttributes: [NSAttributedString.DocumentAttributeKey: Any]
    ) -> RichTextPreviewContent? {
        guard attributedString.length > 0 else {
            return nil
        }

        let visibleLength = min(attributedString.length, maximumCharacters)
        let limited = NSMutableAttributedString(
            attributedString: attributedString.attributedSubstring(
                from: NSRange(location: 0, length: visibleLength)
            )
        )

        normalizeFontSizes(in: limited)

        let backgroundColor = sourceBackgroundColor(
            in: limited,
            documentAttributes: documentAttributes
        ) ?? inferredBackgroundColor(for: limited)

        return RichTextPreviewContent(
            attributedString: limited,
            backgroundColor: backgroundColor
        )
    }

    nonisolated private static func normalizeFontSizes(in value: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: value.length)
        var weightedSize: CGFloat = 0
        var weightedCount: CGFloat = 0

        value.enumerateAttribute(.font, in: fullRange) { attribute, range, _ in
            guard let font = attribute as? NSFont else {
                return
            }
            weightedSize += font.pointSize * CGFloat(range.length)
            weightedCount += CGFloat(range.length)
        }

        let representativeSize = weightedCount > 0
            ? weightedSize / weightedCount
            : NSFont.systemFontSize
        let scale = targetBodyFontSize / max(representativeSize, 1)

        value.enumerateAttribute(.font, in: fullRange) { attribute, range, _ in
            guard let font = attribute as? NSFont else {
                value.addAttribute(
                    .font,
                    value: NSFont.systemFont(ofSize: targetBodyFontSize),
                    range: range
                )
                return
            }

            let newSize = max(9, min(font.pointSize * scale, 30))
            let resized = NSFontManager.shared.convert(font, toSize: newSize)
            value.addAttribute(.font, value: resized, range: range)
        }
    }

    nonisolated private static func sourceBackgroundColor(
        in value: NSAttributedString,
        documentAttributes: [NSAttributedString.DocumentAttributeKey: Any]
    ) -> NSColor? {
        if let documentColor = documentAttributes[.backgroundColor] as? NSColor {
            return documentColor
        }

        let fullRange = NSRange(location: 0, length: value.length)
        var weightedRed: CGFloat = 0
        var weightedGreen: CGFloat = 0
        var weightedBlue: CGFloat = 0
        var weightedAlpha: CGFloat = 0
        var weight: CGFloat = 0

        value.enumerateAttribute(.backgroundColor, in: fullRange) { attribute, range, _ in
            guard let color = resolvedRGBColor(attribute as? NSColor) else {
                return
            }

            let rangeWeight = CGFloat(range.length)
            weightedRed += color.redComponent * rangeWeight
            weightedGreen += color.greenComponent * rangeWeight
            weightedBlue += color.blueComponent * rangeWeight
            weightedAlpha += color.alphaComponent * rangeWeight
            weight += rangeWeight
        }

        guard weight > 0 else {
            return nil
        }

        return NSColor(
            calibratedRed: weightedRed / weight,
            green: weightedGreen / weight,
            blue: weightedBlue / weight,
            alpha: weightedAlpha / weight
        )
    }

    nonisolated private static func inferredBackgroundColor(for value: NSAttributedString) -> NSColor {
        let fullRange = NSRange(location: 0, length: value.length)
        var luminanceTotal: CGFloat = 0
        var weight: CGFloat = 0

        value.enumerateAttribute(.foregroundColor, in: fullRange) { attribute, range, _ in
            guard let color = resolvedRGBColor(attribute as? NSColor) else {
                return
            }

            let rangeWeight = CGFloat(range.length)
            let luminance = 0.2126 * color.redComponent
                + 0.7152 * color.greenComponent
                + 0.0722 * color.blueComponent
            luminanceTotal += luminance * rangeWeight
            weight += rangeWeight
        }

        guard weight > 0 else {
            return lightBackground
        }

        return (luminanceTotal / weight) < 0.52 ? lightBackground : darkBackground
    }

    nonisolated private static func resolvedRGBColor(_ color: NSColor?) -> NSColor? {
        color?.usingColorSpace(.deviceRGB)
    }

    nonisolated private static func documentAttributes(
        from attributes: NSDictionary?
    ) -> [NSAttributedString.DocumentAttributeKey: Any] {
        guard let attributes else {
            return [:]
        }

        var result: [NSAttributedString.DocumentAttributeKey: Any] = [:]
        for (key, value) in attributes {
            if let key = key as? NSAttributedString.DocumentAttributeKey {
                result[key] = value
            }
        }
        return result
    }
}
