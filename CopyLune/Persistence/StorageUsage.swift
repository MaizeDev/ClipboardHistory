import Foundation

/// Logical sizes, including hidden WAL and external blobs. Count hard links once.
nonisolated struct StorageUsage: Sendable {
    let current: Int64?
    let backup: Int64?
    let count: Int?
    let legacy: Int64?
    let recognizedLegacy: Bool
    var total: Int64? {
        guard let current, let backup else { return nil }
        return current + backup
    }

    private struct FileID: Hashable { let device: dev_t; let inode: ino_t }
    private struct Scan {
        var visited = Set<FileID>()
        mutating func bytes(_ url: URL, rejectLinks: Bool = false) throws -> Int64 {
            try Task.checkCancellation()
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            switch info.st_mode & S_IFMT {
            case S_IFLNK:
                if rejectLinks { throw CocoaError(.fileReadCorruptFile) }
                return 0
            case S_IFREG:
                return visited.insert(FileID(device: info.st_dev, inode: info.st_ino)).inserted ? info.st_size : 0
            case S_IFDIR:
                let children = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                var result: Int64 = 0
                for child in children { result += try bytes(child, rejectLinks: rejectLinks) }
                return result
            default: throw CocoaError(.fileReadUnknown)
            }
        }
    }

    static func storeBytes(_ url: URL) throws -> Int64 {
        var scan = Scan()
        return try StoreBackup.relatedItems(of: url).reduce(0) { try $0 + scan.bytes($1, rejectLinks: true) }
    }

    @concurrent static func measure(store: URL?, backups: URL, source: URL) async -> Self {
        var scan = Scan()
        let current = store.flatMap { try? scan.bytes($0.deletingLastPathComponent()) }
        var count: Int?
        var backup: Int64?
        do {
            let values = try backups.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
            let children = try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
            count = try children.filter {
                guard !$0.lastPathComponent.hasPrefix(".") else { return false }
                let values = try $0.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return values.isDirectory == true && values.isSymbolicLink != true
            }.count
            backup = try scan.bytes(backups)
        } catch CocoaError.fileReadNoSuchFile { count = 0; backup = 0 }
        catch { backup = nil }
        let known = store != nil && source != store && !Task.isCancelled ? await LegacyHistoryImport.recognized(source) : false
        return Self(current: current, backup: backup, count: count,
                    legacy: known ? try? storeBytes(source) : nil, recognizedLegacy: known)
    }

    static func isOutOfSpace(_ error: Error) -> Bool {
        var cause: NSError? = error as NSError
        for _ in 0..<8 {
            guard let current = cause else { break }
            switch (current.domain, current.code) {
            case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)),
                 ("NSSQLiteErrorDomain", 13): // SQLITE_FULL
                return true
            default: cause = current.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        return false
    }

    static func requireSpace(at folder: URL, bytes: Int64, available: Int64? = nil) throws {
        let free = try available ?? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey])
            .volumeAvailableCapacity.map(Int64.init)
        // Reserve headroom for the journal and filesystem metadata.
        guard let free, free >= bytes + 16 * 1024 * 1024 else { throw CocoaError(.fileWriteOutOfSpace) }
    }
}
