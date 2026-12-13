//
//  RichTextPreviewView.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI

struct RichTextPreviewView: NSViewRepresentable {
    let attributedString: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let textView = PreviewTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 16, height: 16)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: 480,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }

        scrollView.scrollerStyle = NSScroller.preferredScrollerStyle
        let contentWidth = max(scrollView.contentSize.width, 1)
        textView.setFrameSize(NSSize(width: contentWidth, height: textView.frame.height))
        textView.textContainer?.containerSize = NSSize(
            width: contentWidth,
            height: CGFloat.greatestFiniteMagnitude
        )

        if !textView.attributedString().isEqual(to: attributedString) {
            textView.textStorage?.setAttributedString(attributedString)
            textView.scrollToBeginningOfDocument(nil)
        }
    }
}

private final class PreviewTextView: NSTextView {
    override var acceptsFirstResponder: Bool { false }
}
