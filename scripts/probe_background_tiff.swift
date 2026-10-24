#!/usr/bin/env swift

import Foundation
import ImageIO
import UniformTypeIdentifiers

// 校验 DMG 背景图必须是「逻辑尺寸 = Finder 内容区尺寸」的 HiDPI 多分辨率 TIFF。
//
// 用法：probe_background_tiff.swift <background.tiff> <内容区宽> <内容区高>
//
// 通过标准（与 scripts/make_dmg_background.swift 的输出一致）：
//   - 恰好 2 页；
//   - 第 1 页 72 dpi、像素尺寸 = 内容区尺寸；
//   - 第 2 页 144 dpi、像素尺寸 = 2 倍内容区尺寸；
//   - 两页的逻辑尺寸都等于内容区尺寸（64×504 pt 之类会报错）。

let arguments = CommandLine.arguments
guard arguments.count >= 4,
      let expectedWidth = Double(arguments[2]),
      let expectedHeight = Double(arguments[3]) else {
    FileHandle.standardError.write(
        Data("用法：probe_background_tiff.swift <background.tiff> <内容区宽> <内容区高>\n".utf8)
    )
    exit(2)
}

let tiffURL = URL(fileURLWithPath: arguments[1])
guard let source = CGImageSourceCreateWithURL(tiffURL as CFURL, nil) else {
    print("❌ 无法读取背景图：\(tiffURL.path)")
    exit(1)
}

let pageCount = CGImageSourceGetCount(source)
guard pageCount == 2 else {
    print("❌ 背景图应为 2 页（1x + 2x），实际 \(pageCount) 页")
    exit(1)
}

var failures = 0
for index in 0..<pageCount {
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
        print("❌ 无法读取第 \(index + 1) 页属性")
        failures += 1
        continue
    }
    let width = properties[kCGImagePropertyPixelWidth] as? Double ?? 0
    let height = properties[kCGImagePropertyPixelHeight] as? Double ?? 0
    let dpiWidth = properties[kCGImagePropertyDPIWidth] as? Double ?? 0
    let dpiHeight = properties[kCGImagePropertyDPIHeight] as? Double ?? 0
    let logicalWidth = dpiWidth > 0 ? width * 72.0 / dpiWidth : 0
    let logicalHeight = dpiHeight > 0 ? height * 72.0 / dpiHeight : 0
    let expectedScale = index == 0 ? 1.0 : 2.0
    let ok = abs(logicalWidth - expectedWidth) <= 0.5
        && abs(logicalHeight - expectedHeight) <= 0.5
        && abs(width - expectedWidth * expectedScale) <= 0.5
        && abs(height - expectedHeight * expectedScale) <= 0.5
        && abs(dpiWidth - 72.0 * expectedScale) <= 0.5
        && abs(dpiHeight - 72.0 * expectedScale) <= 0.5
    if ok {
        print("  ✅ 第 \(index + 1) 页：\(Int(width))×\(Int(height)) px @ \(Int(dpiWidth)) dpi（逻辑 \(Int(logicalWidth))×\(Int(logicalHeight)) pt）")
    } else {
        failures += 1
        print("  ❌ 第 \(index + 1) 页应为 \(Int(expectedWidth * expectedScale))×\(Int(expectedHeight * expectedScale)) px @ \(Int(72 * expectedScale)) dpi，实际 \(Int(width))×\(Int(height)) px @ \(Int(dpiWidth)) dpi")
    }
}

if failures == 0 {
    print("  ✅ 背景图 HiDPI 多分辨率校验通过")
    exit(0)
} else {
    print("❌ 背景图校验失败：\(failures) 项")
    exit(1)
}
