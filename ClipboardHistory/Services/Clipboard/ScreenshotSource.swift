import Foundation

/// Attribution is only a display hint. It must never replace the privacy checks
/// against the declared writer and recent foreground applications.
enum ScreenshotSource {
    static let cleanShot = "pl.maketheweb.cleanshotx"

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
        if fileCopy { return nil }
        if let hint { return hint }
        return panelActive ? ownID : nil
    }
}
