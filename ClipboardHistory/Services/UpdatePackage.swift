import Foundation
import CryptoKit
import CoreServices

nonisolated struct UpdatePackage: Sendable, Equatable {
    let version: String
    let url: URL
    let size: Int64
    let sha256: String

    // 旧版只有链接器签名，不能通过应用内替换要求的完整资源校验。
    var requiresManualInstall: Bool { version == "1.2.1" }

    struct Asset: Decodable {
        let name: String
        let size: Int64
        let digest: String?
    }

    init?(version: String, tag: String, assets: [Asset]) {
        let name = "ClipboardHistory-\(version).dmg"
        guard let asset = assets.first(where: { $0.name == name }),
              (1...256 * 1024 * 1024).contains(asset.size),
              let digest = asset.digest, digest.hasPrefix("sha256:") else { return nil }
        let hash = String(digest.dropFirst(7))
        guard hash.utf8.count == 64, hash.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        self.version = version
        self.size = asset.size
        self.sha256 = hash.lowercased()
        self.url = URL(string: "https://github.com/MaizeDev/ClipboardHistory/releases/download")!
            .appending(path: "\(tag)/\(name)")
    }

    func verify(_ file: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              attributes[.size] as? Int64 == size else { throw UpdateError.integrity }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { throw UpdateError.integrity }
    }

    // 手动打开 DMG 和应用内启动新版都保留 macOS 对互联网下载的检查。
    func markAsDownloaded(_ file: URL) throws {
        let properties: [String: Any] = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
                                         kLSQuarantineDataURLKey as String: url]
        try (file as NSURL).setResourceValue(properties, forKey: .quarantinePropertiesKey)
    }

    @concurrent func download(progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
        guard response.expectedContentLength <= size else { throw UpdateError.integrity }
        let folder = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let image = folder.appending(component: url.lastPathComponent)
        do {
            try Data().write(to: image)
            let output = try FileHandle(forWritingTo: image)
            defer { try? output.close() }
            var buffer = Data()
            var received = 0
            for try await byte in bytes {
                buffer.append(byte)
                received += 1
                guard received <= size else { throw UpdateError.integrity }
                if buffer.count == 64 * 1024 || received == size {
                    try Task.checkCancellation()
                    try output.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    progress(Double(received) / Double(size))
                }
            }
            try Task.checkCancellation()
            try verify(image)
            try markAsDownloaded(image)
            return image
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}

nonisolated enum UpdateError: LocalizedError {
    case download, integrity, busy, invalidApp, readOnly, mount, launch, rollback(URL)

    var errorDescription: String? {
        switch self {
        case .busy: "请先恢复记录、关闭对话框或等待文件操作完成，再安装更新。"
        case .download: "下载失败，请检查网络后重试。"
        case .integrity: "安装包大小或 SHA-256 不匹配，请重新下载。"
        case .invalidApp: "应用标识、版本或签名校验失败，已停止安装。"
        case .readOnly: "无法替换当前应用，请将它移到可写的应用程序文件夹，或手动安装。"
        case .mount: "无法打开安装包，请重新下载或手动安装。"
        case .launch: "macOS 未能启动新版，已恢复原版。请从发布页手动安装。"
        case .rollback(let url): "未能恢复原版，备份保留在 \(url.path)。"
        }
    }
}
