# rime-config

个人 Rime 配置：雾凇 + 白霜 + 墨奇语法模型，Squirrel / Weasel / Trime 三端共用。仓库只存可公开配置；词库按 `upstream.lock` 生成，个人词条、短语、语法模型不入库。

## 新机器

需要 Python 3.11+（`tomllib`）。

```sh
git clone <repo> rime-config && cd rime-config
python3 scripts/fetch-dicts.py  # 按 lock 生成词库
sh scripts/verify.sh            # 校验
```

运行时目录由配置与私有层合成：

```sh
sh scripts/render.sh <私有层目录> <目标目录>
```

macOS 再把 `~/Library/Rime` 指向目标目录；Windows 用 `%APPDATA%\Rime`，Trime 用 `files/rime`。

私有层按仓库路径镜像：`cn_dicts/chars/custom.dict.yaml`、`cn_dicts/words/custom/`、`en_dicts/custom/`、`phrases/`、`lua/cold_word_drop/*_words.lua`、`zh-moqi.gram`（按 `upstream.lock` 下载并核对 sha256）。macOS/Windows 由 dotfiles 的字体单元安装 `JBWenKaiNF-SemiBold.ttf`；Trime 的字体放私有层 `fonts/`（同一文件）。

## 目录

| 路径 | 说明 |
| --- | --- |
| `*.schema.yaml`、`default.yaml`、`lua/`、`opencc/`、`symbols_*.yaml` | 上游基线（只保留 4 个方案），升级时手工 diff |
| `rime_ice.dict.yaml`、`melt_eng.dict.yaml` | 词库路径适配 |
| `*.custom.yaml` | 本地改动 |
| `squirrel.yaml`、`weasel.yaml`、`trime.yaml` | 各端 UI（`trime.yaml` 修改自 Trime 自带主题） |
| `upstream.lock`、`scripts/` | 版本锁定、词库生成、渲染与校验 |

## 常用命令

```sh
python3 scripts/fetch-dicts.py --check  # 检查词库
sh scripts/render.sh ~/rime-local ~/rime-runtime
sh scripts/verify.sh                    # 校验内容
sh scripts/verify.sh --build            # 校验并构建（要求 ~/Library/Rime 指向构建目标）
sh scripts/sync.sh ice                  # 更新雾凇 lock + 词库
sh scripts/sync.sh frost                # 更新白霜 lock + 词库
```

`Squirrel --build` 以当前目录为构建目录，`verify.sh` 会先进入目标目录再构建。`sync.sh` 不改 schema、`lua/`、`opencc/`；升级这些文件先看上游 diff 再手动搬。

## 许可证

GPL-3.0，见 `LICENSE`。基于 [iDvel/rime-ice](https://github.com/iDvel/rime-ice) 与 [gaboolic/rime-frost](https://github.com/gaboolic/rime-frost)（均为 GPL-3.0；五笔画码表源自 [rime/rime-stroke](https://github.com/rime/rime-stroke)，LGPL-3.0）。`trime.yaml` 修改自 Trime 自带的 `tongwenfeng.trime.yaml`（Rime community，GPL-3.0-or-later）。墨奇 `zh-moqi.gram` 无许可证，不再分发。
