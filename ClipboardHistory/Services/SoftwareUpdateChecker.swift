import Foundation
import Observation

@MainActor @Observable
final class SoftwareUpdateChecker {
    enum State: Equatable {
        case idle, checking, upToDate
        case available(version: String, page: URL)
        case failed(String)
    }

    static let project = URL(string: "https://github.com/MaizeDev/ClipboardHistory")!
    private static let endpoint = URL(string: "https://api.github.com/repos/MaizeDev/ClipboardHistory/releases/latest")!

    let currentVersion: String
    let schedule: UpdateSchedule
    @ObservationIgnored var onReminder: (String?) -> Void = { _ in }
    @ObservationIgnored private var scheduledCheck: Task<Void, Never>?
    private(set) var state: State = .idle

    func start() {
        schedule.start { [weak self] in
            guard let self else { return }
            scheduledCheck = Task { [weak self] in
                guard let self, self.schedule.enabled else { return }
                await self.check(automatic: true)
            }
        }
    }

    func stop() {
        schedule.stop()
        scheduledCheck?.cancel()
    }

    init(currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—",
         defaults: UserDefaults? = nil) {
        schedule = UpdateSchedule(defaults: defaults)
        self.currentVersion = currentVersion
    }

    func check(automatic: Bool = false, load: (URLRequest) async throws -> (Data, URLResponse) = fetchRelease) async {
        guard state != .checking else { return }
        let previous = state
        state = .checking
        defer {
            if automatic && (!schedule.enabled || Task.isCancelled) {
                state = previous
            } else if automatic, case .failed = state, case .available = previous {
                state = previous
            } else if case let .available(version, _) = state {
                onReminder("发现新版本 \(version)…")
            } else if state == .upToDate {
                onReminder(nil)
            }
        }
        var request = URLRequest(url: Self.endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClipboardHistory", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await load(request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                let release = try JSONDecoder().decode(Release.self, from: data)
                state = release.result(comparedTo: currentVersion)
            case 403, 429:
                state = .failed("GitHub 限制了请求，请稍后再试。")
            case 404:
                state = .failed("未找到正式版，请查看版本记录。")
            default:
                state = .failed("GitHub 暂时不可用，请稍后再试。")
            }
        } catch is DecodingError {
            state = .failed("无法读取版本信息，请查看版本记录。")
        } catch {
            state = .failed("无法连接 GitHub，请检查网络后重试。")
        }
    }

    private nonisolated static func fetchRelease(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool

        func result(comparedTo current: String) -> State {
            let version = tag_name.first?.lowercased() == "v" ? String(tag_name.dropFirst()) : tag_name
            guard !draft, !prerelease,
                  let latest = Self.components(version), let installed = Self.components(current) else {
                return .failed("无法比较版本号，请查看版本记录。")
            }
            guard installed.lexicographicallyPrecedes(latest) else { return .upToDate }
            return .available(version: version, page: project.appending(path: "releases/tag/\(tag_name)"))
        }

        // GitHub 标签使用 v主.次.修订，应用版本号可能省略末尾的零。
        private static func components(_ version: String) -> [Int]? {
            let parts = version.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...3).contains(parts.count) else { return nil }
            var numbers = [0, 0, 0]
            for (index, part) in parts.enumerated() {
                guard part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return nil }
                numbers[index] = number
            }
            return numbers
        }
    }
}
