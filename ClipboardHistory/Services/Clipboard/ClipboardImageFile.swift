//
//  ClipboardImageFile.swift
//  ClipboardHistory
//

import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Finder usually places a copied image file on the pasteboard as a file URL,
/// not as PNG/TIFF image bytes. Detect that case and load the actual image data
/// so it behaves like an image copy rather than a generic file copy.
enum ClipboardImageFile {

    nonisolated static func imageData(from url: URL, maximumBytes: Int = 20 * 1024 * 1024) -> Data? {
        guard url.isFileURL,
              let type = UTType(filenameExtension: url.pathExtension),
              type.conforms(to: .image),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size > 0 else { return nil }
        if size > maximumBytes {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return downscale(source, maximumBytes: maximumBytes)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: size + 1), data.count == size,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        return data
    }

    nonisolated static func downscale(_ data: Data, maximumBytes: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return downscale(source, maximumBytes: maximumBytes)
    }

    private nonisolated static func downscale(_ source: CGImageSource, maximumBytes: Int) -> Data? {
        for dimension in [2560, 1920, 1280, 960] {
            guard !Task.isCancelled else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: dimension,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { continue }
            let opaque = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast, .alphaOnly].contains(image.alphaInfo)
            let type = opaque ? UTType.jpeg : UTType.png
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil)
            else { continue }
            let properties: [CFString: Any] = opaque ? [kCGImageDestinationLossyCompressionQuality: 0.82] : [:]
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
            if CGImageDestinationFinalize(destination), output.length <= maximumBytes { return output as Data }
        }
        return nil
    }
}
