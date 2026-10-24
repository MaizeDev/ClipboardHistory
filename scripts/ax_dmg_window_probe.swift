#!/usr/bin/env swift

import AppKit
import Foundation
import ApplicationServices

// 通过 Accessibility API 检查 Finder 中已打开的 DMG 安装窗口，验证：
//   1. 窗口外框高度 = 内容区高度 + 标题栏高度；
//   2. 内容区尺寸与背景图逻辑尺寸一致（不出现白边、不出现滚动条）；
//   3. 内容区没有滚动条；
//   4. 三个图标的中心坐标与布局配置一致（允许 ±2pt 误差）；
//   5. 传入 centered 时，窗口中心与屏幕可见区域中心一致（±2pt）。
//
// 用法：
//   ax_dmg_window_probe.swift close-all
//   ax_dmg_window_probe.swift close <窗口标题>
//   ax_dmg_window_probe.swift verify <窗口标题> <内容宽> <内容高> <标题栏高> "name:cx,cy;..." [centered]

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
        return nil
    }
    return value
}

func stringAttribute(_ element: AXUIElement, _ name: String) -> String {
    (attribute(element, name) as? String) ?? ""
}

func pointAttribute(_ element: AXUIElement, _ name: String) -> CGPoint? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero
    return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
}

func sizeAttribute(_ element: AXUIElement, _ name: String) -> CGSize? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var size = CGSize.zero
    return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
}

func finderApplication() -> AXUIElement? {
    guard let finder = NSRunningApplication
        .runningApplications(withBundleIdentifier: "com.apple.finder")
        .first else { return nil }
    return AXUIElementCreateApplication(finder.processIdentifier)
}

func allElements(_ root: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth <= 10 else { return [] }
    var result: [AXUIElement] = []
    let children = (attribute(root, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    for child in children {
        result.append(child)
        result.append(contentsOf: allElements(child, depth: depth + 1))
    }
    return result
}

var failures = 0
func check(_ condition: Bool, _ description: String, detail: String = "") {
    if condition {
        print("  ✅ \(description)")
    } else {
        failures += 1
        print("  ❌ \(description)" + (detail.isEmpty ? "" : "（\(detail)）"))
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("用法：ax_dmg_window_probe.swift close-all | close <窗口标题> | verify <窗口标题> <内容宽> <内容高> <标题栏高> \"name:cx,cy;...\" [centered]")
    exit(2)
}

guard let finder = finderApplication() else {
    print("❌ Finder 未运行")
    exit(1)
}

func closeWindows(titled windowTitle: String?) -> Int {
    let windows = (attribute(finder, kAXWindowsAttribute) as? [AXUIElement]) ?? []
    var closedCount = 0
    for window in windows {
        if let windowTitle, stringAttribute(window, kAXTitleAttribute) != windowTitle {
            continue
        }
        for element in allElements(window, depth: 2) {
            if stringAttribute(element, kAXSubroleAttribute) == "AXCloseButton" {
                AXUIElementPerformAction(element, kAXPressAction as CFString)
                closedCount += 1
            }
        }
    }
    return closedCount
}

if arguments[1] == "close-all" {
    let closedCount = closeWindows(titled: nil)
    print("已关闭 \(closedCount) 个 Finder 窗口")
    exit(0)
}

if arguments[1] == "close" {
    guard arguments.count >= 3 else {
        print("close 需要窗口标题")
        exit(2)
    }
    let closedCount = closeWindows(titled: arguments[2])
    print("已关闭标题为「\(arguments[2])」的 \(closedCount) 个 Finder 窗口")
    exit(0)
}

guard arguments[1] == "verify", arguments.count >= 6 else {
    print("参数错误")
    exit(2)
}

let windowTitle = arguments[2]
let expectedContentWidth = Double(arguments[3]) ?? 700
let expectedContentHeight = Double(arguments[4]) ?? 504
let expectedTitleBarHeight = Double(arguments[5]) ?? 32
let iconSpecification = arguments[6]
let expectCentered = arguments.count >= 8 && arguments[7] == "centered"

var expectedIcons: [(name: String, center: CGPoint)] = []
for entry in iconSpecification.split(separator: ";") {
    let parts = entry.split(separator: ":")
    guard parts.count == 2 else { continue }
    let coordinates = parts[1].split(separator: ",")
    guard coordinates.count == 2,
          let x = Double(coordinates[0]),
          let y = Double(coordinates[1]) else { continue }
    expectedIcons.append((String(parts[0]), CGPoint(x: x, y: y)))
}

let windows = (attribute(finder, kAXWindowsAttribute) as? [AXUIElement]) ?? []
guard let window = windows.first(where: { stringAttribute($0, kAXTitleAttribute) == windowTitle }) else {
    print("❌ 找不到标题为「\(windowTitle)」的 Finder 窗口")
    exit(1)
}

guard let windowPosition = pointAttribute(window, kAXPositionAttribute),
      let windowSize = sizeAttribute(window, kAXSizeAttribute) else {
    print("❌ 无法读取窗口位置/尺寸")
    exit(1)
}

print("窗口：\(windowTitle) 位置 \(windowPosition) 尺寸 \(windowSize)")
check(
    abs(windowSize.width - expectedContentWidth) <= 1,
    "窗口宽度 = 内容区宽度 \(Int(expectedContentWidth))pt",
    detail: "实际 \(windowSize.width)"
)

// 内容区（AXScrollArea）与图标
let descendants = allElements(window)
guard let scrollArea = descendants.first(where: {
    stringAttribute($0, kAXRoleAttribute) == kAXScrollAreaRole
}) else {
    print("❌ 找不到窗口内容区（AXScrollArea）")
    exit(1)
}
guard let contentPosition = pointAttribute(scrollArea, kAXPositionAttribute),
      let contentSize = sizeAttribute(scrollArea, kAXSizeAttribute) else {
    print("❌ 无法读取内容区尺寸")
    exit(1)
}

print("内容区：位置 \(contentPosition) 尺寸 \(contentSize)")
check(
    abs(contentSize.width - expectedContentWidth) <= 1 && abs(contentSize.height - expectedContentHeight) <= 1,
    "内容区尺寸 = 背景图逻辑尺寸 \(Int(expectedContentWidth))×\(Int(expectedContentHeight))pt（无白边）",
    detail: "实际 \(contentSize.width)×\(contentSize.height)"
)

let titleBarHeight = windowSize.height - contentSize.height
check(
    abs(titleBarHeight - expectedTitleBarHeight) <= 1,
    "标题栏高度 = \(Int(expectedTitleBarHeight))pt",
    detail: "实际 \(titleBarHeight)pt"
)

let scrollBars = descendants.filter { stringAttribute($0, kAXRoleAttribute) == kAXScrollBarRole }
check(scrollBars.isEmpty, "内容区没有滚动条")

// 窗口居中：AX 坐标以主屏左上角为原点（y 向下）；NSScreen 坐标以主屏左下角为原点。
// 多显示器时按窗口中心所处的屏幕（visibleFrame）判断，避免主屏判断误报。
if expectCentered {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 0
    let actualCenter = CGPoint(
        x: windowPosition.x + windowSize.width / 2,
        y: windowPosition.y + windowSize.height / 2
    )
    var expectedCenter: CGPoint?
    for screen in NSScreen.screens {
        let visible = screen.visibleFrame
        let visibleRectInAXCoordinates = CGRect(
            x: visible.minX,
            y: primaryHeight - visible.maxY,
            width: visible.width,
            height: visible.height
        )
        if visibleRectInAXCoordinates.insetBy(dx: -20, dy: -20).contains(actualCenter) {
            expectedCenter = CGPoint(x: visible.midX, y: primaryHeight - visible.midY)
            break
        }
    }
    if let expectedCenter {
        check(
            abs(actualCenter.x - expectedCenter.x) <= 2 && abs(actualCenter.y - expectedCenter.y) <= 2,
            "窗口在所在屏幕可见区域居中",
            detail: "期望中心 (\(Int(expectedCenter.x)), \(Int(expectedCenter.y)))，实际 (\(Int(actualCenter.x)), \(Int(actualCenter.y)))"
        )
    } else {
        print("  ⚠️  无法确定窗口所在屏幕，跳过居中校验")
    }
}

// 图标检查：Finder 图标视图中的 AXImage 中心应当等于配置坐标
let iconImages = descendants.filter {
    stringAttribute($0, kAXRoleAttribute) == kAXImageRole &&
    !stringAttribute($0, kAXDescriptionAttribute).isEmpty
}
for expected in expectedIcons {
    guard let image = iconImages.first(where: {
        stringAttribute($0, kAXDescriptionAttribute) == expected.name ||
        stringAttribute($0, kAXTitleAttribute) == expected.name
    }) else {
        check(false, "找到图标「\(expected.name)」")
        continue
    }
    guard let imagePosition = pointAttribute(image, kAXPositionAttribute),
          let imageSize = sizeAttribute(image, kAXSizeAttribute) else {
        check(false, "读取图标「\(expected.name)」位置/尺寸")
        continue
    }
    let center = CGPoint(
        x: imagePosition.x + imageSize.width / 2 - contentPosition.x,
        y: imagePosition.y + imageSize.height / 2 - contentPosition.y
    )
    check(
        abs(center.x - expected.center.x) <= 2 && abs(center.y - expected.center.y) <= 2,
        "图标「\(expected.name)」中心 = (\(Int(expected.center.x)), \(Int(expected.center.y)))pt",
        detail: "实际 (\(Int(center.x)), \(Int(center.y)))"
    )
}

if failures == 0 {
    print("✅ DMG 窗口布局验证通过")
    exit(0)
} else {
    print("❌ DMG 窗口布局验证失败：\(failures) 项")
    exit(1)
}
