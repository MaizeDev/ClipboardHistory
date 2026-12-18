import AppKit
import Observation

@MainActor @Observable
final class RecordingAccess {
    enum State: String { case firstLaunch, deferred, started }
    private static let key = "recordingOnboarding.v1"
    private let defaults: UserDefaults
    private(set) var state: State
    private(set) var policy: NSPasteboard.AccessBehavior = .default
    @ObservationIgnored var onStart: () -> Void = {}

    /// Called before opening the store or writing its schema version, including on an empty upgrade.
    static func bootstrap(defaults: UserDefaults, storeExists: Bool, allowVersionMarker: Bool = true) {
        guard defaults.object(forKey: key) == nil else { return }
        let upgrading = storeExists || (allowVersionMarker && defaults.object(forKey: "storeSchemaVersion") != nil)
        defaults.set((upgrading ? State.started : .firstLaunch).rawValue, forKey: key)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        state = State(rawValue: defaults.string(forKey: Self.key) ?? "") ?? .firstLaunch
    }

    func deferStart() {
        guard state == .firstLaunch else { return }
        state = .deferred
        defaults.set(state.rawValue, forKey: Self.key)
    }

    func start() {
        guard state != .started else { return }
        state = .started
        defaults.set(state.rawValue, forKey: Self.key)
        onStart()
    }

    func refresh(_ behavior: NSPasteboard.AccessBehavior = NSPasteboard.general.accessBehavior) {
        policy = behavior
    }

    var policyTitle: String {
        switch policy {
        case .default: "系统默认"
        case .ask: "访问时询问"
        case .alwaysAllow: "始终允许"
        case .alwaysDeny: "始终拒绝"
        @unknown default: "未知"
        }
    }

    func status(paused: Bool) -> String {
        if state != .started { return "尚未开始" }
        if paused { return "已暂停，下次启动恢复" }
        return policy == .alwaysDeny ? "系统已阻止后台记录" : "记录已开启"
    }
}
