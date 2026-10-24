# 发布 ClipboardHistory

正式发布顺序是：完成人工验收、生成 Release 构建、Developer ID 签名、Apple 公证、创建 DMG、上传 GitHub Release。

## 准备条件

- Xcode 26 或更高版本（需要 `xcrun swift`、`xcrun SetFile`）
- Python 3.9 或更高版本（用于写入 Finder 的 `.DS_Store`；所需第三方库已随仓库分发，无需安装）
  - 脚本优先使用 PATH 中的 `python3`，找不到时回退到 `/opt/homebrew/bin/python3`、`/usr/local/bin/python3`、`/usr/bin/python3`（macOS 27 自带 3.9.6 实测可用）
  - 需要指定解释器时设置 `PYTHON_BIN=/path/to/python3`
- Apple Developer Program 账号（仅正式发布需要）
- 钥匙串中存在 `Developer ID Application` 证书（仅正式发布需要）
- GitHub CLI 已登录目标账号（仅上传 Release 需要）

检查证书：

```bash
security find-identity -p codesigning -v
```

## DMG 打包流程

打包脚本 `scripts/package_dmg.sh` 完全脚本化，不依赖 Finder、AppleScript、截图或任何自动化（TCC）权限：

1. 校验参数、环境变量组合、布局配置版本与 Python 环境；
2. 构建（或 `SKIP_BUILD=1` 复用）Release 应用，并**断言 App Info.plist 版本与命令行 / 工程一致**；
3. 准备 staging：`ClipboardHistory.app`、`Applications` 软链、卷内 `安装说明.txt`、HiDPI 背景图；
4. `diskutil image create blank --size <N>m --volumeName ClipboardHistory --fs APFS` 创建可写 APFS 磁盘镜像（macOS 27 上 `hdiutil create` 已废弃且不可用）；
5. `diskutil image attach --nobrowse` 挂载到临时目录。`--nobrowse` 可避免 Finder 抢先打开卷并缓存一份默认视图；
6. 把 staging 内容拷进卷内，设置卷图标 `.VolumeIcon.icns` + `SetFile -a C`、安装说明文件图标；
7. `scripts/write_dmg_layout.py` 直接写入卷根 `.DS_Store`：窗口位置/尺寸、背景图片 alias、图标视图选项、三个图标坐标；
8. `diskutil eject`（回退 `hdiutil detach`）卸载，`hdiutil convert -format UDZO` 压缩成只读 DMG；
9. 提交 Apple 公证（可选）、`hdiutil verify` 校验，用 `scripts/set_file_icon.swift` 给最终 `.dmg` 设置 App 图标；
10. 全部步骤成功后才把临时 DMG 原子移动到 `dist/`，失败不会破坏上一次的产物。

### 版本一致性

DMG 文件名、安装说明、App `Info.plist` 必须使用同一个版本，否则会产生“文件名 1.2.0、App 1.3.0”的发布事故。脚本在三个位置强制断言：

- 打包前：Xcode 工程内所有 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` 取值必须唯一；命令行版本号（若提供）必须等于工程 `MARKETING_VERSION` 且符合 `^[0-9]+(\.[0-9]+)*$`；
- 构建后（**`SKIP_BUILD=1` 复用旧构建的路径同样执行**）：读取 `ClipboardHistory.app/Contents/Info.plist` 的 `CFBundleShortVersionString` / `CFBundleVersion`，必须分别等于发布版本号和工程 `CURRENT_PROJECT_VERSION`，否则立即失败；
- 拷入卷内后：对 DMG 卷内的 App 再断言一次。

`xcodebuild` 会同时传入 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`。版本不一致时脚本的报错会列出“期望 / 实际”，并提示不要复用旧构建。

### 关键约定

- **布局唯一配置源是 `scripts/dmg_layout.conf`**。背景图逻辑尺寸＝Finder 窗口内容区尺寸（默认 700×504），窗口外框高度＝内容区高度＋标题栏高度（默认 504＋32＝536）；图标坐标、卷名、安装说明文件名也都在该文件中。改布局只改这一个文件。配置文件使用 LF 换行、`KEY=VALUE` 格式，值可以带成对引号（脚本会去掉）。
- 背景图由 `scripts/make_dmg_background.swift <输出目录>` 生成：`background.png`（1x 预览）、`background@2x.png`（2x 预览）、`background.tiff`（Finder 实际使用的 HiDPI 多分辨率 TIFF）。卷内只放 `.background/background.tiff`。
- `.DS_Store` 必须在 Finder 首次打开该卷之前写好；构建期间挂载时使用 `--nobrowse`。**打包完成后、`verify_dmg.sh` 验证之前不要用 Finder 手动打开待验证的 DMG**，让验证过程完成唯一一次 Finder 打开，避免安装窗口状态被提前读入/缓存。只读挂载（`--readOnly --nobrowse`）回读检查不会改写 DMG 内容。
- 窗口位置在构建时按当前屏幕的可见区域（`NSScreen.visibleFrame`，即避让菜单栏与 Dock）居中计算，并 clamp 到可见区域内（避免小屏下窗口出屏），写入 `.DS_Store` 的 `WindowBounds`。**窗口位置取决于打包机器的屏幕**；安装窗口内容区尺寸（700×504）与图标布局固定，不受影响。无屏幕信息时回退 `x=200, storedY=200` 并打印警告。
- 卷内的 `安装说明.txt` 使用系统 `GenericDocumentIcon.icns` 固定图标，避免不同电脑上显示成第三方文本编辑器的图标。
- 卷图标（`.VolumeIcon.icns` + `SetFile -a C`）、安装说明图标、最终 DMG 文件图标任一设置失败都会让脚本报错退出，不再静默产出无图标产物。无 GUI 会话、无法写 FinderInfo/ResourceFork 时可设置 `DMG_SKIP_FILE_ICON=1` 显式跳过“最终 DMG 文件图标”（卷内图标不受影响）。
- 最终 DMG 文件图标以扩展属性（`com.apple.FinderInfo` + `com.apple.ResourceFork`）保存，经某些上传/下载通道可能丢失；卷内的 `.VolumeIcon.icns` 不受影响。
- 安装说明中的“已经过 Apple 公证”只在设置 `NOTARY_PROFILE`（脚本确实会提交公证并 staple）时出现；仅设置 `DEVELOPER_ID_APPLICATION` 时写“Developer ID 签名（未公证）”；都没有时写本地临时签名提示。
- 第三方 Python 库 `ds_store` / `mac_alias` 已 vendored 在 `scripts/vendor/`（MIT，来源与版本见 `scripts/vendor/README.md`），运行打包脚本不需要 pip、虚拟环境或联网。

## 创建测试 DMG

没有 Developer ID 时，可以先创建临时签名版本供项目所有者验证：

```bash
./scripts/package_dmg.sh 1.2.0
```

也支持显式 `--version` 写法（位置参数仍保留兼容）：

```bash
./scripts/package_dmg.sh --version 1.2.0
```

输出位于 `dist/ClipboardHistory-v1.2.0.dmg`。这个文件不应标记为已公证正式版。

脚本默认（未设置 `SKIP_BUILD`）会重新执行 `xcodebuild`。只想复用已有 Release 构建、反复调整安装界面时使用：

```bash
SKIP_BUILD=1 ./scripts/package_dmg.sh 1.2.0
```

> 注意：`SKIP_BUILD=1` 只是跳过编译，不再跳过版本校验。若 `build/ReleaseDerivedData` 里是旧版本构建，脚本会直接失败并提示重新完整构建。

## 创建签名并公证的 DMG

先在钥匙串保存一次公证凭据：

```bash
xcrun notarytool store-credentials ClipboardHistory-notary
```

然后执行：

```bash
DEVELOPER_ID_APPLICATION='Developer ID Application: 你的开发者名称 (TEAMID)' \
NOTARY_PROFILE='ClipboardHistory-notary' \
./scripts/package_dmg.sh 1.2.0
```

脚本会签名应用、创建 DMG、提交 Apple 公证、附加票据并校验。未提供 `DEVELOPER_ID_APPLICATION` 时脚本会使用本地临时签名（ad-hoc），仅适合测试。`NOTARY_PROFILE` 必须同时提供 `DEVELOPER_ID_APPLICATION`，否则脚本在构建开始前就会失败。

## 验证 DMG

构建完成后至少做一次完整验证：

```bash
./scripts/verify_dmg.sh dist/ClipboardHistory-v1.2.0.dmg
```

该脚本会：

1. `hdiutil verify` 校验和；只读挂载 DMG（若该 DMG 已挂载，会先卸载再全新挂载，保证校验的是磁盘上的文件）；
2. 校验卷内文件、`Applications -> /Applications`、App 的 `codesign` 签名、App 版本（与文件名/工程/安装说明一致）；
3. 回读 `.DS_Store` 校验窗口尺寸、背景 alias（卷名、路径、CNID）、图标坐标与视图选项；
4. 校验背景图是 700×504 pt 的 HiDPI 多分辨率 TIFF；
5. 校验卷图标、安装说明图标、最终 `.dmg` 文件图标都取自 App 图标；
6. 在 Finder 中打开安装窗口，用 Accessibility API（AX）校验内容区尺寸、标题栏高度、窗口居中、无滚动条、三个图标中心坐标。

如果打包时使用了 `DMG_SKIP_FILE_ICON=1`（无 GUI 会话），验证时加 `--allow-missing-file-icon`，否则脚本会因最终 `.dmg` 文件缺少自定义图标而报错。

运行验证的进程需要**辅助功能（Accessibility）权限**，否则 AX 读取会失败：

- 系统设置 → 隐私与安全性 → 辅助功能，把运行脚本的终端（Terminal / iTerm / IDE）加入允许列表；
- Finder 必须在当前登录的图形会话中运行（`verify_dmg.sh` 会操作真实 Finder 窗口）；
- 验证会短暂打开 Finder 窗口，脚本结束前会关闭，无需手动干预。

如果只需要命令行回读 `.DS_Store`（不使用 Finder，可安全重复执行）：

```bash
MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/ClipboardHistory-dmg.XXXXXX")"
diskutil image attach --readOnly --nobrowse --mountPoint "$MOUNT" \
    dist/ClipboardHistory-v1.2.0.dmg >/dev/null

PYTHONDONTWRITEBYTECODE=1 python3 - "$MOUNT" <<'PY'
import os
import sys

sys.path.insert(0, os.path.join(os.getcwd(), "scripts", "vendor"))
from ds_store import DSStore
from mac_alias import Alias

mount = sys.argv[1]
with DSStore.open(os.path.join(mount, ".DS_Store"), "r") as store:
    print("WindowBounds =", store["."]["bwsp"]["WindowBounds"])
    alias = Alias.from_bytes(store["."]["icvp"]["backgroundImageAlias"])
    print("background alias ->", alias.volume.name, alias.target.posix_path)
    for name in ("ClipboardHistory.app", "Applications", "安装说明.txt"):
        print(name, "Iloc =", store[name]["Iloc"])
PY

hdiutil detach "$MOUNT" >/dev/null
```

也可以校验版本：

```bash
MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/ClipboardHistory-version.XXXXXX")"
diskutil image attach --readOnly --nobrowse --mountPoint "$MOUNT" \
    dist/ClipboardHistory-v1.2.0.dmg >/dev/null
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$MOUNT/ClipboardHistory.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
    "$MOUNT/ClipboardHistory.app/Contents/Info.plist"
hdiutil detach "$MOUNT" >/dev/null
```

## 环境变量

| 变量 | 作用 |
| --- | --- |
| `SKIP_BUILD=1` | 复用 `build/ReleaseDerivedData` 中已有的 Release 构建，不重新编译（仍会断言 App 版本与工程一致） |
| `DEVELOPER_ID_APPLICATION` | 用指定 Developer ID 签名应用 |
| `NOTARY_PROFILE` | `notarytool` 凭据名称，设置后自动提交公证并附加票据（必须同时提供 `DEVELOPER_ID_APPLICATION`） |
| `PYTHON_BIN` | 指定 Python 解释器（要求 3.9+；默认自动从 PATH / 常见路径查找） |
| `DMG_IMAGE_SIZE_MB` | 覆盖临时可写镜像大小（默认按 staging 体积自动估算，最小 80 MB） |
| `DMG_SKIP_FILE_ICON=1` | 跳过最终 `.dmg` 文件的自定义图标（无 GUI 会话时用；卷内图标与安装说明图标仍会设置） |

## 常见失败与排查

- **`App 版本与工程/发布版本不一致，拒绝打包`**：`SKIP_BUILD=1` 复用了旧构建，或不带 `SKIP_BUILD` 时增量构建没刷新 `Info.plist`。去掉 `SKIP_BUILD` 重新完整构建；仍失败时执行 `rm -rf build/ReleaseDerivedData` 后重试。
- **`SetFile -a C ... 失败`**：确认 `xcrun --find SetFile` 有输出、`xcode-select -p` 指向完整 Xcode。
- **最终 DMG 文件图标失败**：该步骤依赖 AppKit / NSWorkspace，无 GUI 会话时设置 `DMG_SKIP_FILE_ICON=1`。
- **`无法卸载临时卷`**：脚本会保留工作目录供排查，按提示执行 `mount | grep <挂载点>`、`diskutil eject <挂载点>` 后再重跑。
- **Python 相关报错**：脚本会列出检测到的候选解释器版本，用 `PYTHON_BIN` 指定 3.9+ 解释器即可。

## 发布到 GitHub

确认人工验收完成并检查工作区内容，然后创建对应版本的 tag 和 Release，把 `dist/ClipboardHistory-v版本号.dmg` 作为附件上传。

回退方式：如果发布后发现严重问题，将 GitHub Release 标为草稿或删除附件，并恢复到上一个可用 tag；不要用同一个 tag 静默替换不同代码。
