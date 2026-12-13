//
//  HistoryPanelContentView.swift
//  ClipboardHistory
//

import AppKit
import SwiftData
import SwiftUI

enum HistoryPanelLayout {
    static let width: CGFloat = 680
    static let height: CGFloat = 620
    static let focusedListWidth: CGFloat = 276
    static let detailDividerWidth: CGFloat = 1
    static let headerDragInset: CGFloat = 0
    static let headerDragMaxX: CGFloat = .greatestFiniteMagnitude
    static let headerDragEdgeHeight: CGFloat = 10
}

struct HistoryPanelContentView: View {

    @Bindable var viewState: HistoryPanelViewState

    let preferences: AppPreferences
    let onDelete: (HistoryRow) -> Void
    let onUndoDelete: () -> Void
    let onTogglePin: (HistoryRow) -> Void
    let onToggleFavorite: (HistoryRow) -> Void
    let onChoose: (HistoryRow, ClipboardCopyMode) -> Bool
    let onClose: () -> Void
    let onBeginDrag: (HistoryRow, NSEvent, NSView) -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(HistoryStore.self) private var store

    private static let categoryChips: [SpotlightFilterBar<HistoryPanelTypeFilter>.Chip] = [
        .init(tag: .all, title: "全部", symbol: "square.grid.2x2"),
        .init(tag: .text, title: "文字", symbol: "text.alignleft"),
        .init(tag: .image, title: "图片", symbol: "photo"),
        .init(tag: .link, title: "链接", symbol: "link"),
        .init(tag: .file, title: "文件", symbol: "doc"),
        .init(tag: .app, title: "App", symbol: "app")
    ]

    private var showsPreview: Bool { viewState.showsPreview(preferences.previewMode) }

    var body: some View {
        SpotlightPanel {
            VStack(spacing: 0) {
                SearchBar(
                    text: $viewState.searchText,
                    focusRequest: viewState.searchFocusRequest,
                    previewShown: showsPreview,
                    togglePreview: { viewState.previewOverride = !showsPreview }
                )

                categoryBar
                if viewState.selectedTypeFilter == .app {
                    sourceAppPicker
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                }

                HStack(spacing: 0) {
                    HistoryListView(
                        searchText: viewState.searchText,
                        section: .history,
                        typeFilter: viewState.selectedTypeFilter,
                        selectedAppBundleID: viewState.selectedAppBundleID,
                        selectedItemID: $viewState.selectedItemID,
                        commandRequest: viewState.commandRequest,
                        defaultCopyMode: preferences.defaultCopyMode,
                        onDelete: onDelete,
                        onTogglePin: onTogglePin,
                        onToggleFavorite: onToggleFavorite,
                        onChoose: onChoose,
                        onCopyFailure: { item in
                            viewState.showNotice(copyFailureMessage(for: item))
                        },
                        onClose: onClose,
                        onBeginDrag: onBeginDrag,
                        isListFocused: viewState.isListFocused,
                        onFocusList: { viewState.focusList() }
                    )
                    .id(viewState.presentationID)
                    .frame(
                        width: showsPreview
                            ? HistoryPanelLayout.focusedListWidth
                            : nil
                    )
                    .frame(maxWidth: showsPreview ? nil : .infinity)

                    if showsPreview {
                        Rectangle()
                            .fill(SpotlightTheme.separator)
                            .frame(width: 1)

                        TimelineView(.everyMinute) { context in
                            HistoryPanelDetailPane(
                                item: selectedDetailItem,
                                referenceDate: context.date,
                                defaultCopyMode: preferences.defaultCopyMode,
                                onCopyDefault: {
                                    chooseSelected(mode: preferences.defaultCopyMode)
                                },
                                onCopyAlternative: {
                                    chooseSelected(mode: preferences.defaultCopyMode.alternative)
                                },
                                onTogglePin: {
                                    if let selectedDetailItem {
                                        onTogglePin(selectedDetailItem)
                                    }
                                },
                                onToggleFavorite: {
                                    if let selectedDetailItem {
                                        onToggleFavorite(selectedDetailItem)
                                    }
                                },
                                onDelete: {
                                    if let selectedDetailItem {
                                        onDelete(selectedDetailItem)
                                    }
                                }
                            )
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(width: HistoryPanelLayout.width, height: HistoryPanelLayout.height)
        .environment(viewState)
        .environment(preferences)
        .onChange(of: preferences.previewMode) { viewState.previewOverride = nil }
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let noticeMessage = viewState.noticeMessage {
                    PanelNoticeBanner(message: noticeMessage)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if viewState.undoCount > 0 {
                    UndoDeleteBanner(count: viewState.undoCount, onUndo: onUndoDelete)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.25),
            value: viewState.undoCount > 0
        )
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.25),
            value: viewState.noticeMessage
        )
    }

    private var categoryBar: some View {
        SpotlightFilterBar(
            chips: Self.categoryChips,
            selection: $viewState.selectedTypeFilter
        )
        .onChange(of: viewState.selectedTypeFilter) {
            viewState.selectedAppBundleID = nil
        }
    }

    private var sourceAppPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(sourceApps, id: \.bundleID) { app in
                    Button {
                        viewState.selectedAppBundleID = app.bundleID
                    } label: {
                        Image(nsImage: app.icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 25, height: 25)
                            .padding(4)
                            .background(
                                viewState.selectedAppBundleID == app.bundleID
                                    ? SpotlightTheme.chipSelected
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(app.name)
                    .accessibilityLabel(app.name)
                    .accessibilityAddTraits(
                        viewState.selectedAppBundleID == app.bundleID ? .isSelected : []
                    )
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(height: 38)
        .scrollIndicators(.hidden)
        .padding(.horizontal, 8)
        .background(SpotlightTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var sourceApps: [(bundleID: String, name: String, icon: NSImage)] {
        var apps: [String: (name: String, icon: NSImage)] = [:]

        for row in store.rows where !row.sourceBundleID.isEmpty {
            guard apps[row.sourceBundleID] == nil else {
                continue
            }

            apps[row.sourceBundleID] = (
                row.sourceAppName.isEmpty ? row.sourceBundleID : row.sourceAppName,
                HistoryPreviewCache.shared.sourceIcon(
                    bundleID: row.sourceBundleID,
                    fallbackDescription: row.sourceAppName
                )
            )
        }

        return apps.map { (bundleID: $0.key, name: $0.value.name, icon: $0.value.icon) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var selectedDetailItem: HistoryRow? {
        guard let selectedItemID = viewState.selectedItemID else {
            return nil
        }

        return store.rows.first { row in
            row.id == selectedItemID
                && (viewState.selectedAppBundleID == nil
                    || row.sourceBundleID == viewState.selectedAppBundleID)
                && viewState.selectedTypeFilter.includes(
                    row,
                    fullText: store.previewText(for:)
                )
                && (viewState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || HistorySearch.matches(
                        row,
                        query: viewState.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                        fullText: store.fullText(for:)
                    ))
        }
    }

    private func chooseSelected(mode: ClipboardCopyMode) {
        guard let selectedDetailItem else {
            return
        }

        guard onChoose(selectedDetailItem, mode) else {
            viewState.showNotice(copyFailureMessage(for: selectedDetailItem))
            return
        }

        onClose()
    }

    private func copyFailureMessage(for item: HistoryRow) -> String {
        switch item.type {
        case .fileURL: "复制失败：文件可能已被移动或删除。"
        case .image: "复制失败：图片内容可能已损坏。"
        case .text, .rtf, .unknown: "复制失败：内容可能已失效。"
        }
    }
}

private struct PanelNoticeBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.callout)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay { Capsule().stroke(.primary.opacity(0.12), lineWidth: 1) }
    }
}

#Preview {
    let container = try! ModelContainer(
        for: HistoryItem.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )

    HistoryPanelContentView(
        viewState: HistoryPanelViewState(),
        preferences: AppPreferences(),
        onDelete: { _ in },
        onUndoDelete: {},
        onTogglePin: { _ in },
        onToggleFavorite: { _ in },
        onChoose: { _, _ in true },
        onClose: {},
        onBeginDrag: { _, _, _ in false }
    )
    .environment(HistoryStore(modelContext: container.mainContext))
    .padding(40)
}
