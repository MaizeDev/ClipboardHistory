import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "通用"
    case shortcuts = "快捷键"
    case history = "历史记录"
    case cleanup = "清理"
    case files = "文件与图片"
    case privacy = "隐私与权限"
    case about = "关于"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "command"
        case .history: "clock.arrow.circlepath"
        case .cleanup: "trash"
        case .files: "photo.on.rectangle"
        case .privacy: "hand.raised"
        case .about: "info.circle"
        }
    }
}

@Observable @MainActor
final class SettingsNavigation {
    var page: SettingsPage = .general
}

struct SettingsSidebar: View {
    @Binding var selection: SettingsPage
    @FocusState private var focusedPage: SettingsPage?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            group("使用体验", [.general, .shortcuts])
            group("数据管理", [.history, .cleanup, .files])
            group("应用", [.privacy, .about])
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 22)
        .frame(width: 182)
        .background(.regularMaterial)
        .onChange(of: selection) { focusedPage = selection }
    }

    private func group(_ title: String, _ pages: [SettingsPage]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                .padding(.leading, 10).padding(.bottom, 4)
            ForEach(pages) { page in
                Button {
                    selection = page
                    focusedPage = page
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol).frame(width: 18)
                        Text(page.rawValue).fontWeight(selection == page ? .medium : .regular)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
                    .background(.primary.opacity(selection == page ? 0.09 : 0), in: .rect(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focusedPage, equals: page)
                .focusEffectDisabled()
                .accessibilityAddTraits(selection == page ? .isSelected : [])
            }
        }
    }
}
