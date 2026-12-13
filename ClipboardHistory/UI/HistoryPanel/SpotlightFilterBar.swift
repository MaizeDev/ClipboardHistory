import SwiftUI

/// 分类胶囊条（全部 / 文字 / 图片 …），均分宽度。
struct SpotlightFilterBar<Tag: Hashable>: View {
    struct Chip: Identifiable {
        let tag: Tag
        let title: String
        var symbol: String? = nil
        var id: Tag { tag }
    }

    let chips: [Chip]
    @Binding var selection: Tag

    var body: some View {
        HStack(spacing: 8) {
            ForEach(chips) { chip in
                let on = chip.tag == selection
                Button { selection = chip.tag } label: {
                    HStack(spacing: 5) {
                        if let s = chip.symbol { Image(systemName: s) }
                        Text(chip.title)
                    }
                    .font(SpotlightTheme.chipFont)
                    .foregroundStyle(on ? Color.primary : SpotlightTheme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: SpotlightTheme.chipHeight)
                    .background(
                        RoundedRectangle(cornerRadius: SpotlightTheme.chipRadius,
                                         style: .continuous)
                            .fill(on ? SpotlightTheme.chipSelected : SpotlightTheme.chipFill)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 8)
    }
}
