import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Only inspect recent, local images immediately inside a user-selected folder.
/// Never infer a path from timestamps or a filename alone.
nonisolated enum ScreenshotMatcher {
    static func match(_ data: Data, in folder: URL, at date: Date) -> URL? {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
                                        .fileSizeKey, .isUbiquitousItemKey]
        guard (try? folder.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == true,
              let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else { return nil }
        var match: URL?
        var pixels: SHA256.Digest?
        var count = 0
        for url in entries {
            if Task.isCancelled { return nil }
            guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
                  let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                  info.isSymbolicLink != true, info.isUbiquitousItem != true,
                  let modified = info.contentModificationDate, abs(modified.timeIntervalSince(date)) <= 5,
                  let size = info.fileSize, size <= 20 * 1024 * 1024 else { continue }
            count += 1
            guard count <= 8 else { return nil }
            guard let candidate = try? Data(contentsOf: url) else { continue }
            if candidate != data {
                if pixels == nil { pixels = normalizedPixels(data) }
                guard let pixels, normalizedPixels(candidate) == pixels else { continue }
            }
            if match != nil { return nil }
            match = url
        }
        return match
    }

    // The pasteboard may contain TIFF while the saved file is PNG.
    private static func normalizedPixels(_ data: Data) -> SHA256.Digest? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width > 0, image.height > 0, image.width <= 12_000_000 / image.height,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var hash = SHA256()
        hash.update(data: Data("\(image.width)x\(image.height):".utf8))
        hash.update(bufferPointer: UnsafeRawBufferPointer(start: bytes, count: image.width * image.height * 4))
        return hash.finalize()
    }
}
