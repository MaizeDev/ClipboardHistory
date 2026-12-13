//
//  DragPayloadBuilder.swift
//  ClipboardHistory
//

import AppKit

@MainActor
struct DragPayload {
    let draggingItems: [NSDraggingItem]
}

@MainActor
enum DragPayloadBuilder {

    static func build(
        item: HistoryItem,
        mode: ClipboardCopyMode,
        mouseLocation: NSPoint,
        tempFileStore: DragTempFileStore? = nil
    ) -> DragPayload? {
        let tempFileStore = tempFileStore ?? .shared

        guard item.type != .unknown,
              let preview = DragImageRenderer.image(for: item) else {
            return nil
        }

        let pasteboardName = NSPasteboard.Name(
            "ClipboardHistory.drag.\(UUID().uuidString)"
        )
        let pasteboard = NSPasteboard(name: pasteboardName)
        defer { pasteboard.releaseGlobally() }
        // 复用正式复制路径来决定默认模式下应暴露哪些格式。
        guard PasteService(pasteboard: pasteboard).copy(item: item, mode: mode) else {
            return nil
        }

        var pasteboardItems = cloneItems(from: pasteboard)
        pasteboard.clearContents()

        if item.type == .image {
            guard let image = item.imageContent,
                  let pngURL = tempFileStore.makePNGFile(for: image) else {
                return nil
            }

            guard let pngData = try? Data(contentsOf: pngURL) else {
                try? FileManager.default.removeItem(at: pngURL)
                return nil
            }

            let target = pasteboardItems.first ?? NSPasteboardItem()
            target.setData(pngData, forType: .png)
            target.setString(pngURL.absoluteString, forType: .fileURL)
            pasteboardItems = [target]
        }

        guard !pasteboardItems.isEmpty else {
            return nil
        }

        let draggingFrame = draggingFrame(
            imageSize: preview.size,
            centeredAt: mouseLocation
        )

        let draggingItems = pasteboardItems.map { pasteboardItem in
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            draggingItem.setDraggingFrame(draggingFrame, contents: preview)
            return draggingItem
        }

        return DragPayload(draggingItems: draggingItems)
    }

    static func draggingFrame(imageSize: NSSize, centeredAt point: NSPoint) -> NSRect {
        NSRect(
            x: point.x - imageSize.width / 2,
            y: point.y - imageSize.height / 2,
            width: imageSize.width,
            height: imageSize.height
        )
    }

    private static func cloneItems(from pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { source in
            let target = NSPasteboardItem()
            for type in source.types {
                if let data = source.data(forType: type) {
                    target.setData(data, forType: type)
                } else if let string = source.string(forType: type) {
                    target.setString(string, forType: type)
                }
            }
            return target
        }
    }
}
