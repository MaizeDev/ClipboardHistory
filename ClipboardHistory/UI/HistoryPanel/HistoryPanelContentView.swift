//
//  HistoryPanelContentView.swift
//  ClipboardHistory
//

import SwiftData
import SwiftUI

enum HistoryPanelLayout {
    static let width: CGFloat = 760
    static let height: CGFloat = 610
    static let headerHeight: CGFloat = 76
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(HistoryStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.45)
            categoryBar
            Divider().opacity(0.35)

            HistoryListView(
                searchText: viewState.searchText,
                section: .history,
                typeFilter: viewState.selectedTypeFilter,
                selectedAppName: viewState.selectedAppName,
                selectedItemID: $viewState.selectedItemID,
                commandRequest: viewState.commandRequest,
                defaultCopyMode: preferences.defaultCopyMode,
                onDelete: onDelete,
                onTogglePin: onTogglePin,
                onToggleFavorite: onToggleFavorite,
                onChoose: onChoose,
                onCopyFailure: { item in viewState.showNotice(copyFailureMessage(for: item)) },
                onClose: onClose,
                isListFocused: viewState.isListFocused,
                onFocusList: { viewState.focusList() }
            )
            .id(viewState.presentationID)
            .environment(viewState)
        }
        .frame(width: HistoryPanelLayout.width, height: HistoryPanelLayout.height)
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
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewState.undoCount > 0)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: viewState.noticeMessage)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.primary.opacity(0.10), lineWidth: 1) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            SearchBar(text: $viewState.searchText, focusRequest: viewState.searchFocusRequest)
                .frame(maxWidth: .infinity)
            Button("关闭剪贴板历史", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .help("关闭")
        }
        .padding(.horizontal, 22)
        .frame(height: HistoryPanelLayout.headerHeight)
    }

    private var categoryBar: some View {
        HStack(spacing: 9) {
            ForEach(HistoryPanelTypeFilter.allCases) { filter in
                Button {
                    viewState.selectedTypeFilter = filter
                    viewState.selectedAppName = nil
                } label: {
                    Label(filter.title, systemImage: filter.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .foregroundStyle(viewState.selectedTypeFilter == filter && viewState.selectedAppName == nil ? Color.primary : Color.secondary)
                        .background(viewState.selectedTypeFilter == filter && viewState.selectedAppName == nil ? Color.primary.opacity(0.12) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }

            Menu {
                Button("所有来源应用") {
                    viewState.selectedAppName = nil
                }
                Divider()
                ForEach(sourceAppNames, id: \.self) { appName in
                    Button(appName) { viewState.selectedAppName = appName }
                }
            } label: {
                Label(viewState.selectedAppName ?? "App", systemImage: "app")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .foregroundStyle(viewState.selectedAppName == nil ? Color.secondary : Color.primary)
                    .background(viewState.selectedAppName == nil ? Color.primary.opacity(0.045) : Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var sourceAppNames: [String] {
        Array(Set(store.rows.map(\.sourceAppName).filter { !$0.isEmpty })).sorted()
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
    let container = try! ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    HistoryPanelContentView(viewState: HistoryPanelViewState(), preferences: AppPreferences(), onDelete: { _ in }, onUndoDelete: {}, onTogglePin: { _ in }, onToggleFavorite: { _ in }, onChoose: { _, _ in true }, onClose: {})
        .environment(HistoryStore(modelContext: container.mainContext))
        .padding(40)
}
