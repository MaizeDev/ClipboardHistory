#!/usr/bin/env swift

import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// 生成 DMG 安装窗口背景。
//
// 用法：make_dmg_background.swift <输出目录> [配置文件路径]
//
// 读取 scripts/dmg_layout.conf（唯一布局配置），在输出目录生成三个文件：
//   background.png     1x 预览图（700 × 504 逻辑尺寸）
//   background@2x.png  2x 预览图
//   background.tiff    HiDPI 多分辨率 TIFF（Finder 实际使用的背景图，逻辑尺寸 700 × 504）
//
// 背景图的逻辑尺寸严格等于 Finder 窗口内容区尺寸，因此窗口打开后背景正好铺满，
// 不会出现白边；图标位置全部落在内容区内，也不会出现滚动条。

// MARK: - 参数与配置

let scriptDirectory = URL(fileURLWithPath: CommandLine.arguments[0])
    .deletingLastPathComponent()
    .standardizedFileURL

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(
        Data("用法：make_dmg_background.swift <输出目录> [配置文件路径]\n".utf8)
    )
    exit(1)
}

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1])
let configURL: URL = {
    if CommandLine.arguments.count >= 3 {
        return URL(fileURLWithPath: CommandLine.arguments[2])
    }
    return scriptDirectory.appendingPathComponent("dmg_layout.conf")
}()

func loadConfiguration(at url: URL) -> [String: String] {
    var values: [String: String] = [:]
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
        FileHandle.standardError.write(Data("无法读取布局配置：\(url.path)\n".utf8))
        return values
    }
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

let configuration = loadConfiguration(at: configURL)

func configNumber(_ key: String, default fallback: CGFloat) -> CGFloat {
    guard let raw = configuration[key], let value = Double(raw) else { return fallback }
    return CGFloat(value)
}

func configString(_ key: String, default fallback: String) -> String {
    configuration[key] ?? fallback
}

let contentWidth = configNumber("DMG_CONTENT_WIDTH", default: 700)
let contentHeight = configNumber("DMG_CONTENT_HEIGHT", default: 504)

let appIconPosition = NSPoint(
    x: configNumber("DMG_APP_ICON_X", default: 170),
    y: configNumber("DMG_APP_ICON_Y", default: 185)
)
let applicationsIconPosition = NSPoint(
    x: configNumber("DMG_APPLICATIONS_ICON_X", default: 530),
    y: configNumber("DMG_APPLICATIONS_ICON_Y", default: 185)
)
let notesIconPosition = NSPoint(
    x: configNumber("DMG_NOTES_ICON_X", default: 350),
    y: configNumber("DMG_NOTES_ICON_Y", default: 385)
)

let titleText = configString("DMG_TITLE_TEXT", default: "拖到「应用程序」完成安装")
let subtitleText = configString("DMG_SUBTITLE_TEXT", default: "Drag to Applications")
let signatureText = configString("DMG_SIGNATURE_TEXT", default: "MaizeDev")

// 设计坐标系：原点在内容区左上角，单位 pt；绘制时转换成 AppKit 的左下原点坐标。
func drawingRect(x: CGFloat, topY: CGFloat, width: CGFloat, height: CGFloat) -> NSRect {
    NSRect(x: x, y: contentHeight - topY - height, width: width, height: height)
}

// MARK: - 绘图工具

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
}

func font(_ name: String, _ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}

let canvasSize = NSSize(width: contentWidth, height: contentHeight)

// MARK: - 渲染画布

func makeCanvas(scale: CGFloat) -> (NSBitmapImageRep, NSGraphicsContext) {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(contentWidth * scale),
        pixelsHigh: Int(contentHeight * scale),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("无法创建 DMG 背景画布")
    }
    bitmap.size = NSSize(width: contentWidth, height: contentHeight)
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("无法创建 DMG 背景绘图环境")
    }
    return (bitmap, context)
}

let (bitmap2x, context2x) = makeCanvas(scale: 2)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context2x
context2x.imageInterpolation = .high

let canvas = NSRect(origin: .zero, size: canvasSize)

// MARK: - 底层渐变

// 参考图配色：左上偏蓝 → 中间接近白色 → 右下偏粉。
let backgroundGradient = NSGradient(colorsAndLocations: (
    color(0.831, 0.906, 1.000), 0.00
), (
    color(0.870, 0.925, 1.000), 0.22
), (
    color(0.965, 0.969, 1.000), 0.52
), (
    color(0.985, 0.941, 0.969), 0.78
), (
    color(0.973, 0.898, 0.925), 1.00
))
backgroundGradient?.draw(in: canvas, angle: -32)

// 柔和的彩色光斑，让纯色渐变更有层次（径向渐变到全透明，没有硬边）。
func drawGlow(rect: NSRect, red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    let glowPath = NSBezierPath(ovalIn: rect)
    guard let glow = NSGradient(colorsAndLocations: (
        color(red, green, blue, alpha), 0.0
    ), (
        color(red, green, blue, 0.0), 1.0
    )) else { return }
    glow.draw(in: glowPath, relativeCenterPosition: .zero)
}

drawGlow(rect: NSRect(x: -220, y: 250, width: 560, height: 460),
         red: 0.55, green: 0.73, blue: 1.00, alpha: 0.30)
drawGlow(rect: NSRect(x: 360, y: -240, width: 620, height: 520),
         red: 1.00, green: 0.62, blue: 0.75, alpha: 0.26)
drawGlow(rect: NSRect(x: 430, y: 300, width: 420, height: 380),
         red: 0.74, green: 0.66, blue: 1.00, alpha: 0.16)
drawGlow(rect: NSRect(x: 40, y: -60, width: 520, height: 360),
         red: 1.00, green: 1.00, blue: 1.00, alpha: 0.22)

// MARK: - 玻璃卡片

let panelRect = canvas.insetBy(dx: 20, dy: 20)
let panel = NSBezierPath(roundedRect: panelRect, xRadius: 26, yRadius: 26)

let panelShadow = NSShadow()
panelShadow.shadowColor = color(0.32, 0.37, 0.56, 0.14)
panelShadow.shadowBlurRadius = 16
panelShadow.shadowOffset = NSSize(width: 0, height: -5)
panelShadow.set()
color(1, 1, 1, 0.40).setFill()
panel.fill()

NSGraphicsContext.saveGraphicsState()
panelShadow.shadowColor = NSColor.clear
color(1, 1, 1, 0.80).setStroke()
panel.lineWidth = 1.1
panel.stroke()
NSGraphicsContext.restoreGraphicsState()

// 卡片顶部的高光，模拟玻璃反光。
NSGraphicsContext.saveGraphicsState()
panel.addClip()
let highlight = NSBezierPath(ovalIn: NSRect(
    x: panelRect.minX - 60,
    y: panelRect.maxY - 150,
    width: panelRect.width * 0.75,
    height: 260
))
guard let highlightGradient = NSGradient(colorsAndLocations: (
    color(1, 1, 1, 0.30), 0.0
), (
    color(1, 1, 1, 0.0), 1.0
)) else {
    fatalError("无法创建高光渐变")
}
highlightGradient.draw(in: highlight, relativeCenterPosition: .zero)
NSGraphicsContext.restoreGraphicsState()

// MARK: - 拖动箭头

// 箭头位于两个图标中心之间，垂直中心与图标中心对齐。
let arrowCenterY = contentHeight - appIconPosition.y
let shaftLeft = appIconPosition.x + 78
let shaftRight = appIconPosition.x + 220
let shaftHalfHeight: CGFloat = 15
let headHalfHeight: CGFloat = 42
let headTipX = applicationsIconPosition.x - 70

let arrowPath = NSBezierPath()
arrowPath.move(to: NSPoint(x: shaftLeft, y: arrowCenterY - shaftHalfHeight))
arrowPath.line(to: NSPoint(x: shaftRight, y: arrowCenterY - shaftHalfHeight))
arrowPath.line(to: NSPoint(x: shaftRight, y: arrowCenterY - headHalfHeight))
arrowPath.line(to: NSPoint(x: headTipX, y: arrowCenterY))
arrowPath.line(to: NSPoint(x: shaftRight, y: arrowCenterY + headHalfHeight))
arrowPath.line(to: NSPoint(x: shaftRight, y: arrowCenterY + shaftHalfHeight))
arrowPath.line(to: NSPoint(x: shaftLeft, y: arrowCenterY + shaftHalfHeight))
arrowPath.close()

let arrowShadow = NSShadow()
arrowShadow.shadowColor = color(0.20, 0.28, 0.48, 0.18)
arrowShadow.shadowBlurRadius = 14
arrowShadow.shadowOffset = NSSize(width: 0, height: -4)
arrowShadow.set()

let arrowGradient = NSGradient(colorsAndLocations: (
    color(1.000, 1.000, 1.000, 0.96), 0.00
), (
    color(0.960, 0.976, 1.000, 0.96), 0.55
), (
    color(0.878, 0.929, 1.000, 0.96), 1.00
))
arrowGradient?.draw(in: arrowPath, angle: 0)

NSGraphicsContext.saveGraphicsState()
arrowShadow.shadowColor = NSColor.clear
color(0.70, 0.79, 0.94, 0.55).setStroke()
arrowPath.lineWidth = 1
arrowPath.stroke()
NSGraphicsContext.restoreGraphicsState()

// MARK: - 文字

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
paragraph.lineBreakMode = .byTruncatingTail

// 中文主标题：位于图标标签下方、说明文件上方。
let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: font("PingFangSC-Semibold", 19, weight: .semibold),
    .foregroundColor: color(0.176, 0.227, 0.357, 0.92),
    .paragraphStyle: paragraph
]
NSAttributedString(string: titleText, attributes: titleAttributes)
    .draw(in: drawingRect(x: 60, topY: 288, width: contentWidth - 120, height: 28))

// 英文副标题。
let subtitleAttributes: [NSAttributedString.Key: Any] = [
    .font: font("HelveticaNeue-Medium", 12, weight: .medium),
    .foregroundColor: color(0.255, 0.318, 0.447, 0.52),
    .paragraphStyle: paragraph
]
NSAttributedString(string: subtitleText, attributes: subtitleAttributes)
    .draw(in: drawingRect(x: 60, topY: 315, width: contentWidth - 120, height: 18))

// 右下角署名。
let signatureStyle = NSMutableParagraphStyle()
signatureStyle.alignment = .right
let signatureAttributes: [NSAttributedString.Key: Any] = [
    .font: font("SnellRoundhand-Bold", 22, weight: .bold),
    .foregroundColor: color(0.408, 0.451, 0.573, 0.55),
    .paragraphStyle: signatureStyle
]
NSAttributedString(string: signatureText, attributes: signatureAttributes)
    .draw(in: drawingRect(x: contentWidth - 258, topY: contentHeight - 62, width: 228, height: 30))

NSGraphicsContext.restoreGraphicsState()

// MARK: - 输出

try FileManager.default.createDirectory(
    at: outputDirectory,
    withIntermediateDirectories: true
)

guard let png2x = bitmap2x.representation(using: .png, properties: [:]) else {
    fatalError("无法输出 2x 背景 PNG")
}
try png2x.write(to: outputDirectory.appendingPathComponent("background@2x.png"), options: .atomic)

// 由 2x 图高质量缩放出 1x 预览图。
let (bitmap1x, context1x) = makeCanvas(scale: 1)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context1x
context1x.imageInterpolation = .high
if let image2x = NSImage(data: png2x) {
    image2x.draw(in: NSRect(origin: .zero, size: canvasSize),
                 from: NSRect(origin: .zero, size: canvasSize),
                 operation: .copy,
                 fraction: 1.0,
                 respectFlipped: false,
                 hints: [.interpolation: NSImageInterpolation.high])
}
NSGraphicsContext.restoreGraphicsState()

guard let png1x = bitmap1x.representation(using: .png, properties: [:]) else {
    fatalError("无法输出 1x 背景 PNG")
}
try png1x.write(to: outputDirectory.appendingPathComponent("background.png"), options: .atomic)

guard let cgImage2x = bitmap2x.cgImage,
      let cgImage1x = bitmap1x.cgImage else {
    fatalError("无法获取背景 CGImage")
}

let tiffURL = outputDirectory.appendingPathComponent("background.tiff")
guard let destination = CGImageDestinationCreateWithURL(
    tiffURL as CFURL,
    UTType.tiff.identifier as CFString,
    2,
    [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary
) else {
    fatalError("无法创建背景 TIFF")
}

// 两个页面分别带 72 / 144 dpi，Finder 会按逻辑尺寸 700 × 504 显示，Retina 上自动取 2x。
let tiffProperties1x: CFDictionary = [
    kCGImagePropertyDPIWidth: 72.0,
    kCGImagePropertyDPIHeight: 72.0,
    kCGImagePropertyTIFFCompression: 5
] as CFDictionary
let tiffProperties2x: CFDictionary = [
    kCGImagePropertyDPIWidth: 144.0,
    kCGImagePropertyDPIHeight: 144.0,
    kCGImagePropertyTIFFCompression: 5
] as CFDictionary

CGImageDestinationAddImage(destination, cgImage1x, tiffProperties1x)
CGImageDestinationAddImage(destination, cgImage2x, tiffProperties2x)

guard CGImageDestinationFinalize(destination) else {
    fatalError("无法写入背景 TIFF")
}

print("背景已生成：\(outputDirectory.path)/{background.png,background@2x.png,background.tiff}（\(Int(contentWidth))×\(Int(contentHeight)) pt）")
