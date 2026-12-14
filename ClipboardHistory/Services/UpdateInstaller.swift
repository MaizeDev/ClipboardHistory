import AppKit
import Security

nonisolated enum UpdateInstaller {
    // 校验后才挂载。使用只读私有挂载点，复制到和当前应用相同的卷上再做原子交换。
    @concurrent static func prepare(_ package: UpdatePackage, image: URL, target: URL) async throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app", fm.isWritableFile(atPath: parent.path),
              !target.path.contains("/AppTranslocation/"),
              try target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw UpdateError.readOnly
        }
        try package.verify(image)
        let mount = image.deletingLastPathComponent().appending(component: UUID().uuidString)
        defer {
            if fm.fileExists(atPath: mount.path) { try? diskImage(["detach", mount.path]) }
        }
        try diskImage(["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        try Task.checkCancellation()
        let source = mount.appending(component: "ClipboardHistory.app")
        guard try source.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]).isDirectory == true,
              try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw UpdateError.invalidApp
        }
        let staging = parent.appending(component: ".ClipboardHistory-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let candidate = staging.appending(component: target.lastPathComponent)
        do {
            try fm.copyItem(at: source, to: candidate)
            try validate(candidate, version: package.version, current: target)
            try package.markAsDownloaded(candidate)
            return candidate
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    private static func diskImage(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        guard finished.wait(timeout: .now() + 60) == .success else {
            if process.isRunning { process.terminate() }
            throw UpdateError.mount
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw UpdateError.mount }
    }

    private static func validate(_ candidate: URL, version: String, current: URL) throws {
        let plist = try Data(contentsOf: candidate.appending(path: "Contents/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              info["CFBundleShortVersionString"] as? String == version,
              info["CFBundleExecutable"] as? String == "ClipboardHistory" else { throw UpdateError.invalidApp }
        var oldCode: SecStaticCode?
        var newCode: SecStaticCode?
        var signing: CFDictionary?
        guard SecStaticCodeCreateWithPath(current as CFURL, [], &oldCode) == errSecSuccess, let oldCode,
              SecCodeCopySigningInformation(oldCode, SecCSFlags(rawValue: kSecCSSigningInformation), &signing) == errSecSuccess,
              let signing = signing as? [String: Any],
              SecStaticCodeCreateWithPath(candidate as CFURL, [], &newCode) == errSecSuccess, let newCode else {
            throw UpdateError.invalidApp
        }
        // 临时签名没有持久的开发者身份。正式签名构建还必须满足原应用的指定要求。
        var requirement: SecRequirement?
        if signing[kSecCodeInfoTeamIdentifier as String] != nil {
            guard SecCodeCopyDesignatedRequirement(oldCode, [], &requirement) == errSecSuccess, requirement != nil else {
                throw UpdateError.invalidApp
            }
        }
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCheckValidity(newCode, flags, requirement) == errSecSuccess else { throw UpdateError.invalidApp }
    }

    @MainActor static func install(_ candidate: URL, at target: URL,
                                   launch: (URL) async throws -> Void) async throws {
        let staging = candidate.deletingLastPathComponent()
        guard staging.lastPathComponent.hasPrefix(".ClipboardHistory-"),
              staging.deletingLastPathComponent().standardizedFileURL.path == target.deletingLastPathComponent().standardizedFileURL.path,
              candidate.lastPathComponent == target.lastPathComponent else { throw UpdateError.invalidApp }
        guard renamex_np(candidate.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
            try? FileManager.default.removeItem(at: staging)
            throw UpdateError.readOnly
        }
        do {
            try await launch(target)
        } catch {
            guard renamex_np(candidate.path, target.path, UInt32(RENAME_SWAP)) == 0 else {
                throw UpdateError.rollback(candidate)
            }
            try? FileManager.default.removeItem(at: staging)
            throw UpdateError.launch
        }
        try? FileManager.default.removeItem(at: staging)
    }
}
