//
//  MarkdownDetector.swift
//  ClipboardHistory
//

import Foundation

enum MarkdownDetector {

    static func resemblesMarkdown(_ text: String) -> Bool {
        var markerKinds = 0

        if text.range(of: #"(?m)^\s{0,3}#{1,6}\s+\S"#, options: .regularExpression) != nil {
            markerKinds += 1
        }
        if text.range(of: #"(?m)^\s*[-*+]\s+\S"#, options: .regularExpression) != nil {
            markerKinds += 1
        }
        if text.range(of: #"(?m)^\s*\d+\.\s+\S"#, options: .regularExpression) != nil {
            markerKinds += 1
        }
        if text.contains("```") {
            markerKinds += 1
        }
        if text.range(of: #"\*\*[^*\n]+\*\*"#, options: .regularExpression) != nil {
            markerKinds += 1
        }
        if text.range(of: #"\[[^\]\n]+\]\([^\)\n]+\)"#, options: .regularExpression) != nil {
            markerKinds += 1
        }

        return markerKinds >= 2
    }
}
