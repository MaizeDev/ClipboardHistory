import SwiftUI

/// Keep one material surface for the floating panel; rows provide contrast, not more glass.
struct SpotlightPanel<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(AppPreferences.self) private var preferences
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightTheme.panelRadius, style: .continuous)
        let panel = content.padding(SpotlightTheme.panelPadding).clipShape(shape)
        if reduceTransparency || !preferences.useGlass {
            panel.background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(SpotlightTheme.separator))
        } else if #available(macOS 26.0, *) {
            panel.glassEffect(.regular, in: shape)
        } else {
            panel.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(SpotlightTheme.separator))
        }
    }
}
