#!/bin/zsh

# 构建 ClipboardHistory 的 DMG 安装包。
#
# 设计目标：
#   * 完全不依赖 GUI 权限：不用 AppleScript 驱动 Finder，也不依赖 macOS 27 已废弃的
#     `hdiutil create`。所有步骤都能在无窗口会话的构建机上跑完。
#   * 版本一致：构建（或复用）Release 产物后，强制断言 App Info.plist 的版本与
#     命令行 / Xcode 工程一致，避免把旧构建打进新版本 DMG。
#   * 原子输出：先在临时目录完成 convert / 公证 / 校验 / 图标，全部成功后才移动到
#     dist/，失败不会破坏上一次的产物。
#
# 打包流程：
#   1. 校验参数、环境变量、布局配置与 Python；
#   2. 构建（或 SKIP_BUILD=1 复用）Release 应用，并断言版本一致；
#   3. 准备 staging（App、Applications 软链、安装说明、HiDPI 背景图）；
#   4. `diskutil image create blank` 创建可写 APFS 镜像；
#   5. `diskutil image attach --nobrowse` 挂载（避免 Finder 抢先缓存默认视图）；
#   6. 内容拷入卷内，设置卷图标、安装说明图标；
#   7. `write_dmg_layout.py` 直接写入 .DS_Store（窗口位置、尺寸、背景 alias、图标坐标）；
#   8. 卸载临时卷，`hdiutil convert` 压缩为只读 UDZO（先写临时文件）；
#   9. 公证（可选）、`hdiutil verify`、设置 DMG 文件图标，最后原子移动到 dist/。
#
# 布局参数统一来自 scripts/dmg_layout.conf（唯一配置源）。
#
# 用法：
#   ./scripts/package_dmg.sh [版本号]
#   ./scripts/package_dmg.sh --version 1.2.0
#
# 环境变量：
#   SKIP_BUILD=1               复用 build/ReleaseDerivedData 中已有的 Release 构建
#                              （仍会断言 App 版本与工程一致）
#   DEVELOPER_ID_APPLICATION   用指定 Developer ID 签名（为空时做本地临时签名）
#   NOTARY_PROFILE             notarytool 凭据名称；设置后自动提交公证并附加票据
#                              （必须同时提供 DEVELOPER_ID_APPLICATION）
#   PYTHON_BIN                 指定 Python 解释器（要求 3.9+）
#   DMG_IMAGE_SIZE_MB          覆盖临时可写镜像大小（默认按 staging 体积估算）
#   DMG_SKIP_FILE_ICON=1       跳过“最终 .dmg 文件自定义图标”（无 GUI 会话 / 无
#                              Finder 服务时使用；卷内图标与安装说明图标仍会设置）

set -euo pipefail

script_directory="$(cd "$(dirname "$0")" && pwd)"
project_directory="$(cd "$script_directory/.." && pwd)"
configuration_path="$script_directory/dmg_layout.conf"
project_file="$project_directory/ClipboardHistory.xcodeproj/project.pbxproj"

usage() {
    print "用法：package_dmg.sh [版本号 | --version 版本号]"
    print ""
    print "环境变量："
    print "  SKIP_BUILD=1              复用已有 Release 构建（仍会校验 App 版本）"
    print "  DEVELOPER_ID_APPLICATION  Developer ID Application 签名身份"
    print "  NOTARY_PROFILE            notarytool 凭据名称（提交公证，需同时提供签名身份）"
    print "  PYTHON_BIN                指定 Python 解释器（3.9+）"
    print "  DMG_IMAGE_SIZE_MB         覆盖临时可写镜像大小（MB）"
    print "  DMG_SKIP_FILE_ICON=1      跳过最终 DMG 文件的自定义图标"
}

fail() {
    print "错误：$*" >&2
    exit 1
}

# ---------------------------------------------------------------------------
# 1. 命令行参数：位置版本号（兼容旧用法）+ --version 显式写法，重复/多余参数报错。
# ---------------------------------------------------------------------------

release_version=""
version_from_cli=false
positional_arguments=()

while (( $# > 0 )); do
    case "$1" in
        --version)
            if (( $# < 2 )); then
                fail "--version 需要一个版本号。"
            fi
            if [[ "$version_from_cli" == true ]]; then
                fail "版本号只能指定一次（--version 重复或与位置参数混用）。"
            fi
            release_version="$2"
            version_from_cli=true
            shift 2
            ;;
        --version=*)
            if [[ "$version_from_cli" == true ]]; then
                fail "版本号只能指定一次（--version 重复或与位置参数混用）。"
            fi
            release_version="${1#--version=}"
            version_from_cli=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            while (( $# > 0 )); do
                positional_arguments+=("$1")
                shift
            done
            ;;
        --*)
            print "错误：未知参数：$1" >&2
            usage >&2
            exit 1
            ;;
        *)
            positional_arguments+=("$1")
            shift
            ;;
    esac
done

if (( ${#positional_arguments[@]} > 1 )); then
    fail "只接受一个版本号，收到多余参数：${positional_arguments[2,-1]}"
fi
if (( ${#positional_arguments[@]} == 1 )); then
    if [[ "$version_from_cli" == true ]]; then
        fail "版本号只能指定一次（--version 与位置参数同时出现）。"
    fi
    release_version="${positional_arguments[1]}"
fi

# ---------------------------------------------------------------------------
# 2. 从 Xcode 工程读取 MARKETING_VERSION / CURRENT_PROJECT_VERSION。
#    要求工程内所有配置取值一致，避免 Debug/Release 不同导致取错。
# ---------------------------------------------------------------------------

# 读取某个工程设置；若不存在或存在多个不一致取值则报错（输出到 stderr）。
read_single_project_setting() {
    local setting_name="$1"
    local values
    values="$(grep -E "^[[:space:]]*${setting_name}[[:space:]]*=" "$project_file" \
        | sed -E "s/.*${setting_name}[[:space:]]*=[[:space:]]*([^;]*);.*/\1/" \
        | tr -d '"' | sed -E 's/[[:space:]]+//g' | grep -v '^$' | sort -u || true)"
    if [[ -z "$values" ]]; then
        print "错误：在 Xcode 工程中找不到 ${setting_name}：$project_file" >&2
        return 1
    fi
    local value_count
    value_count="$(print -r -- "$values" | wc -l | tr -d ' ')"
    if (( value_count > 1 )); then
        print "错误：Xcode 工程中的 ${setting_name} 存在多个不一致取值：" >&2
        print -r -- "$values" | sed 's/^/      /' >&2
        return 1
    fi
    print -r -- "$values"
}

if [[ ! -f "$project_file" ]]; then
    fail "找不到 Xcode 工程文件：$project_file"
fi

project_marketing_version="$(read_single_project_setting MARKETING_VERSION)"
project_current_version="$(read_single_project_setting CURRENT_PROJECT_VERSION)"

if [[ ! "$project_marketing_version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    fail "工程 MARKETING_VERSION 格式非法：「$project_marketing_version」（应形如 1.2.0）。"
fi
if [[ "$project_current_version" != <-> ]]; then
    fail "工程 CURRENT_PROJECT_VERSION 必须是整数，实际为「$project_current_version」。"
fi

if [[ -z "$release_version" ]]; then
    release_version="$project_marketing_version"
fi
if [[ ! "$release_version" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    fail "版本号格式非法：「$release_version」（应形如 1.2.0，只允许数字和点）。"
fi
if [[ "$release_version" != "$project_marketing_version" ]]; then
    fail "版本号与工程不一致：命令行「$release_version」vs 工程 MARKETING_VERSION「$project_marketing_version」。
      请先更新 ClipboardHistory.xcodeproj 的 MARKETING_VERSION 后再打包，避免 DMG 文件名与 App 版本不符。"
fi

# ---------------------------------------------------------------------------
# 3. 环境变量组合：公证必须搭配 Developer ID 签名，且必须在构建前失败。
# ---------------------------------------------------------------------------

is_development_signed=false
is_notarized=false
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
    is_development_signed=true
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    is_notarized=true
    if [[ -z "${DEVELOPER_ID_APPLICATION:-}" ]]; then
        fail "NOTARY_PROFILE 需要同时提供 DEVELOPER_ID_APPLICATION（Apple 公证必须使用 Developer ID 签名）。"
    fi
fi

if [[ "$is_notarized" == true ]]; then
    signing_mode="Developer ID 签名 + Apple 公证"
elif [[ "$is_development_signed" == true ]]; then
    signing_mode="Developer ID 签名（未公证）"
else
    signing_mode="本地临时签名（ad-hoc，仅测试用）"
fi

# ---------------------------------------------------------------------------
# 4. 读取布局配置（dmg_layout.conf 是唯一配置源；只解析 KEY=VALUE，不 source，
#    因为文案值里可能带空格）。
# ---------------------------------------------------------------------------

if [[ ! -f "$configuration_path" ]]; then
    fail "找不到布局配置文件：$configuration_path"
fi

typeset -A layout
line_number=0
while IFS='' read -r raw_line || [[ -n "${raw_line:-}" ]]; do
    line_number=$(( line_number + 1 ))
    line="${raw_line:-}"
    line="${line%$'\r'}"
    # 去掉行首空白后再判断空行 / 整行注释，允许缩进的注释。
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" ]] && continue
    [[ "$line" == \#* ]] && continue
    if [[ "$line" != *=* ]]; then
        fail "布局配置第 ${line_number} 行不是 KEY=VALUE：$line"
    fi
    key="${line%%=*}"
    value="${line#*=}"
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    # 去掉成对引号（与 write_dmg_layout.py 的解析规则保持一致）。
    case "$value" in
        \"*\") value="${value#\"}"; value="${value%\"}" ;;
        \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    if [[ -z "$key" ]]; then
        continue
    fi
    layout[$key]="$value"
done < "$configuration_path"

for required_key in \
    DMG_CONTENT_WIDTH DMG_CONTENT_HEIGHT DMG_TITLE_BAR_HEIGHT \
    DMG_ICON_SIZE DMG_TEXT_SIZE \
    DMG_APP_ICON_X DMG_APP_ICON_Y \
    DMG_APPLICATIONS_ICON_X DMG_APPLICATIONS_ICON_Y \
    DMG_NOTES_ICON_X DMG_NOTES_ICON_Y \
    DMG_NOTES_FILE_NAME DMG_VOLUME_NAME; do
    if [[ -z "${layout[$required_key]:-}" ]]; then
        fail "布局配置缺少 $required_key（$configuration_path）"
    fi
done

for numeric_key in \
    DMG_CONTENT_WIDTH DMG_CONTENT_HEIGHT DMG_TITLE_BAR_HEIGHT \
    DMG_ICON_SIZE DMG_TEXT_SIZE \
    DMG_APP_ICON_X DMG_APP_ICON_Y \
    DMG_APPLICATIONS_ICON_X DMG_APPLICATIONS_ICON_Y \
    DMG_NOTES_ICON_X DMG_NOTES_ICON_Y; do
    if [[ "${layout[$numeric_key]}" != <-> ]]; then
        fail "布局配置 $numeric_key 必须是非负整数，实际为「${layout[$numeric_key]}」。"
    fi
done

content_width="${layout[DMG_CONTENT_WIDTH]}"
content_height="${layout[DMG_CONTENT_HEIGHT]}"
title_bar_height="${layout[DMG_TITLE_BAR_HEIGHT]}"
volume_name="${layout[DMG_VOLUME_NAME]}"
notes_file_name="${layout[DMG_NOTES_FILE_NAME]}"
window_height=$(( content_height + title_bar_height ))

# ---------------------------------------------------------------------------
# 5. 选择 Python 3.9+：.DS_Store 由 scripts/write_dmg_layout.py 写入。
#    实测 macOS 27 自带的 /usr/bin/python3 3.9.6 可以完整写入并回读 .DS_Store。
# ---------------------------------------------------------------------------

python_version_supported() {
    # 3.9+ 即可；vendor 里的 ds_store / mac_alias 均兼容 3.9。
    "$1" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null
}

python_bin=""
if [[ -n "${PYTHON_BIN:-}" ]]; then
    python_bin="$(command -v "$PYTHON_BIN" 2>/dev/null || true)"
    if [[ -z "$python_bin" ]]; then
        fail "PYTHON_BIN 指定的解释器不存在或不可执行：$PYTHON_BIN"
    fi
    if ! python_version_supported "$python_bin"; then
        fail "PYTHON_BIN=$PYTHON_BIN 版本为 $("$python_bin" --version 2>&1)，不满足 Python 3.9+。"
    fi
else
    for candidate in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
        candidate_path="$(command -v "$candidate" 2>/dev/null || true)"
        if [[ -z "$candidate_path" ]]; then
            continue
        fi
        if python_version_supported "$candidate_path"; then
            python_bin="$candidate_path"
            break
        fi
    done
fi
if [[ -z "$python_bin" ]]; then
    print "错误：未找到 Python 3.9 或更高版本（用于生成 .DS_Store）。" >&2
    for candidate in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
        if [[ -x "$candidate" ]]; then
            print "      检测到 $candidate：$("$candidate" --version 2>&1)" >&2
        fi
    done
    print "      可通过 PYTHON_BIN=/path/to/python3 指定解释器。" >&2
    exit 1
fi

# 启动前先验证 vendored 依赖能被该解释器加载（避免跑到一半才失败）。
if ! PYTHONDONTWRITEBYTECODE=1 "$python_bin" -c \
    'import sys; sys.path.insert(0, sys.argv[1]); import ds_store, mac_alias' \
    "$script_directory/vendor" > /dev/null 2>&1; then
    fail "Python 无法加载 scripts/vendor 中的 ds_store / mac_alias（解释器：$python_bin）。
      请确认 scripts/vendor 未被破坏，或设置 PYTHON_BIN 指向可用的 Python 3.9+。"
fi

# ---------------------------------------------------------------------------
# 6. 路径、临时工作目录与 cleanup。
# ---------------------------------------------------------------------------

build_directory="$project_directory/build"
derived_data_directory="$build_directory/ReleaseDerivedData"
distribution_directory="$project_directory/dist"
application_path="$derived_data_directory/Build/Products/Release/ClipboardHistory.app"
app_icon_path="$application_path/Contents/Resources/AppIcon.icns"
disk_image_name="ClipboardHistory-v${release_version}.dmg"
disk_image_path="$distribution_directory/$disk_image_name"

mkdir -p "$build_directory" "$distribution_directory"

working_directory="$(mktemp -d "$build_directory/dmg-work.XXXXXX")"
staging_directory="$working_directory/staging"
mounted_volume_path="$working_directory/mounted-volume"
background_output_directory="$working_directory/background"
writable_disk_image_path="$working_directory/ClipboardHistory-rw.dmg"
temporary_disk_image_path="$working_directory/$disk_image_name"

is_volume_attached=false
keep_working_directory=false

mkdir -p \
    "$staging_directory/.background" \
    "$mounted_volume_path" \
    "$background_output_directory"

# 优先用 macOS 27 推荐的 diskutil eject；仍保留 hdiutil detach 作为回退。
# 返回 0 表示“已经不再挂载”。
detach_mounted_volume() {
    if diskutil eject "$mounted_volume_path" > /dev/null 2>&1; then
        return 0
    fi
    if hdiutil detach "$mounted_volume_path" > /dev/null 2>&1; then
        return 0
    fi
    if ! mount | grep -qF " on $mounted_volume_path "; then
        # 没有挂载点，视为已清理（例如 attach 失败时只创建了设备）。
        return 0
    fi
    return 1
}

cleanup() {
    local exit_status=$?
    trap - EXIT INT TERM
    if [[ "$is_volume_attached" == true ]]; then
        if detach_mounted_volume; then
            is_volume_attached=false
        else
            keep_working_directory=true
            print "错误：无法卸载临时卷：$mounted_volume_path" >&2
            print "      为避免破坏镜像内容，已保留工作目录：$working_directory" >&2
            print "      排查：mount | grep 挂载点；diskutil list；手动 diskutil eject <挂载点>。" >&2
            exit_status=1
        fi
    fi
    if [[ "$keep_working_directory" != true && -n "$working_directory" && -d "$working_directory" ]]; then
        rm -rf "$working_directory"
    fi
    exit "$exit_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ---------------------------------------------------------------------------
# 7. 读取 App Info.plist 版本并断言（构建后、复用后都必须通过）。
# ---------------------------------------------------------------------------

read_application_version() {
    local app_path="$1"
    local key_name="$2"
    /usr/libexec/PlistBuddy -c "Print :${key_name}" "$app_path/Contents/Info.plist" 2>/dev/null || true
}

assert_application_version() {
    local app_path="$1"
    local location_description="$2"
    local info_plist="$app_path/Contents/Info.plist"
    if [[ ! -f "$info_plist" ]]; then
        fail "${location_description}：找不到 Info.plist：$info_plist"
    fi

    local built_short_version built_bundle_version
    built_short_version="$(read_application_version "$app_path" CFBundleShortVersionString)"
    built_bundle_version="$(read_application_version "$app_path" CFBundleVersion)"
    if [[ "$built_short_version" != "$release_version" || "$built_bundle_version" != "$project_current_version" ]]; then
        print "错误：${location_description} 的版本与工程/发布版本不一致，拒绝打包。" >&2
        print "      期望：CFBundleShortVersionString=${release_version}，CFBundleVersion=${project_current_version}" >&2
        print "      实际：CFBundleShortVersionString=${built_short_version:-<缺失>}，CFBundleVersion=${built_bundle_version:-<缺失>}" >&2
        print "      提示：SKIP_BUILD=1 可能复用了旧构建；请不设置 SKIP_BUILD 重新完整构建。" >&2
        exit 1
    fi
    print "  ✅ ${location_description}版本一致：${built_short_version} (${built_bundle_version})"
}

# ---------------------------------------------------------------------------
# 8. 构建（或复用）Release 应用。
# ---------------------------------------------------------------------------

print "==> 打包 ClipboardHistory v${release_version} (build ${project_current_version})"
print "    项目目录：$project_directory"
print "    布局配置：$configuration_path"
print "    签名模式：$signing_mode"
print "    Python：$python_bin"
print "    工程版本：MARKETING_VERSION=${project_marketing_version}，CURRENT_PROJECT_VERSION=${project_current_version}"

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
    print "==> 构建 Release 应用"
    xcodebuild \
        -quiet \
        -project "$project_directory/ClipboardHistory.xcodeproj" \
        -scheme ClipboardHistory \
        -configuration Release \
        -destination "platform=macOS" \
        -derivedDataPath "$derived_data_directory" \
        MARKETING_VERSION="$release_version" \
        CURRENT_PROJECT_VERSION="$project_current_version" \
        ARCHS="arm64 x86_64" \
        ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO \
        build
elif [[ -d "$application_path" ]]; then
    print "==> SKIP_BUILD=1，复用已有 Release 构建（随后会断言版本）"
else
    fail "SKIP_BUILD=1 但找不到已有 Release 构建：$application_path
      请去掉 SKIP_BUILD 重新完整构建。"
fi

if [[ ! -d "$application_path" ]]; then
    fail "构建后找不到 Release 应用：$application_path"
fi

print "==> 版本一致性断言（构建产物）"
assert_application_version "$application_path" "构建产物 App"

# ---------------------------------------------------------------------------
# 9. 准备 staging：App、签名、Applications 软链、安装说明、HiDPI 背景图。
# ---------------------------------------------------------------------------

print "==> 准备 staging 内容"
ditto "$application_path" "$staging_directory/ClipboardHistory.app"

if [[ "$is_development_signed" == true ]]; then
    codesign \
        --force \
        --deep \
        --options runtime \
        --timestamp \
        --sign "$DEVELOPER_ID_APPLICATION" \
        "$staging_directory/ClipboardHistory.app"
else
    codesign \
        --force \
        --deep \
        --options runtime \
        --sign - \
        "$staging_directory/ClipboardHistory.app"
    print "提示：未提供 Developer ID，已创建仅供测试的临时签名版本。"
fi

codesign --verify --deep --strict --verbose=2 \
    "$staging_directory/ClipboardHistory.app"

assert_application_version "$staging_directory/ClipboardHistory.app" "staging App"

ln -s /Applications "$staging_directory/Applications"

# 卷内的安装说明文件，内容随版本号、签名/公证状态自动更新。
# “已公证”只在设置 NOTARY_PROFILE（脚本确实会提交公证并 staple）时出现。
build_date="$(date '+%Y-%m-%d %H:%M')"
install_notes_path="$staging_directory/$notes_file_name"
{
    print "ClipboardHistory ${release_version} 安装说明"
    print "==========================================="
    print ""
    print "一、安装步骤"
    print "  1. 将窗口左侧的「ClipboardHistory.app」拖到右侧的「应用程序」文件夹。"
    print "  2. 打开「应用程序」，双击 ClipboardHistory 启动。"
    print "  3. 启动后应用会出现在屏幕右上角的菜单栏中，不会占用 Dock。"
    print ""
    print "二、首次打开被系统拦截时"
    if [[ "$is_notarized" == true ]]; then
        print "  本版本已使用 Developer ID 签名并经过 Apple 公证，正常情况下可直接打开。"
        print "  如果仍然被系统拦截，请打开「系统设置 → 隐私与安全性」，"
        print "  在页面底部点击「仍要打开」。"
    elif [[ "$is_development_signed" == true ]]; then
        print "  本版本已使用 Developer ID 签名（未公证）。如果系统提示"
        print "  “Apple 无法验证此 App 是否包含恶意软件”，请打开"
        print "  「系统设置 → 隐私与安全性」，在页面底部点击「仍要打开」。"
    else
        print "  本版本使用本地临时签名（未经过 Apple 公证）。如果系统提示"
        print "  “Apple 无法验证此 App 是否包含恶意软件”，请任选一种方式："
        print ""
        print "  · 在「应用程序」中按住 Control 键点按（或右键点按）ClipboardHistory，"
        print "    选择「打开」，再在弹窗中点击「打开」。"
        print ""
        print "  · 打开「终端」，执行："
        print "      xattr -dr com.apple.quarantine /Applications/ClipboardHistory.app"
    fi
    print ""
    print "三、系统要求"
    print "  · macOS 15.6 或更高版本。"
    print ""
    print "四、卸载与数据"
    print "  · 将「应用程序」中的 ClipboardHistory.app 拖到废纸篓即可卸载。"
    print "  · 剪贴板历史保存在 ~/Library/Application Support/ClipboardHistory/。"
    print "    如需彻底清除数据，请先退出应用，再删除该文件夹。"
    print ""
    print "版本：${release_version} (${project_current_version})"
    print "打包时间：${build_date}"
    print "项目主页：https://github.com/MaizeDev/ClipboardHistory"
} > "$install_notes_path"

# HiDPI 背景：生成 1x/2x 预览 PNG + 多分辨率 background.tiff。
# 卷内只放 Finder 真正使用的 background.tiff，预览 PNG 留在临时目录。
print "==> 生成安装窗口背景（HiDPI）"
xcrun swift \
    "$script_directory/make_dmg_background.swift" \
    "$background_output_directory" \
    "$configuration_path"
if [[ ! -f "$background_output_directory/background.tiff" ]]; then
    fail "背景图生成失败，缺少 background.tiff（输出目录：$background_output_directory）。"
fi
ditto "$background_output_directory/background.tiff" \
    "$staging_directory/.background/background.tiff"

# ---------------------------------------------------------------------------
# 10. 创建并挂载可写 APFS 镜像（macOS 27：hdiutil create 已废弃且不可用）。
#     注意：挂载标记在 attach 之前就置位，attach 部分失败时 cleanup 也会尝试清理。
# ---------------------------------------------------------------------------

staging_size_kb="$(du -sk "$staging_directory" | awk '{print $1}')"
if [[ -n "${DMG_IMAGE_SIZE_MB:-}" ]]; then
    if [[ "$DMG_IMAGE_SIZE_MB" != <-> ]] || (( DMG_IMAGE_SIZE_MB < 1 )); then
        fail "DMG_IMAGE_SIZE_MB 必须是正整数，实际为「$DMG_IMAGE_SIZE_MB」。"
    fi
    image_size_mb="$DMG_IMAGE_SIZE_MB"
else
    image_size_mb=$(( (staging_size_kb + 1023) / 1024 + 48 ))
    if (( image_size_mb < 80 )); then
        image_size_mb=80
    fi
fi

print "==> 创建可写 APFS 磁盘镜像（${image_size_mb} MB）"
diskutil image create blank \
    --size "${image_size_mb}m" \
    --volumeName "$volume_name" \
    --fs APFS \
    "$writable_disk_image_path" > /dev/null

print "==> 挂载临时镜像（--nobrowse，避免 Finder 抢先缓存默认视图）"
is_volume_attached=true
if ! diskutil image attach \
    --nobrowse \
    --mountPoint "$mounted_volume_path" \
    "$writable_disk_image_path" > /dev/null; then
    fail "挂载可写镜像失败：$writable_disk_image_path"
fi
if [[ ! -d "$mounted_volume_path" ]] || ! mount | grep -qF " on $mounted_volume_path "; then
    fail "镜像挂载命令成功，但挂载点不可用：$mounted_volume_path"
fi

# ---------------------------------------------------------------------------
# 11. 把 staging 内容拷进卷内，并设置卷 / 安装说明的自定义图标。
#     图标设置失败必须让构建失败（否则会静默产出没有图标的 DMG）。
# ---------------------------------------------------------------------------

print "==> 写入卷内文件"
ditto "$staging_directory" "$mounted_volume_path"
for expected_entry in \
    "ClipboardHistory.app" \
    "Applications" \
    "$notes_file_name" \
    ".background/background.tiff"; do
    if [[ ! -e "$mounted_volume_path/$expected_entry" ]]; then
        fail "卷内缺少 $expected_entry"
    fi
done

codesign --verify --deep --strict --verbose=2 \
    "$mounted_volume_path/ClipboardHistory.app"

print "==> 版本一致性断言（卷内 App）"
assert_application_version "$mounted_volume_path/ClipboardHistory.app" "卷内 App"

print "==> 设置卷与安装说明图标"
if [[ ! -f "$app_icon_path" ]]; then
    fail "应用缺少 AppIcon.icns，无法设置卷 / DMG 图标：$app_icon_path
      请检查 Xcode 资源构建，或确认 Release 产物完整。"
fi
if [[ ! -f "$script_directory/set_file_icon.swift" ]]; then
    fail "找不到 scripts/set_file_icon.swift，无法设置自定义图标。"
fi
if ! xcrun --find SetFile > /dev/null 2>&1; then
    fail "找不到 SetFile（Xcode 命令行工具），无法给卷设置自定义图标。
      排查提示：xcrun --find SetFile；确认已安装 Xcode 并选中正确 developer directory（xcode-select -p）。"
fi

ditto "$app_icon_path" "$mounted_volume_path/.VolumeIcon.icns" \
    || fail "无法把 AppIcon.icns 复制为卷图标：$mounted_volume_path/.VolumeIcon.icns"
if ! xcrun SetFile -a C "$mounted_volume_path"; then
    fail "SetFile -a C 给卷设置自定义图标失败：$mounted_volume_path"
fi
if [[ ! -s "$mounted_volume_path/.VolumeIcon.icns" ]]; then
    fail "卷图标文件缺失或为空：$mounted_volume_path/.VolumeIcon.icns"
fi
if ! xattr -l "$mounted_volume_path" 2>/dev/null | grep -q "com.apple.FinderInfo"; then
    fail "卷根缺少 com.apple.FinderInfo，卷自定义图标可能不生效。"
fi

generic_document_icon="/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericDocumentIcon.icns"
if [[ ! -f "$generic_document_icon" ]]; then
    fail "找不到系统通用文档图标：$generic_document_icon"
fi
if [[ ! -f "$mounted_volume_path/$notes_file_name" ]]; then
    fail "卷内缺少安装说明文件：$notes_file_name"
fi
if ! xcrun swift \
    "$script_directory/set_file_icon.swift" \
    "$mounted_volume_path/$notes_file_name" \
    "$generic_document_icon"; then
    fail "给安装说明文件设置自定义图标失败：$notes_file_name
      排查提示：确认 xcrun swift 可用；该步骤需要 AppKit（无 GUI 会话通常仍可用）。"
fi

# ---------------------------------------------------------------------------
# 12. 计算窗口位置并写入 .DS_Store。
#     task-1 公式：以 Finder 可见区域（visibleFrame）为基准居中，并 clamp 到可见区域内，
#     避免小屏 / 不同分辨率下窗口出屏；WindowBounds 的 y 使用屏幕底边原点。
# ---------------------------------------------------------------------------

screen_helper_path="$working_directory/compute_window_bounds.swift"
cat > "$screen_helper_path" <<'SWIFT'
import AppKit
import Foundation

guard CommandLine.arguments.count >= 4,
      let contentWidth = Double(CommandLine.arguments[1]),
      let contentHeight = Double(CommandLine.arguments[2]),
      let titleBarHeight = Double(CommandLine.arguments[3]) else {
    print("FALLBACK")
    exit(0)
}

let windowWidth = contentWidth
// Finder 窗口外框高度 = 内容区高度 + 标题栏高度。
let windowHeight = contentHeight + titleBarHeight

guard let screen = NSScreen.main else {
    print("FALLBACK")
    exit(0)
}

let frame = screen.frame
let visible = screen.visibleFrame

// AppKit 坐标原点在左下角：frame.height - visible.maxY 即菜单栏高度。
let topInset = frame.height - visible.maxY

// 目标位置：在可见区域（菜单栏与 Dock 之间）居中。
let desiredTop = topInset + (visible.height - windowHeight) / 2
let desiredX = visible.minX + (visible.width - windowWidth) / 2

// clamp 到 visibleFrame，避免小屏或不同分辨率下窗口跑出屏幕。
let minTop = topInset
let maxTop = topInset + visible.height - windowHeight
let clampedTop = max(minTop, min(maxTop, desiredTop))
let minX = visible.minX
let maxX = visible.minX + visible.width - windowWidth
let clampedX = max(minX, min(maxX, desiredX))

// .DS_Store 的 WindowBounds y 以屏幕底边为原点。
let storedY = frame.height - clampedTop - windowHeight
print("\(Int(clampedX.rounded())) \(Int(storedY.rounded()))")
SWIFT

window_position="$(xcrun swift "$screen_helper_path" "$content_width" "$content_height" "$title_bar_height" 2>/dev/null || true)"
window_x=200
stored_y=200
window_position_source="回退值（无法读取屏幕信息，窗口不会屏幕居中）"
if [[ "$window_position" == <->[[:space:]]<-> ]]; then
    read -r window_x stored_y <<< "$window_position"
    window_position_source="按当前屏幕可见区域居中计算（已 clamp 到可见区域）"
fi
print "==> 安装窗口位置：x=${window_x}，storedY=${stored_y}（${window_position_source}）"

print "==> 写入 .DS_Store（程序化布局，不依赖 AppleScript / Finder）"
# PYTHONDONTWRITEBYTECODE：避免在 scripts/vendor 下生成 __pycache__ 污染工作区。
PYTHONDONTWRITEBYTECODE=1 "$python_bin" \
    "$script_directory/write_dmg_layout.py" \
    "$mounted_volume_path" \
    --configuration "$configuration_path" \
    --window-x "$window_x" \
    --window-y "$stored_y"

if [[ ! -s "$mounted_volume_path/.DS_Store" ]]; then
    fail ".DS_Store 写入失败或为空：$mounted_volume_path/.DS_Store"
fi

sync

# ---------------------------------------------------------------------------
# 13. 卸载 -> 压缩为临时 UDZO -> 公证（可选）-> 校验 -> DMG 图标 -> 原子移动。
# ---------------------------------------------------------------------------

print "==> 卸载临时卷"
if ! detach_mounted_volume; then
    fail "无法卸载临时卷：$mounted_volume_path
      为避免破坏镜像内容，工作目录会保留：$working_directory"
fi
is_volume_attached=false

print "==> 压缩为只读 UDZO（zlib-level=9，先写临时文件）"
if ! hdiutil convert \
    -quiet \
    "$writable_disk_image_path" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$temporary_disk_image_path"; then
    fail "hdiutil convert 失败（未改动 dist/ 中的既有产物）。"
fi
if [[ ! -f "$temporary_disk_image_path" ]]; then
    fail "hdiutil convert 没有生成临时 DMG：$temporary_disk_image_path"
fi

if [[ "$is_notarized" == true ]]; then
    print "==> 提交 Apple 公证"
    xcrun notarytool submit \
        "$temporary_disk_image_path" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait
    xcrun stapler staple "$temporary_disk_image_path"
    xcrun stapler validate "$temporary_disk_image_path"
fi

print "==> 校验 DMG 校验和"
if ! hdiutil verify "$temporary_disk_image_path" > /dev/null 2>&1; then
    fail "hdiutil verify 失败：$temporary_disk_image_path（未改动 dist/ 中的既有产物）。"
fi

# 让下载后的 .dmg 文件在 Finder 中也显示 App 图标，而不是通用磁盘镜像图标。
if [[ "${DMG_SKIP_FILE_ICON:-0}" == "1" ]]; then
    print "==> 跳过最终 DMG 文件自定义图标（DMG_SKIP_FILE_ICON=1）"
else
    print "==> 设置最终 DMG 文件自定义图标"
    if [[ ! -f "$app_icon_path" ]]; then
        fail "应用缺少 AppIcon.icns，无法设置最终 DMG 文件图标：$app_icon_path"
    fi
    if ! xcrun swift \
        "$script_directory/set_file_icon.swift" \
        "$temporary_disk_image_path" \
        "$app_icon_path"; then
        fail "给最终 DMG 文件设置自定义图标失败。
      排查提示：该步骤通过 NSWorkspace 写 FinderInfo / ResourceFork，需要可用的 AppKit 会话；
      在无 GUI 环境可设置 DMG_SKIP_FILE_ICON=1 显式跳过（卷内图标不受影响）。"
    fi
    if ! xattr -l "$temporary_disk_image_path" 2>/dev/null | grep -q "com.apple.ResourceFork"; then
        fail "最终 DMG 文件缺少自定义图标资源（com.apple.ResourceFork）。
      可设置 DMG_SKIP_FILE_ICON=1 跳过该步骤。"
    fi
fi

# 原子移动到 dist/：只有全部步骤成功才替换旧产物。
print "==> 移动到 dist/（原子替换）"
if ! mv -f "$temporary_disk_image_path" "$disk_image_path"; then
    fail "无法把临时 DMG 移动到：$disk_image_path"
fi

disk_image_size="$(du -h "$disk_image_path" | awk '{print $1}')"
disk_image_sha256="$(shasum -a 256 "$disk_image_path" | awk '{print $1}')"

print ""
print "✅ DMG 已生成：$disk_image_path"
print "   大小：${disk_image_size}"
print "   SHA-256：${disk_image_sha256}"
print "   卷名：${volume_name}"
print "   App 版本：${release_version} (${project_current_version})（已断言与工程一致）"
print "   窗口：内容区 ${content_width}×${content_height} pt，外框 ${content_width}×${window_height} pt"
print "   位置：x=${window_x}，storedY=${stored_y}（${window_position_source}）"
print "   背景：卷内 .background/background.tiff（HiDPI 多分辨率）"
print "   签名：${signing_mode}"
