# 发布 ClipboardHistory

## 当前打包方式

本项目使用外部工具 **dmgkit** 制作安装镜像。旧的 `scripts/` 打包、背景绘制、布局写入和验证工具已删除；本文不再依赖这些脚本或它们的环境变量。

本机 dmgkit 目录：`/Users/wheat/Desktop/Github 项目/dmgkit`。已安装的 `~/.local/bin/make-dmg` 是指向该目录中 `make-dmg` 的符号链接。

发布顺序：人工验收 → Release 构建 → 签名 App → dmgkit 制作 DMG → 按需公证 → 验证安装 → 上传 GitHub Release。dmgkit 接收已经构建好的 `.app`，不会替项目执行编译、代码签名、公证或上传。

## 准备条件

- 完整 Xcode 和可用的 `xcodebuild` 命令。
- 可运行的 `make-dmg` 与 Python 3。本机 dmgkit 已包含 `lib/vendor/dmgbuild`，正常打包无需重新下载依赖；其他机器需按 dmgkit 的 README 完成安装。
- Developer ID 分发需要相应证书及公证凭据；当前开源构建使用 ad-hoc 签名，不声明已通过 Apple 公证。
- 上传 Release 时需要对应 GitHub 仓库的发布权限。

在仓库根目录检查：

```bash
xcodebuild -version
command -v make-dmg
make-dmg --help
```

若当前终端的 PATH 中没有 `make-dmg`，可以在下文调用时改用完整路径：

```bash
"/Users/wheat/Desktop/Github 项目/dmgkit/make-dmg" --help
```

## 构建与版本核对

先在 Xcode 的 **ClipboardHistory App target** 中更新 Release 的 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`。测试 target 有自己的版本号，不要求所有 target 的版本相同。

以下命令在仓库根目录、同一个 Bash 或 zsh 会话中执行。`VERSION` 和 `BUILD_NUMBER` 必须与本次准备发布的 App target 一致；下面是当前的 1.2.0 / 4 示例。

```bash
VERSION='1.2.0'
BUILD_NUMBER='4'
APP="$PWD/build/ReleaseDerivedData/Build/Products/Release/ClipboardHistory.app"

xcodebuild -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory \
  -configuration Release \
  -derivedDataPath build/ReleaseDerivedData \
  CODE_SIGNING_ALLOWED=NO \
  clean build
```

仅在构建成功后继续。核对实际 App 的版本和构建号，两个检查均应成功：

```bash
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" = "$BUILD_NUMBER"
file "$APP/Contents/MacOS/ClipboardHistory"
```

检查失败就停止发布，修正版本并重新构建。`make-dmg -v` 只指定镜像文件名和卷名中的版本，不修改或核对 App 内的版本。dmgkit 不检查架构，发布说明应与 `file` 输出一致，不要把单架构构建写成 Universal。

## 签名 App

当前开源版本使用本地 ad-hoc 签名：

```bash
codesign --force --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv --verbose=4 "$APP"
```

如果本次改为 Developer ID 分发，用下面的签名命令替代 ad-hoc 签名，并在打包后完成公证：

```bash
security find-identity -p codesigning -v
DEVELOPER_ID_APPLICATION='Developer ID Application: 你的开发者名称 (TEAMID)'
codesign --force --options runtime --timestamp \
  --sign "$DEVELOPER_ID_APPLICATION" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
```

以上针对当前 App 结构；将来增加嵌套 framework、helper 或扩展时，需要先分别签名嵌套代码。

## 用 dmgkit 创建 DMG

必须显式传入项目的安装说明：

```bash
make-dmg "$APP" \
  -v "$VERSION" \
  -o "$PWD/dist" \
  --guide "$PWD/docs/INSTALL-GUIDE.txt"

DMG="$PWD/dist/ClipboardHistory-$VERSION.dmg"
```

输出名称是 `ClipboardHistory-1.2.0.dmg`，版本前没有旧流程中的 `v`。dmgkit 默认输出到 `~/Downloads`，这里通过 `-o` 固定输出到项目 `dist/`。同名产物会被删除后重新生成；需要保留的包应先另行备份。

`docs/INSTALL-GUIDE.txt` 中的 `{{APP}}` 会替换为 `ClipboardHistory`，卷内名称为 `安装说明 Install Guide.txt`。dmgkit 默认模板包含其他应用的激活内容，因此此项目始终使用 `--guide`。项目安装说明目前描述 ad-hoc、未公证版本；若改为 Developer ID 或公证发布，先同步修改说明再打包。

当前 dmgkit 配置创建 HFS+ / UDZO 镜像，内容包括 App、`Applications -> /Applications` 软链和安装说明。布局由外部 dmgkit 的 `lib/settings.py` 管理，背景使用其 `lib/assets/background.tiff`。需要调整样式时参考 dmgkit 的 README；`-s` 参数修改的是背景署名文字，不是代码签名。

dmgkit 完成后会执行 `hdiutil verify` 并打印大小、SHA-256。它不会运行旧版的 Finder 窗口、图标坐标或版本一致性自动验证。

## 可选：Developer ID 公证

仅对已经使用 Developer ID 签名的发布包执行。先保存一次钥匙串凭据：

```bash
xcrun notarytool store-credentials ClipboardHistory-notary
```

打包成功后提交，确认结果为 `Accepted` 再附加票据：

```bash
xcrun notarytool submit "$DMG" \
  --keychain-profile ClipboardHistory-notary --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
```

公证失败时停止发布并检查提交日志。dmgkit 不会读取旧脚本的 `NOTARY_PROFILE` 或 `DEVELOPER_ID_APPLICATION` 环境变量，也不会自动执行上述步骤。

## 验证与人工验收

对最终产物重新核验；若做过公证，以附加票据后的文件重新计算 SHA-256：

```bash
hdiutil verify "$DMG"
shasum -a 256 "$DMG"
hdiutil attach -readonly -nobrowse "$DMG"
```

记录挂载命令输出的实际挂载点。在该卷中检查：

- App、Applications 软链和 `安装说明 Install Guide.txt` 都存在，说明内容来自本项目，没有激活序列号文字。
- 对卷内 App 再执行 `codesign --verify --deep --strict --verbose=2`。
- 用 `PlistBuddy` 回读卷内 App 的 `CFBundleShortVersionString` / `CFBundleVersion`，与本次 `VERSION` / `BUILD_NUMBER` 一致。
- 在 Finder 中打开该卷，检查背景、图标和安装说明是否完整可见，再把 App 拖入 Applications 测试安装和启动。
- 按 `docs/MANUAL_TEST_CHECKLIST.md` 完成人工回归，覆盖权限、菜单栏、快捷键、复制粘贴、文件拖放和设置。

检查完用 `hdiutil detach "实际挂载点"` 卸载。`hdiutil verify` 成功只说明镜像完整性，不代表签名、公证、窗口布局或真实安装测试通过。当前人工测试清单与 README 中仍有已删除的 `scripts/run_logic_tests.sh` 引用，该命令已不可用；标准 Xcode 测试入口是：

```bash
xcodebuild -project ClipboardHistory.xcodeproj \
  -scheme ClipboardHistory -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath build/TestDerivedData test
```

## 发布到 GitHub

确认本次源码已提交、推送，人工安装和回归通过后，再创建对应版本 tag 和 GitHub Release。上传最终的 `dist/ClipboardHistory-版本号.dmg`，在 Release 页面记录该文件的 SHA-256、支持架构，以及实际使用的签名和公证状态。

若发布后发现严重问题，将 GitHub Release 标为草稿或移除问题附件，并回退到上一个可用版本；不要在同一个 tag 下静默替换不同代码。
