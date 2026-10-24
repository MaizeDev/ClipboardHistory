#!/usr/bin/swift

import AppKit
import Foundation

// 给 DMG 内的某个文件设置自定义图标，避免“安装说明.txt”显示成用户机器上
// 关联的第三方编辑器图标，保证不同电脑上看到的是统一的文档图标。
//
// 用法：set_file_icon.swift <目标文件路径> <图标文件路径(.icns/.png)>

guard CommandLine.arguments.count == 3 else {
    FileHandle.standardError.write(
        Data("用法：set_file_icon.swift <目标文件路径> <图标文件路径>\n".utf8)
    )
    exit(1)
}

let targetPath = CommandLine.arguments[1]
let iconPath = CommandLine.arguments[2]

guard FileManager.default.fileExists(atPath: targetPath) else {
    FileHandle.standardError.write(Data("目标文件不存在：\(targetPath)\n".utf8))
    exit(1)
}

guard let icon = NSImage(contentsOfFile: iconPath) else {
    FileHandle.standardError.write(Data("无法读取图标文件：\(iconPath)\n".utf8))
    exit(1)
}

let applied = NSWorkspace.shared.setIcon(icon, forFile: targetPath, options: [])
if !applied {
    FileHandle.standardError.write(Data("设置自定义图标失败：\(targetPath)\n".utf8))
    exit(1)
}
