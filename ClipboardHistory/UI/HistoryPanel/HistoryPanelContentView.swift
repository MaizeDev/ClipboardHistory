//
//  HistoryPanelContentView.swift
//  ClipboardHistory
//

import SwiftData
import SwiftUI
import AppKit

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
            categoryBar
            if viewState.selectedTypeFilter == .app {
                sourceAppPicker
            }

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
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(.white.opacity(0.16), lineWidth: 1) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            SearchBar(text: $viewState.searchText, focusRequest: viewState.searchFocusRequest)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 30)
        .frame(height: HistoryPanelLayout.headerHeight)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(HistoryPanelTypeFilter.allCases.filter { $0 != .app && $0 != .other }) { filter in
                    Button {
                        viewState.selectedTypeFilter = filter
                        viewState.selectedAppBundleID = nil
                    } label: {
                        categoryLabel(filter)
                    }
                    .buttonStyle(.plain)
                }
                appCategoryButton
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, 26)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }

    private var sourceAppPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(sourceApps, id: \.bundleID) { app in
                    Button {
                        viewState.selectedAppBundleID = app.bundleID
                    } label: {
                        Image(nsImage: app.icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                            .padding(5)
                            .background(viewState.selectedAppBundleID == app.bundleID ? Color.primary.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .help(app.name)
                    .accessibilityLabel(app.name)
                    .accessibilityAddTraits(viewState.selectedAppBundleID == app.bundleID ? .isSelected : [])
                }
            }
            .padding(.horizontal, 28)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 10)
    }

    private func categoryLabel(_ filter: HistoryPanelTypeFilter) -> some View {
        Label(filter.title, systemImage: filter.symbol)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 100)
            .frame(height: 38)
            .foregroundStyle(viewState.selectedTypeFilter == filter && viewState.selectedAppBundleID == nil ? Color.primary : Color.secondary)
            .background(viewState.selectedTypeFilter == filter && viewState.selectedAppBundleID == nil ? Color.primary.opacity(0.16) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            .modifier(CategoryGlassEffect(isSelected: viewState.selectedTypeFilter == filter && viewState.selectedAppBundleID == nil))
    }

    private var appCategoryButton: some View {
        Button {
            viewState.selectedTypeFilter = .app
            viewState.selectedAppBundleID = nil
        } label: {
            Label("App", systemImage: "app")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 100)
                .frame(height: 38)
                .foregroundStyle(viewState.selectedTypeFilter == .app && viewState.selectedAppBundleID == nil ? Color.primary : Color.secondary)
                .background(viewState.selectedTypeFilter == .app && viewState.selectedAppBundleID == nil ? Color.primary.opacity(0.16) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                .modifier(CategoryGlassEffect(isSelected: viewState.selectedTypeFilter == .app && viewState.selectedAppBundleID == nil))
        }
        .buttonStyle(.plain)
    }

    private var sourceApps: [(bundleID: String, name: String, icon: NSImage)] {
        var apps: [String: (name: String, icon: NSImage)] = [:]
        for row in store.rows where !row.sourceBundleID.isEmpty && apps[row.sourceBundleID] == nil {
            apps[row.sourceBundleID] = (
                row.sourceAppName.isEmpty ? row.sourceBundleID : row.sourceAppName,
                HistoryPreviewCache.shared.sourceIcon(bundleID: row.sourceBundleID, fallbackDescription: row.sourceAppName)
            )
        }
        return apps.map { (bundleID: $0.key, name: $0.value.name, icon: $0.value.icon) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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

private struct CategoryGlassEffect: ViewModifier {
    let isSelected: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(isSelected ? .regular.tint(.white.opacity(0.12)) : .regular, in: .rect(cornerRadius: 10))
        } else {
            content
        }
    }
}

#Preview {
    let container = try! ModelContainer(for: HistoryItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    HistoryPanelContentView(viewState: HistoryPanelViewState(), preferences: AppPreferences(), onDelete: { _ in }, onUndoDelete: {}, onTogglePin: { _ in }, onToggleFavorite: { _ in }, onChoose: { _, _ in true }, onClose: {})
        .environment(HistoryStore(modelContext: container.mainContext))
        .padding(40)
}
