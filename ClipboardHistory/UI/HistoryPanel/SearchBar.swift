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
