import Foundation

/// Only an absent directory entry on a verifiably local, accessible volume is evidence for cleanup.
nonisolated enum OriginalStatus: Sendable {
    case present, missing, uncertain

    static func probe(_ url: URL) -> Self {
        let path = url.path
        let lowerPath = path.lowercased()
        guard url.isFileURL, url.host?.isEmpty != false, path.hasPrefix("/"),
              !path.utf8.contains(0), !lowerPath.hasPrefix("/volumes/"), !lowerPath.hasPrefix("/network/"),
              !lowerPath.hasPrefix("/net/"), !isCloud(path) else { return .uncertain }
        var entry = stat()
        if lstat(path, &entry) == 0 {
            return access(path, R_OK) == 0 ? .present : .uncertain
        }
        guard errno == ENOENT else { return .uncertain }
        // Missing parent, broken symlink, permission denial, unmounted and provider paths are ambiguous.
        let parent = url.deletingLastPathComponent()
        let resolved = parent.resolvingSymlinksInPath()
        guard !isCloud(resolved.path), !resolved.path.lowercased().hasPrefix("/volumes/"),
              access(parent.path, R_OK | X_OK) == 0,
              let info = try? parent.resourceValues(forKeys: [.isDirectoryKey, .volumeIsLocalKey,
                  .volumeIsInternalKey, .isUbiquitousItemKey]),
              info.isDirectory == true, info.volumeIsLocal == true, info.volumeIsInternal == true,
              info.isUbiquitousItem != true else { return .uncertain }
        return .missing
    }

    private static func isCloud(_ path: String) -> Bool {
        let lower = path.lowercased() + "/"
        return ["/library/cloudstorage/", "/library/mobile documents/", "/dropbox/", "/onedrive/", "/google drive/"].contains { lower.contains($0) }
    }
}

nonisolated struct FileAvailability: Equatable, Sendable {
    var missing: Set<Int> = []
    var uncertain: Set<Int> = []
    var isInvalid = false

    static func inspect(_ row: HistoryRow, probe: (URL) -> OriginalStatus = OriginalStatus.probe) -> Self {
        var result = Self()
        let urls = row.originalURLs
        for (index, url) in urls.enumerated() {
            switch probe(url) {
            case .present: break
            case .missing: result.missing.insert(index)
            case .uncertain: result.uncertain.insert(index)
            }
        }
        result.isInvalid = row.canBeInvalid && !urls.isEmpty && result.missing.count == urls.count
        return result
    }
}

/// Bound both filesystem work and the time a stalled volume can hold up the UI.
nonisolated enum FileInspector {
    private static let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .utility
        return queue
    }()

    static func check(_ rows: [HistoryRow], timeout: TimeInterval = 12) async -> [UUID: FileAvailability] {
        guard !rows.isEmpty else { return [:] }
        let (stream, continuation) = AsyncStream.makeStream(of: [UUID: FileAvailability].self)
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            var results = [UUID: FileAvailability]()
            for row in rows {
                guard operation?.isCancelled == false else { return }
                results[row.id] = .inspect(row)
            }
            continuation.yield(results)
            continuation.finish()
        }
        workers.addOperation(operation)
        let deadline = Task {
            try await Task.sleep(for: .seconds(timeout))
            continuation.finish()
        }
        defer { operation.cancel(); deadline.cancel() }
        for await result in stream { return result }
        return [:] // No positive evidence on cancellation or timeout.
    }
}
