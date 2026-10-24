#!/bin/zsh

# 独立校验 DMG 安装包是否满足标准化要求（不重新打包）。
#
# 校验内容：
#   1. hdiutil verify 校验和；
#   2. 卷内文件齐全、Applications 软链指向 /Applications、App 签名有效；
#   3. App 版本与 DMG 文件名、Xcode 工程版本一致，安装说明版本一致；
#   4. .DS_Store 的窗口尺寸 / 背景 alias（卷名、路径、CNID）/ 图标坐标；
#   5. 背景图是多分辨率 HiDPI TIFF（逻辑尺寸 = 内容区尺寸）；
#   6. 卷图标、安装说明图标、DMG 文件图标都取自 App 图标；
#   7. 在 Finder 中真实打开一次，用 Accessibility API 校验窗口尺寸、居中、无滚动条、图标坐标。
#
# 用法：verify_dmg.sh <DMG 路径> [--allow-missing-file-icon]
#   --allow-missing-file-icon   允许最终 .dmg 文件缺少自定义图标（对应打包时的
#                               DMG_SKIP_FILE_ICON=1；卷内图标仍必须正确）。
#
# 需要：Python 3.9+、Finder 正在运行且当前终端已被授予「辅助功能」权限。
# 注意：脚本会先卸载该 DMG 已挂载的实例，再重新只读挂载，确保校验的是磁盘上的文件。

set -euo pipefail

script_directory="$(cd "$(dirname "$0")" && pwd)"
project_directory="$(cd "$script_directory/.." && pwd)"
configuration_path="$script_directory/dmg_layout.conf"

usage() {
    print "用法：verify_dmg.sh <DMG 路径> [--allow-missing-file-icon]" >&2
}

disk_image_path=""
allow_missing_file_icon=false
for argument in "$@"; do
    case "$argument" in
        --allow-missing-file-icon) allow_missing_file_icon=true ;;
        -h|--help) usage; exit 0 ;;
        --*)
            print "错误：未知参数：$argument" >&2
            usage
            exit 1
            ;;
        *)
            if [[ -n "$disk_image_path" ]]; then
                print "错误：只能指定一个 DMG 路径。" >&2
                usage
                exit 1
            fi
            disk_image_path="$argument"
            ;;
    esac
done

if [[ -z "$disk_image_path" ]]; then
    usage
    exit 1
fi
if [[ ! -f "$disk_image_path" ]]; then
    print "错误：找不到 DMG：$disk_image_path" >&2
    exit 1
fi
disk_image_path="$(cd "$(dirname "$disk_image_path")" && pwd)/$(basename "$disk_image_path")"

# ---------------------------------------------------------------------------
# 读取布局标准（与 package_dmg.sh 相同的 KEY=VALUE 解析规则）
# ---------------------------------------------------------------------------

if [[ ! -f "$configuration_path" ]]; then
    print "错误：找不到布局配置：$configuration_path" >&2
    exit 1
fi

typeset -A layout
while IFS='' read -r raw_line || [[ -n "${raw_line:-}" ]]; do
    line="${raw_line:-}"
    line="${line%$'\r'}"
    [[ -z "${line//[[:space:]]/}" ]] && continue
    [[ "$line" == \#* ]] && continue
    [[ "$line" != *=* ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key#"${key%%[![:space:]]*}"}"; key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"; value="${value%"${value##*[![:space:]]}"}"
    if (( ${#value} >= 2 )); then
        first_character="${value[1]}"
        last_character="${value[-1]}"
        if [[ "$first_character" == "$last_character" && ( "$first_character" == '"' || "$first_character" == "'" ) ]]; then
            value="${value[2,-2]}"
        fi
    fi
    layout[$key]="$value"
done < "$configuration_path"

content_width="${layout[DMG_CONTENT_WIDTH]:-700}"
content_height="${layout[DMG_CONTENT_HEIGHT]:-504}"
title_bar_height="${layout[DMG_TITLE_BAR_HEIGHT]:-32}"
volume_name="${layout[DMG_VOLUME_NAME]:-ClipboardHistory}"
notes_file_name="${layout[DMG_NOTES_FILE_NAME]:-安装说明.txt}"
icon_size="${layout[DMG_ICON_SIZE]:-112}"
text_size="${layout[DMG_TEXT_SIZE]:-13}"
app_icon_x="${layout[DMG_APP_ICON_X]:-170}"
app_icon_y="${layout[DMG_APP_ICON_Y]:-185}"
applications_icon_x="${layout[DMG_APPLICATIONS_ICON_X]:-530}"
applications_icon_y="${layout[DMG_APPLICATIONS_ICON_Y]:-185}"
notes_icon_x="${layout[DMG_NOTES_ICON_X]:-350}"
notes_icon_y="${layout[DMG_NOTES_ICON_Y]:-385}"

for numeric_key in DMG_CONTENT_WIDTH DMG_CONTENT_HEIGHT DMG_TITLE_BAR_HEIGHT DMG_ICON_SIZE DMG_TEXT_SIZE \
    DMG_APP_ICON_X DMG_APP_ICON_Y DMG_APPLICATIONS_ICON_X DMG_APPLICATIONS_ICON_Y \
    DMG_NOTES_ICON_X DMG_NOTES_ICON_Y; do
    if [[ ! "${layout[$numeric_key]:-}" == <-> ]]; then
        print "错误：布局配置 $numeric_key 必须是整数，实际为「${layout[$numeric_key]:-}」" >&2
        exit 1
    fi
done

# 文件名里的版本号（dist/ClipboardHistory-v1.2.0.dmg → 1.2.0）
release_version="$(basename "$disk_image_path" | sed -nE 's/^.*-v([0-9]+(\.[0-9]+)*)\.dmg$/\1/p')"
if [[ -z "$release_version" ]]; then
    print "错误：无法从文件名解析版本号：$(basename "$disk_image_path")" >&2
    exit 1
fi

python_version_check='import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)'
if [[ -n "${PYTHON_BIN:-}" ]]; then
    python_bin="$(command -v "$PYTHON_BIN" 2>/dev/null || true)"
    if [[ -z "$python_bin" ]]; then
        print "错误：PYTHON_BIN 指向的解释器不存在：$PYTHON_BIN" >&2
        exit 1
    fi
    if ! "$python_bin" -c "$python_version_check" 2>/dev/null; then
        print "错误：PYTHON_BIN 需要 Python 3.9 或更高版本：$python_bin（$("$python_bin" --version 2>&1)）" >&2
        exit 1
    fi
else
    python_bin=""
    for candidate in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
        candidate_path="$(command -v "$candidate" 2>/dev/null || true)"
        [[ -n "$candidate_path" ]] || continue
        if "$candidate_path" -c "$python_version_check" 2>/dev/null; then
            python_bin="$candidate_path"
            break
        fi
    done
    if [[ -z "$python_bin" ]]; then
        print "错误：需要 Python 3.9 或更高版本（用于校验 .DS_Store）。" >&2
        exit 1
    fi
fi
export PYTHONDONTWRITEBYTECODE=1

# ---------------------------------------------------------------------------
# 挂载管理：先卸载该 DMG 已挂载的实例，再全新只读挂载，避免校验到残留挂载。
# ---------------------------------------------------------------------------

find_mounted_volume_path() {
    # diskutil attach 返回后 hdiutil info 可能延迟更新，最多重试 40 次（约 10 秒）。
    local maximum_attempts="${2:-1}"
    local attempt=1
    while true; do
        local result
        result="$(hdiutil info | awk -v target="$1" '
        /^image-path/ {
            path = $0
            sub(/^image-path[ \t]*:[ \t]*/, "", path)
            in_block = (path == target)
            next
        }
        in_block && /^\/dev\/disk/ {
            count = split($0, fields, "\t")
            if (count >= 3 && fields[3] != "") {
                print fields[3]
                exit
            }
        }
    ')"
        if [[ -n "$result" ]]; then
            print "$result"
            return 0
        fi
        if (( attempt >= maximum_attempts )); then
            return 1
        fi
        attempt=$(( attempt + 1 ))
        sleep 0.25
    done
}

working_directory="$(mktemp -d "$project_directory/build/dmg-verify.XXXXXX")"
mounted_volume_path=""
is_volume_mounted=false

cleanup() {
    local exit_status=$?
    trap - EXIT INT TERM
    if [[ "$is_volume_mounted" == true ]]; then
        if ! hdiutil detach "$mounted_volume_path" >/dev/null 2>&1; then
            print "错误：无法卸载验证用卷：$mounted_volume_path；已保留工作目录：$working_directory" >&2
            exit_status=1
            exit "$exit_status"
        fi
        is_volume_mounted=false
    fi
    rm -rf "$working_directory"
    exit "$exit_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

existing_mount_point="$(find_mounted_volume_path "$disk_image_path" || true)"
if [[ -n "$existing_mount_point" ]]; then
    print "==> 该 DMG 已挂载（$existing_mount_point），先卸载后重新挂载"
    if ! hdiutil detach "$existing_mount_point" >/dev/null 2>&1; then
        print "错误：该 DMG 已被挂载且无法卸载（可能正在 Finder 中使用）：$existing_mount_point" >&2
        print "      请先关闭相关 Finder 窗口或手动卸载后重试。" >&2
        exit 1
    fi
    sleep 0.5
fi

# ---------------------------------------------------------------------------
# 1. 校验和
# ---------------------------------------------------------------------------

print "==> 校验 DMG 校验和"
if ! hdiutil verify "$disk_image_path" >/dev/null 2>&1; then
    print "❌ hdiutil verify 失败：$disk_image_path" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# 2. 挂载
# ---------------------------------------------------------------------------

print "==> 挂载 DMG"
requested_mount_point="$working_directory/mounted-volume"
mkdir -p "$requested_mount_point"
is_volume_mounted=true
if ! diskutil image attach --readOnly --nobrowse --mountPoint "$requested_mount_point" "$disk_image_path" >/dev/null; then
    is_volume_mounted=false
    print "错误：挂载 DMG 失败。" >&2
    exit 1
fi
mounted_volume_path="$(find_mounted_volume_path "$disk_image_path" 40 || true)"
if [[ -z "$mounted_volume_path" ]]; then
    print "错误：挂载成功但找不到挂载点。" >&2
    exit 1
fi

if [[ ! -d "$mounted_volume_path" || ! -f "$mounted_volume_path/.DS_Store" ]]; then
    print "错误：挂载点内容不对：$mounted_volume_path" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# 3. 卷内文件、签名与 App 版本
# ---------------------------------------------------------------------------

print "==> 校验卷内文件"
for expected_file in "ClipboardHistory.app" "Applications" "$notes_file_name" ".background/background.tiff" ".VolumeIcon.icns" ".DS_Store"; do
    if [[ ! -e "$mounted_volume_path/$expected_file" ]]; then
        print "❌ 缺少文件：$expected_file" >&2
        exit 1
    fi
done
print "  ✅ 卷内文件齐全"

if [[ ! -L "$mounted_volume_path/Applications" ]]; then
    print "❌ Applications 不是符号链接" >&2
    exit 1
fi
applications_target="$(readlink "$mounted_volume_path/Applications" || true)"
if [[ "$applications_target" != "/Applications" ]]; then
    print "❌ Applications 软链指向错误：$applications_target" >&2
    exit 1
fi
print "  ✅ Applications 指向 /Applications"

print "==> 校验 App 签名"
if ! codesign --verify --deep --strict "$mounted_volume_path/ClipboardHistory.app" >/dev/null 2>&1; then
    print "❌ App 代码签名校验失败：$mounted_volume_path/ClipboardHistory.app" >&2
    exit 1
fi
print "  ✅ codesign --verify --deep --strict 通过"

print "==> 校验 App 版本"
application_info_plist="$mounted_volume_path/ClipboardHistory.app/Contents/Info.plist"
application_short_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$application_info_plist" 2>/dev/null || true)"
application_bundle_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$application_info_plist" 2>/dev/null || true)"
print "  App 版本：${application_short_version}（build ${application_bundle_version}），文件名版本：${release_version}"
if [[ "$application_short_version" != "$release_version" ]]; then
    print "❌ App 版本与 DMG 文件名不一致：App=${application_short_version}，文件名=${release_version}" >&2
    print "   提示：SKIP_BUILD=1 可能复用了旧构建，请重新完整打包。" >&2
    exit 1
fi

project_pbxproj="$project_directory/ClipboardHistory.xcodeproj/project.pbxproj"
if [[ -f "$project_pbxproj" ]]; then
    project_short_version="$(awk -F'= ' '/MARKETING_VERSION = / { value = $2; gsub(/[ ";]/, "", value); print value; exit }' "$project_pbxproj")"
    project_bundle_version="$(awk -F'= ' '/CURRENT_PROJECT_VERSION = / { value = $2; gsub(/[ ";]/, "", value); print value; exit }' "$project_pbxproj")"
    if [[ "$application_short_version" != "$project_short_version" ]]; then
        print "❌ App 版本与工程 MARKETING_VERSION 不一致：App=${application_short_version}，工程=${project_short_version}" >&2
        exit 1
    fi
    if [[ -n "$project_bundle_version" && "$application_bundle_version" != "$project_bundle_version" ]]; then
        print "❌ App 构建号与工程 CURRENT_PROJECT_VERSION 不一致：App=${application_bundle_version}，工程=${project_bundle_version}" >&2
        exit 1
    fi
fi
print "  ✅ App 版本与文件名、工程一致"

if ! grep -q "版本：${release_version}" "$mounted_volume_path/$notes_file_name" 2>/dev/null; then
    print "❌ 安装说明里的版本号不是 ${release_version}" >&2
    exit 1
fi
print "  ✅ 安装说明版本一致"

# ---------------------------------------------------------------------------
# 4. .DS_Store（含背景 alias 深度校验）
# ---------------------------------------------------------------------------

print "==> 校验 .DS_Store（窗口尺寸 / 背景 alias / 图标坐标）"
"$python_bin" - "$mounted_volume_path" "$script_directory/vendor" \
    "$content_width" "$content_height" "$title_bar_height" "$volume_name" "$notes_file_name" \
    "$icon_size" "$text_size" \
    "$app_icon_x" "$app_icon_y" "$applications_icon_x" "$applications_icon_y" \
    "$notes_icon_x" "$notes_icon_y" <<'PYTHON'
import os
import re
import sys

mount_point, vendor_path = sys.argv[1], sys.argv[2]
content_width, content_height, title_bar_height = (int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]))
volume_name, notes_file_name = sys.argv[6], sys.argv[7]
icon_size, text_size = (float(sys.argv[8]), float(sys.argv[9]))
expected_icon_locations = {
    "ClipboardHistory.app": (int(sys.argv[10]), int(sys.argv[11])),
    "Applications": (int(sys.argv[12]), int(sys.argv[13])),
    notes_file_name: (int(sys.argv[14]), int(sys.argv[15])),
}

sys.path.insert(0, vendor_path)
from ds_store import DSStore
from mac_alias import Alias

failures = []
warnings = []

def check(condition, description, detail=""):
    if condition:
        print(f"  ✅ {description}")
    else:
        failures.append(description)
        print(f"  ❌ {description}" + (f"（{detail}）" if detail else ""))

def warn(condition, description, detail=""):
    if condition:
        print(f"  ✅ {description}")
    else:
        warnings.append(description)
        print(f"  ⚠️  {description}" + (f"（{detail}）" if detail else ""))

store_path = os.path.join(mount_point, ".DS_Store")
with DSStore.open(store_path, "r") as store:
    entries = {(entry.filename, entry.code): entry.value for entry in store}

bwsp = entries.get((".", b"bwsp"), {})
icvp = entries.get((".", b"icvp"), {})

actual_window = str(bwsp.get("WindowBounds", ""))
match = re.match(r"\{\{(-?\d+), (-?\d+)\}, \{(\d+), (\d+)\}\}", actual_window)
actual_size = (int(match.group(3)), int(match.group(4))) if match else (0, 0)
check(actual_size == (content_width, content_height + title_bar_height),
      f"WindowBounds 尺寸 = {content_width}×{content_height + title_bar_height}（内容区+标题栏）",
      detail=f"实际 {actual_window}")

check(bwsp.get("ShowToolbar") is False, "隐藏工具栏")
check(bwsp.get("ShowStatusBar") is False, "隐藏状态栏")
check(bwsp.get("ShowSidebar") is False, "隐藏边栏")
check(bwsp.get("ShowPathbar") is False, "隐藏路径栏")

check(icvp.get("backgroundType") == 2, "背景类型 = 自定义图片")
check(float(icvp.get("iconSize", 0)) == icon_size, f"图标大小 = {icon_size:g}")
check(float(icvp.get("textSize", 0)) == text_size, f"文字大小 = {text_size:g}")
check(icvp.get("arrangeBy") == "none", "图标不自动排列")
check(icvp.get("labelOnBottom") is True, "文字标签在图标下方")

# 背景 alias：必须指向本卷 .background/background.tiff
alias_bytes = icvp.get("backgroundImageAlias")
check(isinstance(alias_bytes, bytes) and bool(alias_bytes), "背景图片 alias 已写入")
if isinstance(alias_bytes, bytes) and alias_bytes:
    resolved_alias = Alias.from_bytes(alias_bytes)
    check(resolved_alias.volume is not None and resolved_alias.volume.name == volume_name,
          f"背景 alias 卷名 = {volume_name}",
          detail=f"实际 {getattr(resolved_alias.volume, 'name', None)!r}")
    target = resolved_alias.target
    check(target is not None and target.filename == "background.tiff",
          "背景 alias 文件名 = background.tiff",
          detail=f"实际 {getattr(target, 'filename', None)!r}")
    posix_path = getattr(target, "posix_path", None) if target else None
    check(posix_path == "/.background/background.tiff",
          "背景 alias 路径 = /.background/background.tiff",
          detail=f"实际 {posix_path!r}")
    # CNID 与卷内 inode 一致性：APFS 上 Finder 用 CNID 定位文件。
    background_path = os.path.join(mount_point, ".background", "background.tiff")
    try:
        background_inode = os.stat(background_path).st_ino
        folder_inode = os.stat(os.path.dirname(background_path)).st_ino
        warn(getattr(target, "cnid", None) == background_inode,
             "背景 alias CNID == background.tiff inode",
             detail=f"alias {getattr(target, 'cnid', None)!r} / inode {background_inode}")
        warn(getattr(target, "folder_cnid", None) == folder_inode,
             "背景 alias 父目录 CNID == .background inode",
             detail=f"alias {getattr(target, 'folder_cnid', None)!r} / inode {folder_inode}")
    except OSError as stat_error:
        warn(False, "读取背景文件 inode 失败", detail=str(stat_error))

for name, expected in expected_icon_locations.items():
    actual = entries.get((name, b"Iloc"))
    check(actual == expected, f"图标「{name}」坐标 = {expected}", detail=f"实际 {actual}")

if warnings:
    print(f"  ⚠️  {len(warnings)} 项警告（不阻断）")
if failures:
    print(f"❌ .DS_Store 校验失败：{len(failures)} 项")
    sys.exit(1)
print("  ✅ .DS_Store 校验通过")
PYTHON

# ---------------------------------------------------------------------------
# 5. 背景图（HiDPI TIFF）
# ---------------------------------------------------------------------------

print "==> 校验背景图（HiDPI 多分辨率 TIFF）"
xcrun swift "$script_directory/probe_background_tiff.swift" \
    "$mounted_volume_path/.background/background.tiff" \
    "$content_width" "$content_height" \
    || exit 1

# ---------------------------------------------------------------------------
# 6. 图标
# ---------------------------------------------------------------------------

print "==> 校验图标"
volume_icon="$mounted_volume_path/.VolumeIcon.icns"
application_icon="$mounted_volume_path/ClipboardHistory.app/Contents/Resources/AppIcon.icns"
if [[ -f "$application_icon" ]] && cmp -s "$volume_icon" "$application_icon"; then
    print "  ✅ 卷图标 .VolumeIcon.icns 与 App 图标一致"
else
    print "❌ 卷图标与 App 图标不一致或缺失" >&2
    exit 1
fi

check_custom_icon_flag() {
    local target_path="$1"
    local description="$2"
    local finder_info
    finder_info="$(xattr -px com.apple.FinderInfo "$target_path" 2>/dev/null | head -2 | tr -d '\n ' || true)"
    # FinderInfo 第 9-10 字节是 Finder flags，kHasCustomIcon = 0x0400。
    if [[ "${finder_info:16:4}" == "0400" ]]; then
        print "  ✅ ${description}（kHasCustomIcon）"
        return 0
    fi
    print "❌ ${description}：缺少 kHasCustomIcon 标志" >&2
    return 1
}
check_custom_icon_flag "$mounted_volume_path" "卷根自定义图标标志"
check_custom_icon_flag "$mounted_volume_path/$notes_file_name" "安装说明文件自定义图标标志"

if xattr -l "$mounted_volume_path/$notes_file_name" 2>/dev/null | grep -q "com.apple.ResourceFork"; then
    print "  ✅ 安装说明文件带自定义图标资源"
else
    print "❌ 安装说明文件缺少自定义图标资源" >&2
    exit 1
fi

if [[ "$allow_missing_file_icon" == true ]]; then
    print "  ⚠️  已按 --allow-missing-file-icon 跳过最终 DMG 文件图标校验（卷内图标已校验）"
elif xattr -l "$disk_image_path" 2>/dev/null | grep -q "com.apple.ResourceFork" \
    && xattr -l "$disk_image_path" 2>/dev/null | grep -q "com.apple.FinderInfo"; then
    print "  ✅ DMG 文件带自定义图标资源（FinderInfo + ResourceFork）"
else
    print "❌ DMG 文件缺少自定义图标；若打包时使用 DMG_SKIP_FILE_ICON=1，请加 --allow-missing-file-icon" >&2
    exit 1
fi

# ---------------------------------------------------------------------------
# 7. Finder 真实窗口校验（Accessibility API）
# ---------------------------------------------------------------------------

print "==> 关闭标题为「${volume_name}」的 Finder 窗口"
xcrun swift "$script_directory/ax_dmg_window_probe.swift" close "$volume_name" >/dev/null || true

print "==> 在 Finder 中打开 DMG 并检查真实窗口"
open "$mounted_volume_path"

icon_specification="ClipboardHistory.app:${app_icon_x},${app_icon_y};Applications:${applications_icon_x},${applications_icon_y};${notes_file_name}:${notes_icon_x},${notes_icon_y}"
verification_status=1
probe_output_file="$working_directory/window-probe.log"
for attempt in {1..10}; do
    sleep 1
    if xcrun swift "$script_directory/ax_dmg_window_probe.swift" \
        verify "$volume_name" "$content_width" "$content_height" "$title_bar_height" \
        "$icon_specification" centered > "$probe_output_file" 2>&1; then
        verification_status=0
        break
    fi
done
cat "$probe_output_file" 2>/dev/null

print "==> 关闭验证窗口"
xcrun swift "$script_directory/ax_dmg_window_probe.swift" close "$volume_name" >/dev/null || true

if [[ "$verification_status" -ne 0 ]]; then
    print "❌ 窗口布局验证失败" >&2
    exit 1
fi

print "✅ 验证完成：$disk_image_path（版本 ${release_version}）"
