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
        HistoryPanelTypeFilter.all, .text, .image, .link, .file, .app
    ].map { .init(tag: $0, title: $0.title, symbol: $0.symbol) }

    private var showsGrid: Bool {
        viewState.selectedTypeFilter == .app && viewState.selectedAppBundleID == nil
    }

    private var showsPreview: Bool { viewState.showsPreview(preferences.previewMode) }

    var body: some View {
        SpotlightPanel {
            VStack(spacing: 0) {
                SearchBar(
                    text: $viewState.searchText,
                    focusRequest: viewState.searchFocusRequest,
                    searchingApps: showsGrid,
                    favoritesOnly: viewState.selectedSection == .favorites,
                    toggleFavorites: viewState.toggleFavorites,
                    previewShown: showsPreview,
                    togglePreview: { viewState.previewOverride = !showsPreview }
                )

                categoryBar
                if showsGrid {
                    SourceAppGrid()
                } else {
                    if viewState.selectedTypeFilter == .app {
                        appHeader
                    }
                    records
                }
            }
        }
        .frame(width: HistoryPanelLayout.width, height: HistoryPanelLayout.height)
        .environment(viewState)
        .environment(preferences)
        .onChange(of: preferences.previewMode) { viewState.previewOverride = nil }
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
        .disabled(viewState.filePrompt != nil)
        .accessibilityHidden(viewState.filePrompt != nil)
        .overlay {
            if let prompt = viewState.filePrompt, let cleanup = viewState.cleanup {
                FileCleanupDialog(prompt: prompt, panel: viewState, cleanup: cleanup).id(prompt.id)
            }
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

    private var records: some View {
        HStack(spacing: 0) {
            HistoryListView(
                searchText: viewState.searchText,
                section: viewState.selectedSection,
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
                    copyFailed(item)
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

    private var appHeader: some View {
        let app = sourceApps.first { $0.id == viewState.selectedAppBundleID }
        return HStack(spacing: 8) {
            Button("全部应用", systemImage: "chevron.left") { viewState.openApp(nil) }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor).help("返回应用网格 (Esc)")
            if let app {
                Image(nsImage: app.icon).resizable().frame(width: 22, height: 22)
                Text(app.name).fontWeight(.medium).lineLimit(1)
                Text("\(app.count) 条").foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.horizontal, 12).frame(height: 38)
    }

    private var categoryBar: some View {
        SpotlightFilterBar(
            chips: Self.categoryChips,
            selection: Binding(get: { viewState.selectedTypeFilter }, set: viewState.selectCategory)
        )
    }

    private var sourceApps: [SourceApp] { SourceApp.grouped(viewState.selectedSection.rows(in: store.rows)) }

    private var selectedDetailItem: HistoryRow? {
        guard let selectedItemID = viewState.selectedItemID else {
            return nil
        }

        return store.rows.first { row in
            row.id == selectedItemID
                && (viewState.selectedAppBundleID == nil
                    || row.sourceBundleID == viewState.selectedAppBundleID)
                && (viewState.selectedSection == .history || row.isFavorite)
                && viewState.selectedTypeFilter.includes(row)
                && (viewState.selectedTypeFilter != .link || store.linkFlag(for: row) == true)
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
            copyFailed(selectedDetailItem)
            return
        }

        onClose()
    }

    private func copyFailed(_ item: HistoryRow) {
        if item.type == .fileURL, viewState.cleanup?.available == true {
            viewState.inspectFile(item, explicit: true)
        } else {
            viewState.showNotice(copyFailureMessage(for: item))
        }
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
