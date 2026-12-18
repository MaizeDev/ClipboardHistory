//
//  SearchBar.swift
//  ClipboardHistory
//

import SwiftUI

struct SearchBar: View {

    @Binding
    var text: String

    let focusRequest: Int
    let searchingApps: Bool
    let favoritesOnly: Bool
    let toggleFavorites: () -> Void
    let previewShown: Bool
    let togglePreview: () -> Void

    @FocusState
    private var isFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(SpotlightTheme.secondary)

                TextField(
                    "",
                    text: $text,
                    prompt: Text(searchingApps ? "搜索应用" : "搜索剪贴板历史")
                        .foregroundStyle(SpotlightTheme.secondary)
                )
                .textFieldStyle(.plain)
                .focused($isFocused)
                .font(SpotlightTheme.searchFont)

                if !text.isEmpty {
                    Button("清除搜索", systemImage: "xmark.circle.fill") {
                        text = ""
                        isFocused = true
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(SpotlightTheme.secondary)
                    .buttonStyle(.plain)
                    .help("清除搜索")
                }
                Button(action: toggleFavorites) {
                    Image(systemName: favoritesOnly ? "star.fill" : "star")
                        .font(.system(size: 17))
                        .foregroundStyle(favoritesOnly ? Color.accentColor : SpotlightTheme.secondary)
                        .frame(width: 30, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(favoritesOnly ? "显示全部历史" : "只看收藏")
                .accessibilityLabel("只看收藏")
                .accessibilityValue(favoritesOnly ? "已开启" : "已关闭")
                .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
                Button(previewShown ? "隐藏预览" : "显示预览", systemImage: "sidebar.right", action: togglePreview)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.system(size: 17))
                    .foregroundStyle(previewShown ? Color.accentColor : SpotlightTheme.secondary)
                    .opacity(searchingApps ? 0 : 1).disabled(searchingApps)
                    .help(previewShown ? "本次隐藏预览" : "本次显示预览")
            }
            .padding(.horizontal, 10)
            .frame(height: 40)

            Rectangle()
                .fill(SpotlightTheme.separator)
                .frame(height: 1)
        }
        .onAppear {
            isFocused = true
        }
        .onChange(of: focusRequest) {
            isFocused = true
        }
    }
}
