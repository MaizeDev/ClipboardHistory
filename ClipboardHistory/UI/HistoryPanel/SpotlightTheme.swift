import SwiftUI

/// 所有尺寸/颜色集中在这里，改外观只动这个文件。
enum SpotlightTheme {
    // 尺寸
    static let panelWidth: CGFloat = 680
    static let panelRadius: CGFloat = 26
    static let panelPadding: CGFloat = 12
    static let rowHeight: CGFloat = 58
    static let rowRadius: CGFloat = 14
    static let iconSize: CGFloat = 38
    static let chipHeight: CGFloat = 30
    static let chipRadius: CGFloat = 10

    // 颜色
    static let panelFill = Color(white: 0.125)
    static let rowSelected = Color.white.opacity(0.14)
    static let rowHover = Color.white.opacity(0.07)
    static let chipFill = Color.white.opacity(0.10)
    static let chipSelected = Color.white.opacity(0.22)
    static let separator = Color.white.opacity(0.10)
    static let secondary = Color.white.opacity(0.50)
    static let tertiary = Color.white.opacity(0.30)

    // 字体
    static let searchFont = Font.system(size: 22, weight: .regular)
    static let titleFont = Font.system(size: 14, weight: .semibold)
    static let subtitleFont = Font.system(size: 12)
    static let chipFont = Font.system(size: 12, weight: .medium)
}
