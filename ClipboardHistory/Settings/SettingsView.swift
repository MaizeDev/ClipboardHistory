//
//  SettingsView.swift
//  ClipboardHistory
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {

    @Bindable var preferences: AppPreferences

    /// 清空全部历史。参数表示是否同时删除数据库备份。
    let onClearHistory: (_ includeBackups: Bool) -> Void

    /// 当前不受保护（既没固定也没收藏）的记录数量。
    /// 用来在调低“最多保留条数”之前，告诉用户会有多少条被删除。
    let unprotectedItemCount: () -> Int

    /// 早于“保留 N 天”分界时间的普通记录数量。
    /// 用来在设置自动删除之前，告诉用户会有多少条被删除。
    let expiredItemCount: (Int) -> Int

    @State
    private var launchAtLogin = LaunchAtLoginManager()

    @State
    private var isShowingClearConfirmation = false

    /// 打开清空确认时记录的数据库备份数量。
    @State
    private var backupCountForClear = 0

    @State
    private var applicationPickerError: String?

    /// 用户选了一个更小的上限，但会导致记录被删除，等待用户确认。
    @State
    private var pendingHistoryLimit: Int?

    @State
    private var pendingDeletionCount = 0

    /// 用户选了一个会立即删除旧记录的保留天数，等待用户确认。
    @State
    private var pendingRetentionDays: Int?

    @State
    private var pendingRetentionDeletionCount = 0

    private enum Page: String, CaseIterable, Identifiable {
        case general = "通用"
        case appearance = "历史面板"
        case history = "历史记录"
        case files = "文件与截图"
        case shortcuts = "快捷键"
        case privacy = "隐私"

        var id: Self { self }
        var icon: (symbol: String, color: Color) {
            switch self {
            case .general: ("gearshape.fill", .gray)
            case .appearance: ("rectangle.split.2x1", .indigo)
            case .history: ("clock.arrow.circlepath", .orange)
            case .files: ("folder.fill", .blue)
            case .shortcuts: ("command", .purple)
            case .privacy: ("hand.raised.fill", .teal)
            }
        }
    }

    @State private var page: Page = .general

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { entry in
                Label {
                    Text(entry.rawValue)
                } icon: {
                    Image(systemName: entry.icon.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(entry.icon.color, in: RoundedRectangle(cornerRadius: 6))
                }
                .padding(.vertical, 3)
                .tag(entry)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 165, ideal: 185, max: 220)
        } detail: {
            Form {
                switch page {
                case .general: generalSettings
                case .appearance: appearanceSettings
                case .history: historySettings
                case .files: fileSettings
                case .shortcuts: ShortcutSettingsView()
                case .privacy: privacySettings
                }
            }
            .id(page)
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .navigationTitle(page.rawValue)
            .frame(minWidth: 490)
        }
        .frame(minWidth: 720, idealWidth: 800, minHeight: 480, idealHeight: 580)
        .alert(
            "清空全部剪贴板历史？",
            isPresented: $isShowingClearConfirmation
        ) {
            Button("取消", role: .cancel) {}

            if backupCountForClear > 0 {
                Button("清空历史") {
                    onClearHistory(false)
                }
                Button(
                    "清空并删除 \(backupCountForClear) 份备份",
                    role: .destructive
                ) {
                    onClearHistory(true)
                }
            } else {
                Button("清空", role: .destructive) {
                    onClearHistory(false)
                }
            }
        } message: {
            if backupCountForClear > 0 {
                Text(
                    "这会删除包括固定和收藏记录在内的全部内容，而且无法撤销。另外还有 \(backupCountForClear) 份数据库备份可能保留旧内容，建议一并删除。"
                )
            } else {
                Text("这会删除包括固定和收藏记录在内的全部内容，而且无法撤销。")
            }
        }
        .alert(
            "调低保留条数？",
            isPresented: pendingHistoryLimitBinding
        ) {
            Button("取消", role: .cancel) {
                pendingHistoryLimit = nil
            }
            Button("删除 \(pendingDeletionCount) 条", role: .destructive) {
                if let pendingHistoryLimit {
                    preferences.maximumHistoryCount = pendingHistoryLimit
                }

                pendingHistoryLimit = nil
            }
        } message: {
            Text(
                "调整后会立即删除最旧的 \(pendingDeletionCount) 条记录，而且无法撤销。固定和收藏的记录不受影响。"
            )
        }
        .alert(
            "自动删除旧记录？",
            isPresented: pendingRetentionBinding
        ) {
            Button("取消", role: .cancel) {
                pendingRetentionDays = nil
            }
            Button(
                "删除 \(pendingRetentionDeletionCount) 条",
                role: .destructive
            ) {
                if let pendingRetentionDays {
                    preferences.historyRetentionDays = pendingRetentionDays
                }

                pendingRetentionDays = nil
            }
        } message: {
            Text(
                "现有 \(pendingRetentionDeletionCount) 条普通记录已经超过期限，设置后会立即删除，而且无法撤销。固定和收藏的记录不受影响。"
            )
        }
        .alert(
            "无法添加应用",
            isPresented: applicationPickerErrorBinding
        ) {
            Button("好") {
                applicationPickerError = nil
            }
        } message: {
            Text(applicationPickerError ?? "请选择一个有效的 macOS 应用。")
        }
        .alert(
            "无法修改登录启动",
            isPresented: launchAtLoginErrorBinding
        ) {
            Button("好") {
                launchAtLogin.clearError()
            }
        } message: {
            Text(launchAtLogin.errorMessage ?? "请稍后再试。")
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            launchAtLogin.refresh()
        }
    }

    @ViewBuilder private var generalSettings: some View {
        Section("启动") {
            Toggle("登录 Mac 时自动启动", isOn: launchAtLoginBinding)

            if launchAtLogin.requiresApproval {

                HStack {
                    Text("需要在系统设置中允许")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("打开系统设置") {
                        launchAtLogin.openSystemSettings()
                    }
                }
            }
        }

        Section("复制与拖放") {
            Picker("按 Enter 时", selection: $preferences.defaultCopyMode) {
                ForEach(ClipboardCopyMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            Toggle("拖出后自动关闭面板", isOn: $preferences.closePanelAfterDrag)
        }
    }

    @ViewBuilder private var appearanceSettings: some View {
        Section("外观") {
            Toggle(isOn: $preferences.useGlass) {
                Text("液态玻璃")
                Text("随系统切换深浅色。macOS 26 之前使用系统材质，减少透明度时使用实色。")
            }
            Toggle(isOn: $preferences.animatePanel) {
                Text("呼出动画")
                Text("从屏幕刘海下方展开，其他显示器淡入。开启“减少动态效果”时直接显示。")
            }
        }
        Section {
            Picker("预览区", selection: $preferences.previewMode) {
                ForEach(PanelPreviewMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            Toggle(isOn: $preferences.useSystemScrollbars) {
                Text("使用系统滚动条")
                Text("关闭时显示无底轨的细滑块，停止滚动后淡出。移到右侧边缘可拖动。")
            }
            Toggle(isOn: $preferences.useAppGrid) {
                Text("用图标网格浏览 App")
                Text("关闭后，在记录上方横向排列应用图标。")
            }
        } header: { Text("浏览") } footer: {
            Text("自动模式下，单击记录或按方向键展开预览。搜索栏右侧按钮只影响本次打开。")
        }
    }

    @ViewBuilder private var fileSettings: some View {
        Section {
            Toggle(isOn: $preferences.inferPanelScreenshots) {
                Text("推断面板截图来源")
                Text("当截图工具未声明来源时，尝试将面板显示期间的图片归入本应用，而不是背后的窗口。")
            }
            Toggle("显示图片原路径", isOn: $preferences.showImagePaths)
            LabeledContent("截图文件夹") {
                if let folder = preferences.screenshotFolder {
                    Text(folder.path).lineLimit(1).truncationMode(.middle).help(folder.path)
                    Button("取消关联", systemImage: "xmark.circle.fill") { preferences.screenshotFolder = nil }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("停止匹配此文件夹")
                } else {
                    Text("未选择").foregroundStyle(.secondary)
                }
                Button("选择…") { chooseScreenshotFolder() }
            }
        } header: { Text("图片与截图") } footer: {
            Text("只在新图片没有路径时，检查所选文件夹中同一时间保存的图片。仅关联内容唯一匹配的文件，不检查子文件夹，也不改变截图的保存位置。")
        }
        Section {
            Toggle(isOn: $preferences.keepFileCopies) {
                Text("保留小文件副本")
                Text("每次检查前 32 项，合计最多 5 MiB。仅限本地普通文件，不包括文件夹、符号链接和 iCloud 项目。")
            }
        } header: { Text("原件不可用时") } footer: {
            Text("副本以明文保存在本机历史中。关闭只影响之后的复制，不会删除已有副本。图片记录本身已保存图像，无需开启此项。")
        }
    }

    private func chooseScreenshotFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择截图工具的保存目录"
        panel.prompt = "关联"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = preferences.screenshotFolder
        if panel.runModal() == .OK, let url = panel.url { preferences.screenshotFolder = url }
    }

    @ViewBuilder private var historySettings: some View {
        Section {
            Picker("最多保留普通记录", selection: historyLimitBinding) {
                ForEach(AppPreferences.historyCountOptions, id: \.self) { count in
                    Text("\(count) 条").tag(count)
                }
            }
            Picker("自动删除旧记录", selection: retentionBinding) {
                ForEach(AppPreferences.retentionDayOptions, id: \.self) { days in
                    Text(retentionTitle(days)).tag(days)
                }
            }
        } header: { Text("保留策略") } footer: {
            Text("固定和收藏的记录不计入上限，也不会被自动清理。历史记录以明文保存在这台 Mac 上。")
        }
        Section("清理") {
            LabeledContent("包括固定和收藏的记录") {
                Button("清空全部历史…", role: .destructive) {
                    backupCountForClear = StoreBackup.backupCount()
                    isShowingClearConfirmation = true
                }
            }
        }
    }

    @ViewBuilder private var privacySettings: some View {
        Section("自动保护") {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 5) {
                    Text("自动忽略密码和临时剪贴板内容")
                        .fontWeight(.medium)
                    Text(
                        "当密码管理器或其他应用把内容标记为机密、自动生成或临时时，ClipboardHistory 不会读取或保存它。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Label("已开启", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }

        Section("忽略的应用") {
            Text("从下列应用复制的任何内容都不会进入历史记录。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if preferences.ignoredApplications.isEmpty {
                ContentUnavailableView(
                    "没有忽略的应用",
                    systemImage: "app.dashed",
                    description: Text("需要时可以把密码管理器或其他应用添加到这里。")
                )
                .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                ForEach(preferences.ignoredApplications) { application in
                    ignoredApplicationRow(application)
                }
            }

            HStack {
                Button("添加应用…") {
                    chooseApplicationToIgnore()
                }
                Spacer()
            }
        }
    }

    // MARK: - History limit

    /// 选择器的绑定。调低上限会立即删除记录，所以先确认；
    /// 不会删除任何记录的修改（调高，或当前记录没那么多）直接生效。
    private var historyLimitBinding: Binding<Int> {
        Binding(
            get: { preferences.maximumHistoryCount },
            set: { requestHistoryLimitChange(to: $0) }
        )
    }

    private func requestHistoryLimitChange(to newLimit: Int) {
        guard newLimit != preferences.maximumHistoryCount else {
            return
        }

        let deletionCount = max(0, unprotectedItemCount() - newLimit)

        guard deletionCount > 0 else {
            preferences.maximumHistoryCount = newLimit
            return
        }

        pendingDeletionCount = deletionCount
        pendingHistoryLimit = newLimit
    }

    private var pendingHistoryLimitBinding: Binding<Bool> {
        Binding(
            get: { pendingHistoryLimit != nil },
            set: { isPresented in
                if !isPresented {
                    pendingHistoryLimit = nil
                }
            }
        )
    }

    // MARK: - Retention

    private func retentionTitle(_ days: Int) -> String {
        days == 0 ? "永不" : "\(days) 天后"
    }

    private var retentionBinding: Binding<Int> {
        Binding(
            get: { preferences.historyRetentionDays },
            set: { requestRetentionChange(to: $0) }
        )
    }

    /// 选择自动删除天数。如果现有记录里已经有超期的，设置后会立即删除，所以先确认。
    private func requestRetentionChange(to days: Int) {
        guard days != preferences.historyRetentionDays else {
            return
        }

        let deletionCount = expiredItemCount(days)

        guard deletionCount > 0 else {
            preferences.historyRetentionDays = days
            return
        }

        pendingRetentionDeletionCount = deletionCount
        pendingRetentionDays = days
    }

    private var pendingRetentionBinding: Binding<Bool> {
        Binding(
            get: { pendingRetentionDays != nil },
            set: { isPresented in
                if !isPresented {
                    pendingRetentionDays = nil
                }
            }
        )
    }

    // MARK: - Bindings

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isRequested },
            set: { launchAtLogin.setEnabled($0) }
        )
    }

    private var applicationPickerErrorBinding: Binding<Bool> {
        Binding(
            get: { applicationPickerError != nil },
            set: { isPresented in
                if !isPresented {
                    applicationPickerError = nil
                }
            }
        )
    }

    private var launchAtLoginErrorBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    launchAtLogin.clearError()
                }
            }
        )
    }

    private func ignoredApplicationRow(
        _ application: IgnoredApplication
    ) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: application.path))
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(application.name)
                Text(application.bundleIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("不再忽略这个应用", systemImage: "minus.circle") {
                preferences.removeIgnoredApplication(application)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("不再忽略这个应用")
        }
    }

    private func chooseApplicationToIgnore() {
        let panel = NSOpenPanel()
        panel.title = "选择要忽略的应用"
        panel.prompt = "忽略"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK,
              let applicationURL = panel.url else {
            return
        }

        guard let bundle = Bundle(url: applicationURL),
              let bundleIdentifier = bundle.bundleIdentifier else {
            applicationPickerError = "无法读取这个应用的识别信息。"
            return
        }

        let name = bundle.object(
            forInfoDictionaryKey: "CFBundleDisplayName"
        ) as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? applicationURL.deletingPathExtension().lastPathComponent

        preferences.addIgnoredApplication(
            IgnoredApplication(
                name: name,
                bundleIdentifier: bundleIdentifier,
                path: applicationURL.path
            )
        )
    }
}
