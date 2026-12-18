import Compression
import CryptoKit
import Foundation

/// Portable, versioned snapshots of live records only. Never export SQLite free pages or old backups.
nonisolated enum HistoryArchive {
    static let suffix = "copylune"
    private static let header = Data("CopyLune/1\n".utf8)
    private static let maximumRecord = 64 * 1024 * 1024

    /// Compress one record at a time. Publish only a completed file, never overwrite an existing backup.
    @concurrent static func export(_ store: HistoryStore, to target: URL) async throws {
        let (revision, ids) = await MainActor.run { (store.revision, store.rows.map(\.id)) }
        let fm = FileManager.default
        let folder = target.deletingLastPathComponent()
        let partial = folder.appendingPathComponent(".copylune-\(UUID()).partial")
        guard target.pathExtension.lowercased() == suffix, !fm.fileExists(atPath: target.path),
              fm.createFile(atPath: partial.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteFileExists) }
        defer { try? fm.removeItem(at: partial) }
        let file = try FileHandle(forWritingTo: partial)
        defer { try? file.close() }
        var hash = SHA256()
        func write(_ bytes: Data) throws {
            hash.update(data: bytes)
            try file.write(contentsOf: bytes)
        }
        func number(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
        try write(header)
        try write(number(ids.count))
        for id in ids {
            try Task.checkCancellation()
            let snapshot = try await MainActor.run {
                guard revision == store.revision, let item = try store.fetchItem(id: id) else { throw LegacyImportError.changed }
                return HistoryItemSnapshot(item: item)
            }
            try autoreleasepool {
                let data = try PropertyListEncoder().encode(snapshot)
                guard data.count <= maximumRecord else { throw CocoaError(.fileReadTooLarge) }
                let packed = try (data as NSData).compressed(using: .lzfse) as Data
                try write(number(data.count))
                try write(number(packed.count))
                try write(packed)
            }
        }
        try file.write(contentsOf: Data(hash.finalize()))
        try file.close()
        try Task.checkCancellation()
        guard await store.revision == revision else { throw LegacyImportError.changed }
        try fm.moveItem(at: partial, to: target)
    }

    @concurrent static func read(_ url: URL, destination: URL) async throws -> [HistoryItemSnapshot] {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw LegacyImportError.unavailable }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        func read(_ size: Int) throws -> Data {
            guard let bytes = try file.read(upToCount: size), bytes.count == size else { throw LegacyImportError.unavailable }
            hash.update(data: bytes)
            return bytes
        }
        func number() throws -> Int { try read(4).reduce(0) { $0 * 256 + Int($1) } }
        guard try read(header.count) == header else { throw LegacyImportError.unavailable }
        let count = try number()
        var result: [HistoryItemSnapshot] = []
        var total: Int64 = 0
        for _ in 0..<count {
            try Task.checkCancellation()
            let length = try number(), packed = try number()
            guard (1...maximumRecord).contains(length), (1...(maximumRecord * 2)).contains(packed)
            else { throw LegacyImportError.unavailable }
            total += Int64(length)
            try StorageUsage.requireSpace(at: destination.deletingLastPathComponent(), bytes: total * 2)
            let record = try autoreleasepool {
                let encoded = try read(packed)
                var data = Data(count: length + 1)
                let size = data.withUnsafeMutableBytes { buffer in
                    encoded.withUnsafeBytes { source in
                        compression_decode_buffer(buffer.bindMemory(to: UInt8.self).baseAddress!, length + 1,
                                                  source.bindMemory(to: UInt8.self).baseAddress!, packed, nil, COMPRESSION_LZFSE)
                    }
                }
                guard size == length else { throw LegacyImportError.unavailable }
                data.removeLast()
                return try PropertyListDecoder().decode(HistoryItemSnapshot.self, from: data)
            }
            result.append(record)
        }
        guard try file.read(upToCount: 33) == Data(hash.finalize()) else { throw LegacyImportError.unavailable }
        return result
    }
}
