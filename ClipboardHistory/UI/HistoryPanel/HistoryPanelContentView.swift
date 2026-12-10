//
//  HistoryPanelContentView.swift
//  ClipboardHistory
//

import SwiftData
import SwiftUI

enum HistoryPanelLayout {
    static let width: CGFloat = 900
    static let height: CGFloat = 650

    /// 顶部标题栏的高度。这一块同时是拖动浮窗的区域。
    static let headerHeight: CGFloat = 58

    /// 标题栏左侧关闭按钮占用的宽度，这一段不作为拖动区域。
    static let headerDragInset: CGFloat = 56
    static let headerDragMaxX: CGFloat = 250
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

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @Environment(HistoryStore.self)
    private var store

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
                .opacity(0.45)

            HStack(spacing: 0) {
                sidebar
                    .frame(width: 300)

                Divider()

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
                        onTogglePin: { selectedDetailItem.map(onTogglePin) },
                        onToggleFavorite: { selectedDetailItem.map(onToggleFavorite) },
                        onDelete: { selectedDetailItem.map(onDelete) }
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(
            width: HistoryPanelLayout.width,
            height: HistoryPanelLayout.height
        )
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if let noticeMessage = viewState.noticeMessage {
                    PanelNoticeBanner(message: noticeMessage)
                        .transition(
                            .move(edge: .bottom).combined(with: .opacity)
                        )
                }

                if viewState.undoCount > 0 {
                    UndoDeleteBanner(
                        count: viewState.undoCount,
                        onUndo: onUndoDelete
                    )
                    .transition(
                        .move(edge: .bottom).combined(with: .opacity)
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.25),
            value: viewState.undoCount > 0
        )
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.25),
            value: viewState.noticeMessage
        )
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button("关闭剪贴板历史", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(.primary.opacity(0.08), in: Circle())
                .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text("剪贴板")
                    .font(.system(size: 15, weight: .semibold))
                Text(viewState.selectedSection.title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            SearchBar(
                text: $viewState.searchText,
                focusRequest: viewState.searchFocusRequest
            )
            .frame(width: 390)

            Label("仅本机", systemImage: "lock.shield")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.045), in: Capsule())
        }
        .padding(.horizontal, 16)
        .frame(height: HistoryPanelLayout.headerHeight)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            Picker("显示内容", selection: $viewState.selectedSection) {
                ForEach(HistoryPanelSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)

            HStack(spacing: 8) {
                typeFilterMenu

                Spacer(minLength: 0)

                Text("\(filteredItemCount) 条")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 9)

            Divider()
                .padding(.horizontal, 12)

            HistoryListView(
                searchText: viewState.searchText,
                section: viewState.selectedSection,
                typeFilter: viewState.selectedTypeFilter,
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
                isListFocused: viewState.isListFocused,
                onFocusList: { viewState.focusList() }
            )
            .id(viewState.presentationID)
            .environment(viewState)
            .padding(.horizontal, 8)
            .padding(.top, 5)
            .padding(.bottom, 8)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var typeFilterMenu: some View {
        Menu {
            ForEach(HistoryPanelTypeFilter.allCases) { filter in
                Button {
                    viewState.selectedTypeFilter = filter
                } label: {
                    if viewState.selectedTypeFilter == filter {
                        Label(filter.title, systemImage: "checkmark")
                    } else {
                        Text(filter.title)
                    }
                }
            }
        } label: {
            Label(viewState.selectedTypeFilter.title, systemImage: "line.3.horizontal.decrease")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("按内容类型筛选")
    }

    private var filteredItemCount: Int {
        store.rows.filter { row in
            (viewState.selectedSection == .history || row.isFavorite)
                && viewState.selectedTypeFilter.includes(row.type)
        }.count
    }

    private var selectedDetailItem: HistoryRow? {
        guard let selectedItemID = viewState.selectedItemID else {
            return nil
        }

        return store.rows.first { row in
            row.id == selectedItemID
                && (viewState.selectedSection == .history || row.isFavorite)
                && viewState.selectedTypeFilter.includes(row.type)
        }
    }

    private func chooseSelected(mode: ClipboardCopyMode) {
        guard let item = selectedDetailItem else {
            return
        }

        guard onChoose(item, mode) else {
            viewState.showNotice(copyFailureMessage(for: item))
            return
        }

        onClose()
    }

    /// 复制失败时给用户的提示。文件记录最常见的原因是文件被移动或删除了。
    private func copyFailureMessage(for item: HistoryRow) -> String {
        switch item.type {
        case .fileURL:
            "复制失败：文件可能已被移动或删除。"
        case .image:
            "复制失败：图片内容可能已损坏。"
        case .text, .rtf, .unknown:
            "复制失败：内容可能已失效。"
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
            .overlay {
                Capsule()
                    .stroke(.primary.opacity(0.12), lineWidth: 1)
            }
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
        onClose: {}
    )
    .environment(HistoryStore(modelContext: container.mainContext))
    .padding(40)
}
