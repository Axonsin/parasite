# Parasite 文档索引

当前版本：模块 v0.13.0 / App 0.7.1+8（API 4）。接口与行为以 `reference/` 为准，构建/安装以 `guides/` 为准，历史结论看 `reports/`。

文档语言：根 `README` 与 `reference/CLI.md` 提供英文（默认）、中文、日文三个版本，其余文档保持中文。

## 当前参考（reference/）

| 文档 | 内容 |
| :--- | :--- |
| [MODULE.md](reference/MODULE.md) | 模块目录、目标管理、API、配置与附加行为 |
| [APP.md](reference/APP.md) | App 使用、权限、导出与请求通道 |
| [API_4.md](reference/API_4.md) | 捕获身份与存储、命令、agent 文件协议、日志目录、安装修复 |
| [CLI.md](reference/CLI.md) | `rdoc.sh` 命令索引、常用流程与退出约定（英文，默认） |
| [CLI.zh-CN.md](reference/CLI.zh-CN.md) | 上一行的中文版本 |
| [CLI.ja.md](reference/CLI.ja.md) | 上一行的日文版本 |
| [LAYER_SOURCES.md](reference/LAYER_SOURCES.md) | bundled / extended 捕获层来源与能力矩阵 |
| [LIVE_TARGET_CONTROL.md](reference/LIVE_TARGET_CONTROL.md) | 悬浮窗持续连接、实例选择与协议 9 |
| [REALTIME_CONTROL.md](reference/REALTIME_CONTROL.md) | 实时请求通道、broker 与回执 |
| [REPAIR_INSTALL.md](reference/REPAIR_INSTALL.md) | Play 增量安装与 PairIP 的安装修复 |

## 构建与安装（guides/）

| 文档 | 内容 |
| :--- | :--- |
| [BUILD.md](guides/BUILD.md) | App、模块 ZIP、捕获层 SO、原生工具、版本提升与产物校验 |
| [INSTALL.md](guides/INSTALL.md) | 真机安装、升级/热更新、安装修复、卸载与回滚 |
| [RUNBOOK.md](guides/RUNBOOK.md) | 从 `.so` 入盘到截帧的完整链路、属性门控与历史排查 |
| [LIMA_BUILD_2026-10-02.md](guides/LIMA_BUILD_2026-10-02.md) | Lima + Rosetta 构建环境与真机验收（2026-10-02 历史快照） |

## 游戏适配（games/）

按游戏分子目录，入口与结论汇总见 [games/README.md](games/README.md)。

| 游戏 | 文档 |
| :--- | :--- |
| 明日方舟：终末地 | [endfield/](games/endfield/) |
| 绝区零 | [zzz/](games/zzz/) |
| GFL2 | [gfl2/](games/gfl2/) |
| 碧蓝航线 | [azurlane/](games/azurlane/) |
| 异环 NTE | [nte/](games/nte/) |

## 版本与开发记录（reports/）

带日期的验收与功能开发记录，内容保持当时状态，不再回填后续结论。

| 文档 | 内容 |
| :--- | :--- |
| [VALIDATION_0.5.0.md](reports/VALIDATION_0.5.0.md) | 首个交付版本的安装包、哈希与实测矩阵 |
| [VALIDATION_0.7.0.md](reports/VALIDATION_0.7.0.md) | API 4 与产物归集的逐项验收 |
| [VALIDATION_0.10.0.md](reports/VALIDATION_0.10.0.md) | 实时控制、并发与回滚验收 |
| [ABOUT_VALIDATION_2026-10-02.md](reports/ABOUT_VALIDATION_2026-10-02.md) | 关于页、诊断与构建来源核验 |
| [COMPAT_SETTINGS_2026-10-03.md](reports/COMPAT_SETTINGS_2026-10-03.md) | 按目标兼容设置与实机部署 |
| [CAPTURES_TIMELINE_2026-10-04.md](reports/CAPTURES_TIMELINE_2026-10-04.md) | 产物与导出合并时间线 |
| [COLLECTION_2026-10-04.md](reports/COLLECTION_2026-10-04.md) | 截帧产物统一归集 |

## 活跃交接

| 文档 | 内容 |
| :--- | :--- |
| [TODO.md](TODO.md) | 当前待办、设备状态与维护入口 |

## 新增文档放哪里

- 当前有效的接口、行为、配置 → `reference/`
- 操作步骤、构建/部署环境 → `guides/`
- 带日期的一次性验收或功能开发记录 → `reports/`
- 针对具体游戏的适配、排障、审计 → `games/<game>/`，并更新 [games/README.md](games/README.md)

命名沿用 `UPPER_SNAKE`；带日期的记录用 `_YYYY-MM-DD` 结尾。

多语言文档沿用原文件名加语言后缀（如 `CLI.zh-CN.md`、`CLI.ja.md`），英文默认版本使用原文件名。
