//
//  PanelDragCoordinator.swift
//  ClipboardHistory
//

import AppKit

@MainActor
final class PanelDragCoordinator: NSObject, NSDraggingSource {

    private weak var panel: HistoryPanel?
    private let store: HistoryStore
    private let preferences: AppPreferences
    private let tempFileStore: DragTempFileStore

    private(set) var isDragging = false

    init(
        panel: HistoryPanel,
        store: HistoryStore,
        preferences: AppPreferences,
        tempFileStore: DragTempFileStore? = nil
    ) {
        self.panel = panel
        self.store = store
        self.preferences = preferences
        self.tempFileStore = tempFileStore ?? .shared
    }

    @discardableResult
    func beginDrag(
        row: HistoryRow,
        event: NSEvent,
        sourceView: NSView
    ) -> Bool {
        guard !isDragging,
              let item = store.item(id: row.id),
              let payload = DragPayloadBuilder.build(
                item: item,
                mode: preferences.defaultCopyMode,
                mouseLocation: sourceView.convert(event.locationInWindow, from: nil),
                tempFileStore: tempFileStore
              ) else {
            return false
        }

        isDragging = true

        let session = sourceView.beginDraggingSession(
            with: payload.draggingItems,
            event: event,
            source: self
        )
        session.animatesToStartingPositionsOnCancelOrFail = false
        panel?.beginDragPresentation()
        return true
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        guard isDragging else {
            return
        }

        isDragging = false
        tempFileStore.cleanupAfterDrag(succeeded: operation != [])

        if operation != [] && preferences.closePanelAfterDrag {
            panel?.finishSuccessfulDrag()
        } else {
            panel?.restoreAfterDrag()
        }
    }
}
