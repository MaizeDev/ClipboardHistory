import SwiftUI

/// 外层圆角深色面板：背景、描边、阴影。
struct SpotlightPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightTheme.panelRadius,
                                     style: .continuous)
        content
            .padding(SpotlightTheme.panelPadding)
            .background(shape.fill(SpotlightTheme.panelFill))
            .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .clipShape(shape)
    }
}
