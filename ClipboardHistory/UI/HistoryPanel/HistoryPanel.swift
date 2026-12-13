//
//  HistoryPanel.swift
//  ClipboardHistory
//

import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class HistoryPanel: NSPanel {

    private static let panelSize = NSSize(
        width: HistoryPanelLayout.width,
        height: HistoryPanelLayout.height
    )

    /// 因失去 key 状态而自动隐藏之后，这段时间内忽略 `toggle()` 的重新显示。
    /// 点击菜单栏图标时，面板会先失去 key 被隐藏，随后图标的 action 才触发；
    /// 不加这个间隔，面板会被刚关掉又立刻弹出。
    private static let reopenSuppressionInterval: TimeInterval = 0.25

    private let viewState = HistoryPanelViewState()
    private var lastResignHideDate = Date.distantPast
    private var entranceTimer: Timer?
    private var entranceTarget: NSPoint?
    private var pendingNotice: String?
    private var openingChangeCount = 0
    private var closedAt = Date.distantPast

    // A nonactivating panel leaves Xcode/WeChat frontmost. Exclude images
    // copied before opening, and allow one polling interval after dismissal.
    var mayBeScreenshotSource: Bool {
        NSPasteboard.general.changeCount != openingChangeCount && !dragCoordinator.isDragging
            && ((isVisible && isKeyWindow) || Date().timeIntervalSince(closedAt) < 0.55)
    }

    private static let positionOffsetKey = "historyPanelPositionOffset"

    /// 用户拖动浮窗后，相对“屏幕可见区域中心”的偏移。下次打开时沿用。
    private var positionOffset = HistoryPanel.loadPositionOffset()

    /// 删除成功时返回被删除记录的副本，用于“撤销删除”。
    private let onDelete: (HistoryRow) -> HistoryItemSnapshot?
    private let onRestore: (HistoryItemSnapshot) -> Bool
    private let onTogglePin: (HistoryRow) -> Void
    private let onToggleFavorite: (HistoryRow) -> Void
    private let onChoose: (HistoryRow, ClipboardCopyMode) -> Bool
    private let preferences: AppPreferences
    private var dragCoordinator: PanelDragCoordinator!

    init(
        store: HistoryStore,
        preferences: AppPreferences,
        onDelete: @escaping (HistoryRow) -> HistoryItemSnapshot?,
        onRestore: @escaping (HistoryItemSnapshot) -> Bool,
        onTogglePin: @escaping (HistoryRow) -> Void,
        onToggleFavorite: @escaping (HistoryRow) -> Void,
        onChoose: @escaping (HistoryRow, ClipboardCopyMode) -> Bool
    ) {
        self.preferences = preferences
        self.onDelete = onDelete
        self.onRestore = onRestore
        self.onTogglePin = onTogglePin
        self.onToggleFavorite = onToggleFavorite
        self.onChoose = onChoose

        super.init(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [
                .borderless,
                .nonactivatingPanel,
                .fullSizeContentView
            ],
            backing: .buffered,
            defer: false
        )

        dragCoordinator = PanelDragCoordinator(
            panel: self,
            store: store,
            preferences: preferences
        )

        configureWindow()
        configureContent(store: store)
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .keyDown {
            finishEntrance()
        }
        // Do not reflow the list between mouseDown and the start of a drag.
        if event.type == .leftMouseDown {
            if event.locationInWindow.y >= frame.height - SpotlightTheme.panelPadding - 40,
               event.locationInWindow.x < frame.width - 54 {
                viewState.focusSearch()
            }

            if isInDragRegion(event) {
                if event.clickCount == 2 {
                    // 双击标题栏：恢复到屏幕中央。
                    resetPosition()
                } else {
                    performDrag(with: event)
                }
                return
            }
        }

        guard event.type == .keyDown else {
            super.sendEvent(event)
            return
        }

        if let fieldEditor = firstResponder as? NSTextView {
            // 输入法组合中的按键一律交给输入框。
            if fieldEditor.hasMarkedText() {
                super.sendEvent(event)
                return
            }

            // 搜索框里有文字时，⌘Z 留给输入框自己撤销输入。
            if fieldEditor.string.isEmpty,
               isUndoDeleteShortcut(event),
               performUndoDelete() {
                return
            }
        } else if isUndoDeleteShortcut(event),
                  performUndoDelete() {
            return
        }

        // 搜索框里有内容时，Esc 先清空搜索；再按一次才关闭浮窗。
        if HistoryPanelKeyboard.isEscape(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags
        ),
           !viewState.searchText.isEmpty {
            viewState.searchText = ""
            viewState.focusSearch()
            viewState.requestSearchFocus()
            return
        }

        let appMode = preferences.useAppGrid && viewState.selectedTypeFilter == .app
        let inGrid = appMode && viewState.selectedAppBundleID == nil
        if inGrid, viewState.searchText.isEmpty,
           event.modifierFlags.intersection([.command, .control, .shift, .option]).isEmpty,
           event.keyCode == 123 || event.keyCode == 124 {
            viewState.send(.moveSelection(event.keyCode == 123 ? -1 : 1))
            return
        }

        guard let command = HistoryPanelKeyboard.command(
            keyCode: event.keyCode,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            modifierFlags: event.modifierFlags
        ) else {
            // 输入文字、粘贴等：焦点回到搜索框。
            viewState.focusSearch()
            super.sendEvent(event)
            return
        }

        if appMode, command == .dismiss {
            if !event.isARepeat {
                if inGrid { hide() } else { viewState.openApp(nil) }
            }
            return
        }
        if inGrid {
            guard !event.isARepeat || command.allowsKeyRepeat else { return }
            switch command {
            case .deleteSelection: super.sendEvent(event)
            case .moveSelection(let direction): viewState.send(.moveSelection(direction * SourceAppGrid.columnCount))
            case .chooseSelection, .selectItem: viewState.send(command)
            default: break
            }
            return
        }

        switch command {
        case .deleteSelection:
            // 只有焦点在列表上（用方向键或点击选过卡片）时才删除记录。
            // 焦点在搜索框时，Delete 只用来编辑搜索框里的文字。
            guard viewState.isListFocused else {
                super.sendEvent(event)
                return
            }

        case .moveSelection:
            // 焦点在搜索框时，第一次按方向键只是“进入列表”：
            // 选中当前高亮的候选项（通常是第一条），不移动。
            // 进入列表之后再按，才会真正移动。
            guard viewState.isListFocused else {
                viewState.focusList()
                return
            }

        case .selectItem:
            viewState.focusList()

        default:
            break
        }

        guard !event.isARepeat || command.allowsKeyRepeat else {
            return
        }

        viewState.send(command)
    }

    // MARK: - Position

    /// 顶部标题栏（除关闭按钮外）是拖动区域。
    /// 浮窗是无边框窗口，内容又是 SwiftUI，直接拖窗口背景不起作用，所以单独处理。
    private func isInDragRegion(_ event: NSEvent) -> Bool {
        let point = event.locationInWindow

        return point.y >= frame.height - HistoryPanelLayout.headerDragEdgeHeight
            && point.x >= HistoryPanelLayout.headerDragInset
            && point.x <= HistoryPanelLayout.headerDragMaxX
    }

    private func rememberPosition() {
        guard isVisible, let screen else {
            return
        }

        let visibleFrame = screen.visibleFrame

        positionOffset = CGSize(
            width: frame.midX - visibleFrame.midX,
            height: frame.midY - visibleFrame.midY
        )
        savePositionOffset()
    }

    private func resetPosition() {
        positionOffset = .zero
        savePositionOffset()
        positionOnPointerScreen()
    }

    private static func loadPositionOffset() -> CGSize {
        guard let values = UserDefaults.standard.array(
            forKey: positionOffsetKey
        ) as? [Double],
              values.count == 2 else {
            return .zero
        }

        return CGSize(width: values[0], height: values[1])
    }

    private func savePositionOffset() {
        UserDefaults.standard.set(
            [
                Double(positionOffset.width),
                Double(positionOffset.height)
            ],
            forKey: Self.positionOffsetKey
        )
    }

    private func isUndoDeleteShortcut(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])

        return !event.isARepeat
            && modifiers == [.command]
            && event.charactersIgnoringModifiers?.lowercased() == "z"
    }

    func show() {
        guard !isVisible else {
            makeKey()
            requestSearchFocus()
            return
        }

        openingChangeCount = NSPasteboard.general.changeCount
        viewState.noteShown()
        let display = positionOnPointerScreen()
        beginEntrance(on: display)
        makeKeyAndOrderFront(nil)
        requestSearchFocus()

        if let pendingNotice {
            self.pendingNotice = nil
            viewState.showNotice(pendingNotice)
        }
    }

    func showNotice(_ message: String) {
        if isVisible {
            viewState.showNotice(message)
        } else {
            pendingNotice = message
        }
    }

    func hide() {
        finishEntrance()
        closedAt = Date()
        rememberPosition()
        orderOut(nil)

        // 下一次打开时回到干净的初始状态：
        // 清空搜索、回到“历史”分区、选中第一条并滚动到顶部。
        viewState.prepareForNextPresentation()
    }

    /// 清空全部历史时调用，避免清空后还能通过 ⌘Z 把旧记录恢复回来。
    func clearUndoHistory() {
        viewState.clearUndoHistory()
    }

    func toggle() {
        guard !dragCoordinator.isDragging else {
            return
        }

        if isVisible {
            hide()
            return
        }

        let elapsed = Date().timeIntervalSince(lastResignHideDate)
        guard elapsed > Self.reopenSuppressionInterval else {
            return
        }

        show()
    }

    override func resignKey() {
        super.resignKey()

        guard isVisible, !dragCoordinator.isDragging else {
            return
        }

        lastResignHideDate = Date()
        hide()
    }

    // MARK: - External drag presentation

    func beginDragPresentation() {
        guard isVisible else {
            return
        }

        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.dragCoordinator.isDragging else {
                    return
                }
            }
        }
    }

    func restoreAfterDrag() {
        ignoresMouseEvents = false

        // 窗口始终没有 orderOut，因此直接沿用同一窗口做打开动画。
        // 不 makeKey、不激活 App，避免抢回拖放目标应用的焦点。
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = 1
        }
    }

    func finishSuccessfulDrag() {
        ignoresMouseEvents = false
        alphaValue = 1
        hide()
    }

    // MARK: - Undo delete

    /// 恢复最近一次删除的记录。没有可恢复的记录时返回 false。
    @discardableResult
    private func performUndoDelete() -> Bool {
        guard let snapshot = viewState.popUndoSnapshot() else {
            return false
        }

        guard onRestore(snapshot) else {
            // 恢复失败，把副本放回去，让用户还能再试一次。
            viewState.offerUndo(for: snapshot)
            viewState.showNotice("恢复失败：记录可能已被清理。")
            return false
        }

        return true
    }

    // MARK: - Configuration

    private func configureWindow() {
        title = "剪贴板历史"
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // 拖动由标题栏区域自己处理（见 isInDragRegion），不依赖窗口背景拖动。
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        // 面板在 resignKey() 中自行收起。不要再让 AppKit 隐藏一次，
        // 否则状态栏按钮切换时可能与自动失焦隐藏的时序冲突。
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient
        ]
    }

    private func configureContent(store: HistoryStore) {
        let rootView = HistoryPanelContentView(
            viewState: viewState,
            preferences: preferences,
            onDelete: { [weak self] item in
                guard let self,
                      let snapshot = self.onDelete(item) else {
                    return
                }

                self.viewState.offerUndo(for: snapshot)
            },
            onUndoDelete: { [weak self] in
                self?.performUndoDelete()
            },
            onTogglePin: onTogglePin,
            onToggleFavorite: onToggleFavorite,
            onChoose: onChoose,
            onClose: { [weak self] in
                self?.hide()
            },
            onBeginDrag: { [weak self] row, event, sourceView in
                self?.dragCoordinator.beginDrag(
                    row: row,
                    event: event,
                    sourceView: sourceView
                ) ?? false
            }
        )
        .environment(store)

        let host = NSHostingView(rootView: rootView)
        host.wantsLayer = true
        contentView = host
    }

    // Animate a fixed-size hosting view, not the SwiftUI layout. Move the window itself
    // so the first frame is not clipped to the final panel bounds.
    private func beginEntrance(on display: NSScreen?) {
        guard preferences.animatePanel, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let display, let host = contentView, let layer = host.layer else { return }
        host.layoutSubtreeIfNeeded()
        let start = HistoryPanelPlacement.notchOrigin(
            screen: display.frame, topInset: display.safeAreaInsets.top,
            left: display.auxiliaryTopLeftArea, right: display.auxiliaryTopRightArea, panelSize: frame.size
        )
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.12
        layer.add(fade, forKey: "panelFade")
        guard let start else { return }

        let target = frame.origin
        entranceTarget = target
        setFrameOrigin(start)
        let duration = 0.28
        let scale: CGFloat = 0.16
        // Keep the top edge centered while the layer expands, regardless of its anchor.
        let offsetX = (0.5 - layer.anchorPoint.x) * host.bounds.width
        let offsetY = ((host.isFlipped ? 0 : 1) - layer.anchorPoint.y) * host.bounds.height
        let transform = CATransform3DMakeTranslation(offsetX * (1 - scale), offsetY * (1 - scale), 0)
        let expand = CABasicAnimation(keyPath: "transform")
        expand.fromValue = CATransform3DScale(transform, scale, scale, 1)
        expand.toValue = CATransform3DIdentity
        expand.duration = duration
        expand.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.76, 0.30, 1)
        layer.add(expand, forKey: "panelExpand")

        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1 / Double(max(60, display.maximumFramesPerSecond)), repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.entranceTarget != nil else { timer.invalidate(); return }
                let t = (CACurrentMediaTime() - began) / duration
                guard t < 1 else { self.finishEntrance(); return }
                let progress = 1 - pow(1 - t, 3)
                self.setFrameOrigin(NSPoint(x: start.x + (target.x - start.x) * progress,
                                            y: start.y + (target.y - start.y) * progress))
            }
        }
        entranceTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finishEntrance() {
        contentView?.layer?.removeAnimation(forKey: "panelFade")
        guard let target = entranceTarget else { return }
        entranceTarget = nil
        entranceTimer?.invalidate()
        entranceTimer = nil
        contentView?.layer?.removeAnimation(forKey: "panelExpand")
        setFrameOrigin(target)
    }

    @discardableResult
    private func positionOnPointerScreen() -> NSScreen? {
        let screens = NSScreen.screens
        let pointerLocation = NSEvent.mouseLocation
        let screenIndex = HistoryPanelPlacement.screenIndex(
            containing: pointerLocation,
            screenFrames: screens.map(\.frame)
        )
        let targetScreen = screenIndex.map { screens[$0] }
            ?? NSScreen.main
            ?? screens.first

        guard let targetScreen else {
            center()
            return nil
        }

        let targetFrame = HistoryPanelPlacement.frame(
            panelSize: Self.panelSize,
            visibleFrame: targetScreen.visibleFrame,
            offset: positionOffset
        )

        setFrame(targetFrame, display: false)
        return targetScreen
    }

    private func requestSearchFocus() {
        Task { @MainActor [weak self] in
            await Task.yield()

            guard let self, self.isVisible else {
                return
            }

            self.viewState.requestSearchFocus()
        }
    }
}
