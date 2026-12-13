//
//  DragTempFileStore.swift
//  ClipboardHistory
//

import AppKit
import Foundation

@MainActor
final class DragTempFileStore {

    static let shared = DragTempFileStore()

    private let fileManager: FileManager
    private let directoryURL: URL
    private let maximumAge: TimeInterval = 60 * 60
    private var filesCreatedForActiveDrag: Set<URL> = []

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        directoryURL = directory ?? fileManager.temporaryDirectory
            .appendingPathComponent("ClipboardHistory-Drag", isDirectory: true)
    }

    func makePNGFile(for image: NSImage) -> URL? {
        guard let data = Self.pngData(for: image) else {
            return nil
        }

        do {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )

            let url = directoryURL
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("png")
            try data.write(to: url, options: .atomic)
            filesCreatedForActiveDrag.insert(url)
            return url
        } catch {
            return nil
        }
    }

    // Some drop targets read the URL asynchronously, after the session ends.
    func cleanupAfterDrag(succeeded: Bool, now: Date = .now) {
        for url in filesCreatedForActiveDrag where !succeeded {
            try? fileManager.removeItem(at: url)
        }
        filesCreatedForActiveDrag.removeAll()
        cleanupExpiredFiles(now: now)
    }

    func cleanupExpiredFiles(now: Date = .now) {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for url in contents where !filesCreatedForActiveDrag.contains(url) {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let modificationDate = values?.contentModificationDate ?? .distantPast
            guard now.timeIntervalSince(modificationDate) > maximumAge else {
                continue
            }

            try? fileManager.removeItem(at: url)
        }
    }

    static func pngData(for image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }

        return bitmap.representation(using: .png, properties: [:])
    }
}
