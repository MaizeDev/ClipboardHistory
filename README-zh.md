# ClipboardHistory

[English](README.md) | **简体中文**

一个轻量、开源、只在本机保存数据的 macOS 剪贴板历史工具。

> 当前最低支持 macOS 15.6。应用不会上传剪贴板内容，也不需要“辅助功能”权限。

## 安装

1. 打开项目的 [Releases 页面](../../releases/latest)。
2. 下载最新的 `ClipboardHistory-v*.dmg`。
3. 打开 DMG，把 `ClipboardHistory` 拖到“应用程序”。
4. 第一次启动后，应用图标会出现在菜单栏。

本开源版本使用 ad-hoc 签名，未经过 Apple 公证。macOS 可能会阻止从互联网下载的 App。如果遇到这种情况，请先核对 Release 页面公布的 DMG SHA-256；确认这是你信任的官方构建后，可按[安装说明](docs/INSTALL-GUIDE.txt)在“隐私与安全性”中单独批准此 App，无需关闭 Gatekeeper。不要对来源不可信的文件这样操作。

## 使用

- 正常复制文字、带格式文字、图片或文件，内容会自动进入本机历史。
- 按 `⇧⌘C` 打开或关闭历史浮窗；菜单栏菜单里也可以暂停记录。
- 输入关键词可搜索内容、文件名或来源应用；长列表的搜索不会阻塞界面。
- 单击记录展开预览，双击复制并关闭。搜索栏右侧可临时切换预览。右键记录可以复制、固定、收藏或删除；拖出记录时缩略图跟随指针。
- 选择 **App** 浏览来源图标、名称和记录数。搜索应用并点击图标（或按 Enter）查看该应用的记录；用返回按钮或 Esc 回到网格。
- **偏好设置 → 历史面板**：默认自动展开预览，也可选择始终显示或隐藏。可切回横排应用图标，关闭玻璃材质或呼出动画。外观跟随系统；macOS 26 起使用原生液态玻璃。刘海屏从顶部展开，其他屏幕淡入，尊重系统辅助功能设置。
- 列表、App 网格和文字/文件预览默认使用无底轨的细滚动滑块，停止滚动后淡出；移到右侧边缘可显示并拖动。在“偏好设置 → 历史面板”开启“使用系统滚动条”可跟随 macOS 的滚动条设置。
- **偏好设置 → 文件与截图**：图片有路径时支持悬停查看完整路径、复制路径、在访达中显示。若截图工具只写入图像，请手动选择它的保存目录（例如桌面），仅在新图内容与近期文件唯一匹配时关联。目录匹配默认关闭，来源推断不保证准确，不能追溯旧截图。
- 图片记录保存了图像本身。原件移动或删除后仍能从历史重新复制或拖出。普通文件默认只记路径，可主动开启小文件副本（每次前 32 项、合计最多 5 MiB，仅本地普通文件，明文保存）。已失效且无副本的项目无法恢复，多文件复制会跳过不可用项，全部不可用时保留当前剪贴板。
- 删除记录后 5 秒内可以通过浮窗底部的“撤销”或 `⌘Z` 恢复。
- 可以在偏好设置里设置最多保留条数、自动删除天数，以及清空历史时是否同时删除数据库备份。
- 特别大的截图会自动压缩后保存，不会因为超过大小上限就直接丢掉。

| 按键 | 功能 |
| --- | --- |
| `↑` / `↓` | 移动选中卡片 |
| `Enter` | 复制选中内容并关闭浮窗 |
| `Option + Enter` | 临时使用另一种文字复制方式 |
| `⌘1`～`⌘9` | 选择前 9 条记录 |
| `Delete` / `Backspace` | 删除选中记录 |
| `⌘P` | 固定或取消固定 |
| `⇧⌘F` | 收藏或取消收藏 |
| `⌘Z` | 撤销删除 |
| `Esc` | 依次清空搜索、返回 App 网格（如适用）、关闭浮窗 |

在菜单栏图标上点击并选择“偏好设置”，可以查看全部快捷键，修改呼出浮窗、固定、收藏和另一种复制方式的快捷键，也可以调整默认复制方式、历史数量、自动删除天数、登录启动以及隐私规则。

## 隐私

- 所有历史数据使用 SwiftData 保存在本机。
- 不包含账户、云同步、统计 SDK 或网络上传功能。
- 自动跳过被来源应用标记为机密、临时或自动生成的剪贴板内容；Apple“密码”等常见密码管理器的内容默认不记录。
- 可以在偏好设置中清空全部记录（可选择同时删除数据库备份），或忽略指定应用。
- 收藏和固定内容不会被自动清理；清空全部历史或手动删除仍会移除它们。
- 数据库升级或修复时会在本机保留最近 5 份备份，备份中可能包含旧历史内容，只保存在这台 Mac 上。

完整说明见 [PRIVACY.md](PRIVACY.md)。

## 从源码构建

需要 macOS、Xcode 26 或更高版本。

1. 使用 Xcode 打开 `ClipboardHistory.xcodeproj`。
2. 等待 Swift Package Manager 取得 `KeyboardShortcuts` 3.0.1。
3. 选择 `ClipboardHistory` scheme 和 `My Mac`。
4. 点击运行。

命令行编译：

```bash
xcodebuild \
  -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

运行轻量逻辑测试（不依赖 Xcode 测试 target，覆盖文件路径存储、搜索、历史和撤销恢复）：

```bash
./scripts/run_logic_tests.sh
```

## 打包 DMG

DMG 打包由单独安装的 `dmgkit` 负责，详见 dmgkit 项目的 README。设置发布版本号、构建 Release 版 App，再打包：

```bash
VERSION=1.2.1
xcodebuild -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath build/ReleaseDerivedData \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION=5 \
  build
make-dmg build/ReleaseDerivedData/Build/Products/Release/ClipboardHistory.app -v "$VERSION" -o dist
```

`make-dmg` 根据参数和 Info.plist 读取名称/版本，生成 DMG 并校验磁盘映像。该打包步骤不会对 App 签名或公证。临时签名构建仅适合本机测试；公开正式版应使用 Developer ID 签名并完成 Apple 公证。详见 [docs/RELEASING.md](docs/RELEASING.md) 和 dmgkit 项目中的 README。

## 开源许可

本项目使用 [MIT License](LICENSE)。第三方依赖 `KeyboardShortcuts` 同样使用 MIT License。
