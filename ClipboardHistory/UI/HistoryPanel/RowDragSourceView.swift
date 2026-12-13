//
//  RowDragSourceView.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI

struct RowDragSourceView: NSViewRepresentable {

    let item: HistoryRow
    let onSelect: () -> Void
    let onDoubleClick: () -> Void
    let onBeginDrag: (_ item: HistoryRow, _ event: NSEvent, _ sourceView: NSView) -> Bool

    func makeNSView(context: Context) -> RowMouseTrackingView {
        let view = RowMouseTrackingView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: RowMouseTrackingView, context: Context) {
        update(nsView)
    }

    private func update(_ view: RowMouseTrackingView) {
        view.item = item
        view.onSelect = onSelect
        view.onDoubleClick = onDoubleClick
        view.onBeginDrag = onBeginDrag
    }
}

final class RowMouseTrackingView: NSView {

    var item: HistoryRow?
    var onSelect: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onBeginDrag: ((HistoryRow, NSEvent, NSView) -> Bool)?

    private var mouseDownLocation: NSPoint?
    private var mouseDownClickCount = 0
    private var didBeginDrag = false
    private let dragThreshold: CGFloat = 4

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, alphaValue > 0 else {
            return nil
        }

        switch NSApp.currentEvent?.type {
        case .rightMouseDown, .rightMouseUp, .scrollWheel,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return nil
        default:
            return super.hitTest(point)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard event.buttonNumber == 0 else {
            super.mouseDown(with: event)
            return
        }

        mouseDownLocation = convert(event.locationInWindow, from: nil)
        mouseDownClickCount = event.clickCount
        didBeginDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didBeginDrag,
              let start = mouseDownLocation,
              let item else {
            return
        }

        let current = convert(event.locationInWindow, from: nil)
        let distance = hypot(current.x - start.x, current.y - start.y)
        guard distance >= dragThreshold else {
            return
        }

        didBeginDrag = onBeginDrag?(item, event, self) ?? false
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownLocation = nil
            mouseDownClickCount = 0
            didBeginDrag = false
        }

        guard !didBeginDrag else {
            return
        }

        if mouseDownClickCount >= 2 {
            onDoubleClick?()
        } else {
            onSelect?()
        }
    }
}
