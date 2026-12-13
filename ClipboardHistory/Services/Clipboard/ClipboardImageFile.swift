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

    static func imageData(from url: URL) -> Data? {
        guard url.isFileURL,
              let type = UTType(filenameExtension: url.pathExtension),
              type.conforms(to: .image),
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }

        return data
    }
}
