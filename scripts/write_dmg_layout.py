#!/usr/bin/env python3
"""向已挂载的可写 DMG 卷写入 Finder 布局文件 .DS_Store。

这是 DMG 打包流程中唯一“安排安装窗口”的地方：不再通过 AppleScript 驱动
Finder（自动化权限在无 GUI 的构建环境中会被 TCC 拒绝），而是直接把 Finder
用来还原窗口状态 / 背景图 / 图标坐标的 .DS_Store 记录写进卷根目录。

必须在 Finder 首次打开该卷之前执行（构建期间用 --nobrowse 挂载镜像即可避免
Finder 抢先缓存默认视图）。布局参数统一来自 scripts/dmg_layout.conf；窗口位置
由 package_dmg.sh 在构建时按当前屏幕计算后通过 --window-x / --window-y 传入。

用法：
    write_dmg_layout.py <已挂载卷路径> [选项]

选项：
    --configuration <路径>  布局配置文件，默认 scripts/dmg_layout.conf
    --window-x <整数>       窗口外框左边缘的屏幕坐标，默认 200（计算失败回退值）
    --window-y <整数>       .DS_Store 中 WindowBounds 的 y（屏幕底边原点），默认 200

依赖脚本目录下的 vendor/ds_store 与 vendor/mac_alias（MIT，已随仓库分发），
因此运行时不要求系统安装任何第三方 Python 包。
"""

from __future__ import annotations

import argparse
import os
import sys

SCRIPT_DIRECTORY = os.path.dirname(os.path.abspath(__file__))
VENDOR_DIRECTORY = os.path.join(SCRIPT_DIRECTORY, "vendor")
DEFAULT_CONFIGURATION_PATH = os.path.join(SCRIPT_DIRECTORY, "dmg_layout.conf")

# 不生成 __pycache__：vendored 依赖应保持仓库干净（构建产物不应污染 scripts/vendor）。
sys.dont_write_bytecode = True

# vendor 目录优先于系统 site-packages：构建机可能根本没有安装这两个库。
sys.path.insert(0, VENDOR_DIRECTORY)

try:
    from ds_store import DSStore  # noqa: E402  (必须先把 vendor 加入 sys.path)
    from mac_alias import Alias  # noqa: E402
except ImportError as import_error:  # pragma: no cover - 仅在 vendor 缺失时触发
    sys.stderr.write(
        "错误：无法从 scripts/vendor 加载 ds_store / mac_alias。\n"
        f"      期望目录：{VENDOR_DIRECTORY}\n"
        f"      原因：{import_error}\n"
    )
    sys.exit(1)

# 布局配置里的必填键（见 scripts/dmg_layout.conf）。
REQUIRED_KEYS = (
    "DMG_CONTENT_WIDTH",
    "DMG_CONTENT_HEIGHT",
    "DMG_TITLE_BAR_HEIGHT",
    "DMG_ICON_SIZE",
    "DMG_TEXT_SIZE",
    "DMG_APP_ICON_X",
    "DMG_APP_ICON_Y",
    "DMG_APPLICATIONS_ICON_X",
    "DMG_APPLICATIONS_ICON_Y",
    "DMG_NOTES_ICON_X",
    "DMG_NOTES_ICON_Y",
    "DMG_NOTES_FILE_NAME",
    "DMG_VOLUME_NAME",
)

# Finder 窗口位置计算失败时的回退值（与 task-1 约定一致）。
FALLBACK_WINDOW_X = 200
FALLBACK_WINDOW_Y = 200


def read_configuration(path: str) -> dict[str, str]:
    """读取 KEY=VALUE 格式的布局配置；不执行配置文件里的任何代码。"""
    values: dict[str, str] = {}
    with open(path, "r", encoding="utf-8") as configuration_file:
        for line_number, raw_line in enumerate(configuration_file, start=1):
            line = raw_line.strip().lstrip("\ufeff")
            if not line or line.startswith("#"):
                continue
            if "=" not in line:
                raise SystemExit(
                    f"错误：配置文件第 {line_number} 行不是 KEY=VALUE 格式：{raw_line.rstrip()}"
                )
            key, value = line.split("=", 1)
            key = key.strip()
            value = value.strip()
            # 允许值带成对的引号，方便以后写带空格的文案。
            if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
                value = value[1:-1]
            values[key] = value

    missing_keys = [key for key in REQUIRED_KEYS if key not in values]
    if missing_keys:
        raise SystemExit(
            "错误：布局配置缺少以下键：" + ", ".join(missing_keys) + f"\n      配置文件：{path}"
        )
    return values


def require_integer(configuration: dict[str, str], key: str) -> int:
    raw_value = configuration[key]
    try:
        return int(raw_value)
    except ValueError:
        raise SystemExit(f"错误：布局配置 {key} 必须是整数，实际为「{raw_value}」")


def build_window_bounds(window_x: int, stored_y: int, window_width: int, window_height: int) -> str:
    """按 Finder 的 WindowBounds 文本格式生成「{{x, y}, {宽, 高}}」。"""
    return "{{%d, %d}, {%d, %d}}" % (window_x, stored_y, window_width, window_height)


def write_layout(
    mount_point: str,
    configuration: dict[str, str],
    window_x: int,
    stored_y: int,
) -> dict[str, object]:
    """把 .DS_Store 写入挂载卷，返回用于回读断言的关键值。"""
    content_width = require_integer(configuration, "DMG_CONTENT_WIDTH")
    content_height = require_integer(configuration, "DMG_CONTENT_HEIGHT")
    title_bar_height = require_integer(configuration, "DMG_TITLE_BAR_HEIGHT")
    icon_size = float(require_integer(configuration, "DMG_ICON_SIZE"))
    text_size = float(require_integer(configuration, "DMG_TEXT_SIZE"))

    notes_file_name = configuration["DMG_NOTES_FILE_NAME"]
    volume_name = configuration["DMG_VOLUME_NAME"]

    # Finder 中窗口外框高度 = 内容区高度 + 标题栏高度。
    window_height = content_height + title_bar_height
    window_bounds = build_window_bounds(window_x, stored_y, content_width, window_height)

    store_path = os.path.join(mount_point, ".DS_Store")
    background_path = os.path.join(mount_point, ".background", "background.tiff")
    if not os.path.isfile(background_path):
        raise SystemExit(
            "错误：挂载卷内找不到背景图，无法生成 backgroundImageAlias：\n"
            f"      {background_path}"
        )

    # alias 必须针对「挂载卷内」的真实路径生成，Finder 会在用户机器上按卷
    # 重新挂载同一个 DMG，再通过 alias 里的卷信息 + 文件 ID 找到背景图。
    background_alias = Alias.for_file(background_path).to_bytes()

    expected_icon_locations = {
        "ClipboardHistory.app": (
            require_integer(configuration, "DMG_APP_ICON_X"),
            require_integer(configuration, "DMG_APP_ICON_Y"),
        ),
        "Applications": (
            require_integer(configuration, "DMG_APPLICATIONS_ICON_X"),
            require_integer(configuration, "DMG_APPLICATIONS_ICON_Y"),
        ),
        notes_file_name: (
            require_integer(configuration, "DMG_NOTES_ICON_X"),
            require_integer(configuration, "DMG_NOTES_ICON_Y"),
        ),
    }

    # 任务描述中实测得到的 Finder 默认视图记录：
    #   bwsp  窗口状态（位置 / 尺寸 / 各栏是否显示）
    #   icvp  图标视图选项（背景图 alias、图标与文字大小、排列方式等）
    #   icvl  当前视图类型（icnv = 图标视图）
    #   vSrn  视图序号
    window_state = {
        "ShowStatusBar": False,
        "ShowToolbar": False,
        "ShowTabView": False,
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 180,
        "ShowPathbar": False,
        "ShowSidebar": False,
        "WindowBounds": window_bounds,
    }
    icon_view_options = {
        "viewOptionsVersion": 1,
        "backgroundType": 2,  # 2 = 自定义背景图片
        "backgroundImageAlias": background_alias,
        "backgroundColorRed": 1.0,
        "backgroundColorGreen": 1.0,
        "backgroundColorBlue": 1.0,
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 100.0,
        "arrangeBy": "none",
        "showIconPreview": False,
        "showItemInfo": False,
        "labelOnBottom": True,
        "textSize": text_size,
        "iconSize": icon_size,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
    }

    # 'w+' 会新建一个空的 .DS_Store（ds_store 的 'w' 模式只写不读，会报错）。
    store = DSStore.open(store_path, "w+")
    try:
        store["."]["vSrn"] = ("long", 1)
        store["."]["bwsp"] = window_state
        store["."]["icvp"] = icon_view_options
        store["."]["icvl"] = (b"type", b"icnv")
        for file_name, location in expected_icon_locations.items():
            store[file_name]["Iloc"] = location
        store.flush()
    finally:
        store.close()

    os.chmod(store_path, 0o644)

    result: dict[str, object] = {
        "store_path": store_path,
        "window_bounds": window_bounds,
        "background_image_alias_size": len(background_alias),
        "icon_locations": expected_icon_locations,
        "volume_name": volume_name,
        "content_size": (content_width, content_height),
        "window_size": (content_width, window_height),
        "icon_size": icon_size,
        "text_size": text_size,
    }
    return result


def verify_layout(
    mount_point: str,
    expected: dict[str, object],
) -> dict[str, object]:
    """回读 .DS_Store 并逐字段断言，任何偏差都直接失败。"""
    store_path = os.path.join(mount_point, ".DS_Store")
    if not os.path.isfile(store_path):
        raise SystemExit(f"错误：.DS_Store 未写入：{store_path}")

    content_width, content_height = expected["content_size"]
    window_width, window_height = expected["window_size"]
    expected_icon_locations = expected["icon_locations"]

    with DSStore.open(store_path, "r") as store:
        version_record = store["."]["vSrn"]
        if version_record != (b"long", 1):
            raise SystemExit(f"错误：vSrn 记录不符合预期：{version_record!r}")

        window_state = store["."]["bwsp"]
        if window_state.get("WindowBounds") != expected["window_bounds"]:
            raise SystemExit(
                "错误：WindowBounds 不符合预期："
                f"期望 {expected['window_bounds']}，实际 {window_state.get('WindowBounds')}"
            )
        for key in ("ShowStatusBar", "ShowToolbar", "ShowTabView", "ShowSidebar"):
            if window_state.get(key) is not False:
                raise SystemExit(f"错误：bwsp.{key} 应为 False，实际 {window_state.get(key)!r}")
        if window_state.get("ShowPathbar") is not False or window_state.get("ContainerShowSidebar") is not False:
            raise SystemExit("错误：bwsp 中路径栏 / 容器边栏应隐藏")

        icon_view_options = store["."]["icvp"]
        if icon_view_options.get("backgroundType") != 2:
            raise SystemExit("错误：backgroundType 应为 2（自定义背景图片）")
        background_alias = icon_view_options.get("backgroundImageAlias")
        if not isinstance(background_alias, bytes) or not background_alias:
            raise SystemExit("错误：backgroundImageAlias 为空或类型错误")
        resolved_alias = Alias.from_bytes(background_alias)
        alias_target_name = getattr(resolved_alias.target, "filename", None)
        alias_volume_name = getattr(resolved_alias.volume, "name", None)
        if alias_target_name != "background.tiff":
            raise SystemExit(f"错误：alias 指向的文件名应为 background.tiff，实际 {alias_target_name!r}")

        if float(icon_view_options.get("iconSize", 0)) != expected["icon_size"]:
            raise SystemExit(
                f"错误：iconSize 应为 {expected['icon_size']}，"
                f"实际 {icon_view_options.get('iconSize')!r}"
            )
        if float(icon_view_options.get("textSize", 0)) != expected["text_size"]:
            raise SystemExit(
                f"错误：textSize 应为 {expected['text_size']}，"
                f"实际 {icon_view_options.get('textSize')!r}"
            )
        if icon_view_options.get("arrangeBy") != "none":
            raise SystemExit("错误：arrangeBy 应为 none")
        if icon_view_options.get("labelOnBottom") is not True:
            raise SystemExit("错误：labelOnBottom 应为 True")

        if store["."]["icvl"] != (b"type", b"icnv"):
            raise SystemExit("错误：icvl 记录应为 ('type', 'icnv')")

        for file_name, expected_location in expected_icon_locations.items():
            actual_location = store[file_name]["Iloc"]
            if tuple(actual_location) != tuple(expected_location):
                raise SystemExit(
                    f"错误：图标「{file_name}」Iloc 不符合预期："
                    f"期望 {expected_location}，实际 {actual_location}"
                )

    return {
        "window_bounds": expected["window_bounds"],
        "icon_locations": expected_icon_locations,
        "alias_target_name": alias_target_name,
        "alias_volume_name": alias_volume_name,
    }


def parse_arguments(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="向已挂载的 DMG 卷写入 Finder 布局 .DS_Store（不依赖 AppleScript / Finder）。",
    )
    parser.add_argument("mount_point", help="已挂载的可写卷路径")
    parser.add_argument(
        "--configuration",
        default=DEFAULT_CONFIGURATION_PATH,
        help=f"布局配置文件（默认 {DEFAULT_CONFIGURATION_PATH}）",
    )
    parser.add_argument(
        "--window-x",
        type=int,
        default=FALLBACK_WINDOW_X,
        help=f"窗口外框左边缘屏幕坐标（默认 {FALLBACK_WINDOW_X}，计算失败时的回退值）",
    )
    parser.add_argument(
        "--window-y",
        type=int,
        default=FALLBACK_WINDOW_Y,
        help=f"WindowBounds 的 y（屏幕底边原点，默认 {FALLBACK_WINDOW_Y}）",
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    arguments = parse_arguments(argv)

    mount_point = os.path.realpath(arguments.mount_point)
    if not os.path.isdir(mount_point):
        sys.stderr.write(f"错误：挂载点不存在或不是目录：{arguments.mount_point}\n")
        return 1
    configuration_path = os.path.realpath(arguments.configuration)
    if not os.path.isfile(configuration_path):
        sys.stderr.write(f"错误：找不到布局配置文件：{arguments.configuration}\n")
        return 1

    configuration = read_configuration(configuration_path)
    if arguments.window_x == FALLBACK_WINDOW_X and arguments.window_y == FALLBACK_WINDOW_Y:
        sys.stderr.write(
            "警告：窗口位置使用回退值 (200, 200)，窗口不会屏幕居中。\n"
            "      正常构建应由 package_dmg.sh 计算并传入 --window-x / --window-y。\n"
        )

    written = write_layout(mount_point, configuration, arguments.window_x, arguments.window_y)
    verified = verify_layout(mount_point, written)

    print(f".DS_Store 已写入：{written['store_path']}")
    print(f"  WindowBounds = {verified['window_bounds']}")
    print(
        "  backgroundImageAlias = "
        f"{written['background_image_alias_size']} 字节"
        f"（→ 卷「{verified['alias_volume_name']}」内的 {verified['alias_target_name']}）"
    )
    for file_name, location in verified["icon_locations"].items():
        print(f"  Iloc[{file_name}] = {location}")
    print("  .DS_Store 回读断言全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
