import Foundation

/// Private metadata in formatsData, never advertised as public pasteboard types.
enum HistoryFiles {
    static let imagePath = "ClipboardHistory.image-path"
    nonisolated static let snapshot = "ClipboardHistory.file-snapshot."
    static let previousBatch = "ClipboardHistory.previous-batch"
    nonisolated static let limit = 5 * 1024 * 1024

    /// The presence bit is independent of decoding success: unreadable attachments must
    /// never make a record eligible for automatic removal.
    struct Index: Codable {
        let hasAttachment: Bool
        let previous: Bool
        let indices: Set<Int>

        init(_ data: Data?) {
            let types = StoredFormats.types(data)
            hasAttachment = data != nil
            previous = types.contains(previousBatch)
            indices = Set(types.compactMap { type in
                guard type.hasPrefix(snapshot) else { return nil }
                return Int(type.dropFirst(snapshot.count))
            })
        }

        var encoded: Data? { try? JSONEncoder().encode(self) }

        static func decode(_ data: Data?) -> Self? {
            data.flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
        }
    }

    static func pathFormat(_ url: URL) -> StoredFormat {
        StoredFormat(type: imagePath, data: Data(url.path.utf8))
    }

    nonisolated static func snapshots(_ urls: [URL]) -> [StoredFormat] {
        var remaining = limit
        var result: [StoredFormat] = []
        for (index, url) in urls.prefix(32).enumerated() {
            guard url.isFileURL, url.host?.isEmpty != false,
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                                                              .fileSizeKey, .volumeIsLocalKey, .isUbiquitousItemKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true,
                  info.volumeIsLocal == true, info.isUbiquitousItem != true,
                  let size = info.fileSize, size <= remaining,
                  let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }
            guard let bytes = try? (handle.read(upToCount: size + 1) ?? Data()), bytes.count == size else { continue }
            result.append(StoredFormat(type: snapshot + String(index), data: bytes))
            remaining -= size
        }
        return result
    }

    // Materialize only when explicitly copying or dragging. Never write back to the original location.
    static func pasteURLs(for item: HistoryItem, directory: URL = recoveryDirectory) -> [URL] {
        let formats = item.formats
        return item.fileURLs.enumerated().compactMap { index, url in
            if FileManager.default.fileExists(atPath: url.path) { return url }
            guard let bytes = formats.first(where: { $0.type == snapshot + String(index) })?.data,
                  !["", ".", "..", "/"].contains(url.lastPathComponent) else { return nil }
            let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let copy = folder.appendingPathComponent(url.lastPathComponent)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                try bytes.write(to: copy, options: .withoutOverwriting)
                return copy
            } catch { return nil }
        }
    }

    static var recoveryDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ClipboardHistory-Recovered", isDirectory: true)
    }

    // Remember only temporary folder identifiers, never inspect other apps’ clipboard data.
    static func protectCopies(_ urls: [URL], changeCount: Int) {
        let folders = urls.map { $0.deletingLastPathComponent() }.filter {
            $0.deletingLastPathComponent().standardizedFileURL == recoveryDirectory.standardizedFileURL
        }
        UserDefaults.standard.set(folders.map(\.lastPathComponent), forKey: "activeRecoveryFolders")
        UserDefaults.standard.set(changeCount, forKey: "recoveryChangeCount")
    }

    static func cleanRecoveredFiles(changeCount: Int, now: Date = .now) {
        let fm = FileManager.default
        let defaults = UserDefaults.standard
        let protected = defaults.integer(forKey: "recoveryChangeCount") == changeCount
            ? defaults.stringArray(forKey: "activeRecoveryFolders") ?? [] : []
        let folders = try? fm.contentsOfDirectory(at: recoveryDirectory, includingPropertiesForKeys: [.creationDateKey])
        for folder in folders ?? [] where UUID(uuidString: folder.lastPathComponent) != nil {
            guard !protected.contains(folder.lastPathComponent),
                  let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  now.timeIntervalSince(date) > 3600 else { continue }
            try? fm.removeItem(at: folder)
        }
    }
}
