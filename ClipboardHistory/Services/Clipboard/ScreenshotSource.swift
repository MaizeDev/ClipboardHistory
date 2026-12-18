import Foundation
import ImageIO

/// Attribution is only a display hint. It must never replace the privacy checks
/// against the declared writer and recent foreground applications.
enum ScreenshotSource {
    static let cleanShot = "pl.maketheweb.cleanshotx"

    // CleanShot and other tools can write this generic Exif comment without
    // publishing their identity. It is not proof of a particular app.
    static let unidentified = "ClipboardHistory.screenshot"

    static func isMarkedScreenshot(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let comment = exif[kCGImagePropertyExifUserComment] as? String else { return false }
        return comment.trimmingCharacters(in: .whitespacesAndNewlines) == "Screenshot"
    }

    static func hint(types: [String], filename: String?) -> String? {
        if types.contains(where: { $0.lowercased().contains("cleanshot") })
            || filename?.hasPrefix("CleanShot ") == true {
            return cleanShot
        }
        if types.contains(where: { $0.hasPrefix("com.apple.screencapture") }) {
            return "com.apple.screencaptureui"
        }
        return nil
    }

    static func imageSource(declared: String?, hint: String?, panelActive: Bool,
                            fileCopy: Bool, ownID: String?) -> String? {
        if let declared { return declared }
        if let hint { return hint }
        if fileCopy { return nil }
        return panelActive ? ownID : nil
    }
}
