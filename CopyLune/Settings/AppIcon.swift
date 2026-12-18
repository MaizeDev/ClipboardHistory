import SwiftUI

enum AppIcon: String, CaseIterable {
    case luneBlue = "LuneBlue"
    case luneGraphite = "LuneGraphite"
    case pagesBlue = "PagesBlue"
    case pagesGraphite = "PagesGraphite"

    var title: String {
        switch self {
        case .luneBlue: "蓝紫弯月"
        case .luneGraphite: "石墨弯月"
        case .pagesBlue: "蓝紫双页"
        case .pagesGraphite: "石墨双页"
        }
    }

    var image: NSImage? { Self.asset(rawValue, extension: "png") }

    static func menuImage(paused: Bool) -> NSImage? {
        let name = paused ? "MenuPaused" : "MenuRecording"
        let image = asset(name, extension: "svg")?.copy() as? NSImage
        image?.isTemplate = true
        image?.size = NSSize(width: 20, height: 20)
        return image
    }

    private static func asset(_ name: String, extension ext: String) -> NSImage? {
        #if SWIFT_PACKAGE
        // 独立测试宿主不编译 Xcode 的资源目录。
        guard let url = Bundle.module.url(forResource: name, withExtension: ext,
                                          subdirectory: "Assets.xcassets/\(name).imageset") else { return nil }
        return NSImage(contentsOf: url)
        #else
        return NSImage(named: name)
        #endif
    }
}

struct AppIconPicker: View {
    @Binding var selection: AppIcon

    var body: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(AppIcon.allCases, id: \.self) { icon in
                    let selected = selection == icon
                    Button {
                        selection = icon
                    } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: icon.image ?? NSApp.applicationIconImage)
                                .resizable().interpolation(.high).frame(width: 64, height: 64)
                                .accessibilityHidden(true)
                            Text(icon.title).font(.callout)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(.tint.opacity(selected ? 0.08 : 0), in: .rect(cornerRadius: 10))
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                                    .padding(6).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        } header: { Text("应用图标") } footer: {
            Text("用于右键菜单和“关于”页面。访达始终显示默认的蓝紫弯月，菜单栏用单色图标表示记录状态。")
        }
    }
}
