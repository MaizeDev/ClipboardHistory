//
//  FileThumbnailService.swift
//  ClipboardHistory
//

import AppKit
import QuickLookThumbnailing

@MainActor
final class FileThumbnailService {

    static let shared = FileThumbnailService()

    private let cache = NSCache<NSString, NSImage>()

    /// 同一个文件同时被多张卡片请求时，共用同一个 Quick Look 请求。
    private var inFlightTasks: [String: Task<NSImage?, Never>] = [:]

    private init() {
        cache.countLimit = 100
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func removeAll() {
        for task in inFlightTasks.values { task.cancel() }
        inFlightTasks.removeAll()
        cache.removeAllObjects()
    }

    func thumbnail(for fileURL: URL) async -> NSImage? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let date = attrs[.modificationDate] as? Date, let inode = attrs[.systemFileNumber] as? NSNumber,
              let size = attrs[.size] as? NSNumber else { return nil }
        let key = "\(inode):\(size):\(date.timeIntervalSinceReferenceDate):\(fileURL.path)"
        let cacheKey = key as NSString

        if let cachedImage = cache.object(forKey: cacheKey) {
            return cachedImage
        }

        if let inFlightTask = inFlightTasks[key] {
            return await inFlightTask.value
        }

        let task = Task<NSImage?, Never> {
            guard !Task.isCancelled else { return nil }

            let request = QLThumbnailGenerator.Request(
                fileAt: fileURL,
                size: CGSize(width: 320, height: 220),
                scale: NSScreen.main?.backingScaleFactor ?? 2,
                representationTypes: .thumbnail
            )

            do {
                let representation = try await QLThumbnailGenerator.shared
                    .generateBestRepresentation(for: request)

                guard !Task.isCancelled else {
                    return nil
                }

                let image = representation.nsImage

                let pixelWidth = Int(image.size.width * 2)
                let pixelHeight = Int(image.size.height * 2)

                cache.setObject(
                    image,
                    forKey: cacheKey,
                    cost: max(pixelWidth * pixelHeight * 4, 1)
                )

                return image
            } catch {
                return nil
            }
        }

        inFlightTasks[key] = task

        let image = await task.value
        if inFlightTasks[key] == task { inFlightTasks[key] = nil }

        return image
    }
}
