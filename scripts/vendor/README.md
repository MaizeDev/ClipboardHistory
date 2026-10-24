# scripts/vendor

DMG 打包脚本使用的两个第三方 Python 库，直接随仓库分发（vendored），这样构建机不需要
pip、虚拟环境或联网，也能生成 Finder 的 `.DS_Store`。`scripts/write_dmg_layout.py` 会
把本目录插入 `sys.path` 后导入它们。

| 目录 | 版本 | 许可证 | 上游 |
| --- | --- | --- | --- |
| `ds_store/` | 1.3.3 | MIT | <https://github.com/dmgbuild/ds_store>（PyPI：`ds_store`） |
| `mac_alias/` | 2.2.3 | MIT | <https://github.com/dmgbuild/mac_alias>（PyPI：`mac_alias`） |

## 来源

复制自构建机虚拟环境 `pip install ds_store==1.3.3 mac_alias==2.2.3` 后的
`/tmp/dsvenv/lib/python3.15/site-packages/` 中的纯 Python 包：

- 只保留运行所需的 `.py` 文件，删除了 `__pycache__/`，未修改任何源码；
- 每个目录下的 `LICENSE` 为上游 MIT 许可证原文
  （`ds_store`：Copyright (c) 2014 Alastair Houghton；
  `mac_alias`：Copyright (c) 2014 Alastair Houghton, Copyright (c) 2022 Russell Keith-Magee）。

## 维护

- 不要用 pip 直接覆盖/安装到本目录；升级时按同样方式从 PyPI 发布的源码复制，并同步更新本文件的版本号。
- 这两个库均为纯 Python 实现：`ds_store` 负责读写 `.DS_Store` 的 B-Tree 格式，`mac_alias` 负责生成背景图 alias（Finder 用它定位卷内 `.background/background.tiff`）。
