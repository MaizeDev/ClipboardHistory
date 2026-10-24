#!/usr/bin/env swift

import AppKit
import Foundation

// 生成 DMG 安装窗口效果预览图（合成图，不需要屏幕录制权限）。
//
// 用法：render_dmg_preview.swift <背景目录> <App 路径> <安装说明文件图标路径> <输出 PNG>
//
// 背景目录由 make_dmg_background.swift 生成，必须包含 background@2x.png。
// 窗口尺寸、图标坐标、标题栏高度均来自 scripts/dmg_layout.conf，与实际 DMG 保持一致：
// 窗口内容区 = 背景逻辑尺寸，图标中心 = Finder 中 Iloc 坐标，因此预览即真实效果。

let arguments = CommandLine.arguments
guard arguments.count >= 5 else {
    FileHandle.standardError.write(
        Data("用法：render_dmg_preview.swift <背景目录> <App 路径> <安装说明图标路径> <输出 PNG>\n".utf8)
    )
    exit(1)
}

let backgroundDirectory = URL(fileURLWithPath: arguments[1])
let applicationURL = URL(fileURLWithPath: arguments[2])
let notesIconURL = URL(fileURLWithPath: arguments[3])
let outputURL = URL(fileURLWithPath: arguments[4])

let scriptDirectory = URL(fileURLWithPath: arguments[0])
    .deletingLastPathComponent()
    .standardizedFileURL
let configurationURL = scriptDirectory.appendingPathComponent("dmg_layout.conf")

func loadConfiguration(at url: URL) -> [String: String] {
    var values: [String: String] = [:]
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return values }
    for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.hasPrefix("#"), let separatorIndex = line.firstIndex(of: "=") else {
            continue
        }
        let key = String(line[..<separatorIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        var value = String(line[line.index(after: separatorIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 2 {
            let firstCharacter = value.first!
            let lastCharacter = value.last!
            if firstCharacter == lastCharacter, firstCharacter == "\"" || firstCharacter == "'" {
                value = String(value.dropFirst().dropLast())
            }
        }
        values[key] = value
    }
    return values
}

let configuration = loadConfiguration(at: configurationURL)
func configNumber(_ key: String, default fallback: CGFloat) -> CGFloat {
    guard let raw = configuration[key], let value = Double(raw) else { return fallback }
    return CGFloat(value)
}

let contentSize = NSSize(
    width: configNumber("DMG_CONTENT_WIDTH", default: 700),
    height: configNumber("DMG_CONTENT_HEIGHT", default: 504)
)
let titleBarHeight = configNumber("DMG_TITLE_BAR_HEIGHT", default: 32)
let iconSize = configNumber("DMG_ICON_SIZE", default: 112)
let textSize = configNumber("DMG_TEXT_SIZE", default: 13)
let volumeName = configuration["DMG_VOLUME_NAME"] ?? "ClipboardHistory"
let notesFileName = configuration["DMG_NOTES_FILE_NAME"] ?? "安装说明.txt"

let iconPositions: [(name: String, center: NSPoint)] = [
    ("ClipboardHistory.app", NSPoint(
        x: configNumber("DMG_APP_ICON_X", default: 170),
        y: configNumber("DMG_APP_ICON_Y", default: 185)
    )),
    ("Applications", NSPoint(
        x: configNumber("DMG_APPLICATIONS_ICON_X", default: 530),
        y: configNumber("DMG_APPLICATIONS_ICON_Y", default: 185)
    )),
    (notesFileName, NSPoint(
        x: configNumber("DMG_NOTES_ICON_X", default: 350),
        y: configNumber("DMG_NOTES_ICON_Y", default: 385)
    ))
]

let windowSize = NSSize(width: contentSize.width, height: contentSize.height + titleBarHeight)
let margin: CGFloat = 56
let canvasSize = NSSize(width: windowSize.width + margin * 2, height: windowSize.height + margin * 2)
let scale: CGFloat = 2

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(canvasSize.width * scale),
    pixelsHigh: Int(canvasSize.height * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("无法创建预览画布")
}
bitmap.size = canvasSize

guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("无法创建预览绘图环境")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
}

// 预览画布背景
color(0.965, 0.968, 0.975).setFill()
NSRect(origin: .zero, size: canvasSize).fill()

let windowRect = NSRect(
    x: margin,
    y: margin,
    width: windowSize.width,
    height: windowSize.height
)
let windowPath = NSBezierPath(roundedRect: windowRect, xRadius: 10, yRadius: 10)

// 窗口投影
let windowShadow = NSShadow()
windowShadow.shadowColor = color(0, 0, 0, 0.30)
windowShadow.shadowBlurRadius = 30
windowShadow.shadowOffset = NSSize(width: 0, height: -10)
windowShadow.set()
color(0.20, 0.20, 0.21).setFill()
windowPath.fill()

NSGraphicsContext.saveGraphicsState()
NSShadow().set()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
windowPath.addClip()

// 标题栏（浅色外观，与 Finder 一致）
let titleBarRect = NSRect(
    x: windowRect.minX,
    y: windowRect.maxY - titleBarHeight,
    width: windowRect.width,
    height: titleBarHeight
)
NSGradient(colors: [
    color(0.972, 0.972, 0.977),
    color(0.925, 0.925, 0.933)
])?.draw(in: titleBarRect, angle: -90)

// 标题栏底部分隔线
color(0.80, 0.80, 0.82, 0.90).setFill()
NSRect(x: titleBarRect.minX, y: titleBarRect.minY, width: titleBarRect.width, height: 1).fill()

// 交通灯
let trafficLightColors = [
    color(1.000, 0.372, 0.341),
    color(0.996, 0.741, 0.180),
    color(0.157, 0.784, 0.251)
]
for (index, lightColor) in trafficLightColors.enumerated() {
    let center = NSPoint(
        x: windowRect.minX + 16 + CGFloat(index) * 20,
        y: titleBarRect.midY
    )
    lightColor.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)).fill()
}

// 标题：文件夹图标 + 卷名
let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: titleFont,
    .foregroundColor: color(0.24, 0.24, 0.26)
]
let titleString = NSAttributedString(string: volumeName, attributes: titleAttributes)
let titleSize = titleString.size()
let titleIconSide: CGFloat = 16
let titleGroupWidth = titleIconSide + 6 + titleSize.width
let titleGroupStartX = windowRect.midX - titleGroupWidth / 2
let titleIconRect = NSRect(
    x: titleGroupStartX,
    y: titleBarRect.midY - titleIconSide / 2,
    width: titleIconSide,
    height: titleIconSide
)
if let folderIcon = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil) {
    let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        .applying(.init(paletteColors: [color(0.55, 0.55, 0.57)]))
    (folderIcon.withSymbolConfiguration(symbolConfiguration) ?? folderIcon).draw(in: titleIconRect)
}
titleString.draw(at: NSPoint(
    x: titleGroupStartX + titleIconSide + 6,
    y: titleBarRect.midY - titleSize.height / 2
))

// 内容区：背景图（铺满内容区，无白边）
let contentRect = NSRect(
    x: windowRect.minX,
    y: windowRect.minY,
    width: contentSize.width,
    height: contentSize.height
)
let backgroundURL = backgroundDirectory.appendingPathComponent("background@2x.png")
if let backgroundImage = NSImage(contentsOf: backgroundURL) {
    backgroundImage.draw(in: contentRect,
                         from: NSRect(origin: .zero, size: backgroundImage.size),
                         operation: .copy,
                         fraction: 1.0,
                         respectFlipped: false,
                         hints: [.interpolation: NSImageInterpolation.high])
}

// Finder 图标（内容区坐标原点在左上角）
func contentRectForCenter(_ center: NSPoint, size: CGFloat) -> NSRect {
    NSRect(
        x: contentRect.minX + center.x - size / 2,
        y: contentRect.maxY - center.y - size / 2,
        width: size,
        height: size
    )
}

let applicationsIcon = NSWorkspace.shared.icon(forFile: "/Applications")
let notesIcon = NSImage(contentsOf: notesIconURL) ?? NSWorkspace.shared.icon(forFileType: "txt")
let icons: [String: NSImage] = [
    "ClipboardHistory.app": NSWorkspace.shared.icon(forFile: applicationURL.path),
    "Applications": applicationsIcon,
    notesFileName: notesIcon
]

for (name, center) in iconPositions {
    guard let icon = icons[name] else { continue }
    let rect = contentRectForCenter(center, size: iconSize)
    icon.size = NSSize(width: iconSize, height: iconSize)
    icon.draw(in: rect)

    // Finder 图标下方文字
    let labelParagraph = NSMutableParagraphStyle()
    labelParagraph.alignment = .center
    labelParagraph.lineBreakMode = .byTruncatingMiddle
    let labelAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: textSize, weight: .regular),
        .foregroundColor: color(0.11, 0.11, 0.12),
        .paragraphStyle: labelParagraph,
        .shadow: {
            let shadow = NSShadow()
            shadow.shadowColor = color(1, 1, 1, 0.95)
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = NSSize(width: 0, height: 0)
            return shadow
        }()
    ]
    let labelHeight: CGFloat = 17
    let labelRect = NSRect(
        x: contentRect.minX + center.x - 90,
        y: contentRect.maxY - center.y - iconSize / 2 - 3 - labelHeight,
        width: 180,
        height: labelHeight
    )
    NSAttributedString(string: name, attributes: labelAttributes).draw(in: labelRect)
}

NSGraphicsContext.restoreGraphicsState()
NSGraphicsContext.restoreGraphicsState()

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("无法输出预览 PNG")
}
try png.write(to: outputURL, options: .atomic)
print("预览已生成：\(outputURL.path)")
