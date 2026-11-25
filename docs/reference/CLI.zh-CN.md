[English](CLI.md) · **[中文](CLI.zh-CN.md)** · [日本語](CLI.ja.md)

# Parasite CLI 参考

`rdoc.sh` 是模块的设备端命令入口。WebUI、action 菜单、App 的 root agent 和 PC 侧脚本最终都调用它；本文是命令索引，完整参数、返回字段和状态机以各 reference 文档为准。

## 调用方式

设备需要 root，模块需已安装：

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# 从 PC
adb shell su -c "sh $SH status"

# 设备终端
su -c "sh $SH status"
```

配置在 `/data/adb/parasite/config.sh`，不在模块目录内，升级模块不会重置。

约定：

- 退出码 `0` 表示成功；非零表示失败，通常同时输出 `ERROR:` 或 `usage:`。
- `status`、`health`、`overview`、`about`、`control`、`trigger`、`layer`、`target`、`capture list/sync/export-*`、`repair` 以 JSON 为主；`arm`、`disarm`、`launch`、`set`、`agent` 等输出人类可读文本。
- App 使用 API 4 的参数数组和请求 UUID，不解析本文中的人类可读输出。

## 状态与诊断

| 命令 | 用途 | 详情 |
| :--- | :--- | :--- |
| `status` | 完整状态快照：目标、附加状态、层、产物、agent、health | [API_4.md](API_4.md) |
| `health` | 聚合健康检查 JSON，供脚本和卡片共用 | 本文「模块健康」 |
| `card` | 刷新模块面板的 `status: <health> · <attach>` / `target: <pkg>` 两行描述 | 本文「模块健康」 |
| `overview` | 轻量状态，不计算 SO 哈希、不枚举产物 | [MODULE.md](MODULE.md) |
| `about` | 只读模块、环境和构建记录 | [MODULE.md](MODULE.md) |
| `diagnostics [--app-summary-base64 <摘要>]` | 生成诊断包到 `/sdcard/Download/rdoc_diag_*.txt` | [MODULE.md](MODULE.md) |
| `log [N]` | 最近 N 行 runtime 日志（默认 60，最大 2000） | [REALTIME_CONTROL.md](REALTIME_CONTROL.md) |
| `captures [N]` | 列出目标目录和归集目录的最近 RDC（默认 20） | [API_4.md](API_4.md) |

## 模块健康

`rdoc.sh health` 输出聚合结果，`rdoc.sh card` 用同一结果刷新模块面板：

```json
{"state":"running","reason":"","checks":{"enabled":true,"agent":true,"api":true,"version":true,"layer":true,"target":true}}
```

| 条件 | `state` | 卡片文本 |
| :--- | :--- | :--- |
| 模块被禁用或标记删除 | `not_running` | `Not running` |
| agent 未运行，且 `agent=0` 或存在 `agent.stopped` | `not_running` | `Not running` |
| agent 未运行，但配置 `agent=1` 且没有 stop 标记 | `problems` | `❌ meet some problems` |
| API、版本、层或目标检查失败 | `problems` | `❌ meet some problems` |
| 全部通过 | `running` | `✅ success running` |

卡片固定两行：

```text
status: ✅ success running · ⚪ Not attached
target: com.Sunborn.SnqxExilium
```

附加状态单独保留为 `✅ Attached` / `⚪ Not attached`。模块被 KSU 禁用后不会执行 `service.sh`，卡片无法自我更新；此时以管理器的启用开关为准。如果禁用时 agent 仍存活，维护循环会在 30 秒内检测到 `disable` 标记并写入 `Not running`。

## 目标管理

| 命令 | 用途 |
| :--- | :--- |
| `target use PKG` | 必要时登记目标并设为当前目标，附加期间拒绝修改 |
| `target-add PKG` | 追加目标；已存在时直接返回 |
| `select-target PKG` | 设置当前目标 `active_target` |
| `target-remove PKG` | 移除目标；至少保留一个 |
| `packages` | 列出设备上的第三方应用包名 |

目标列表和 `active_target` 保存在 `/data/adb/parasite/config.sh`。附加期间禁止修改目标。

## 附加、启动、截帧

| 命令 | 用途 |
| :--- | :--- |
| `arm [PKG...]` | 部署层并设置捕获属性；不带参数时只附加当前目标 |
| `disarm [PKG...]` | 解除附加并清理属性/settings；不带参数时清理全部已配置目标 |
| `control arm` / `control disarm` | 与 `arm` / `disarm` 相同，但在 JSON 响应里返回实际状态 |
| `control state` | 只读轻量附加状态 |
| `launch` | 按当前目标启动应用（可用 `launch-set` 覆盖 Activity） |
| `launch-info [PKG]` | 查询默认/覆盖/实际 Activity |
| `launch-set PKG ACTIVITY [EXTRA_ARGS] [0\|1]` | 设置当前目标的启动 Activity 和额外 `am start` 参数 |
| `trigger [FRAMES] [auto\|socket\|prop]` | 请求截帧，帧数 1–10，默认 1 / auto |
| `overlay on\|off\|unset` | 设置层内文字开关，需要 bundled 层的 overlay 能力 |
| `action` | action 菜单的切换逻辑：已附加则解除，否则附加 |

附加要求目标存在 `lib/arm64` 且不是 Play 流式安装；失败会输出 `install_incremental`、`libdir_unwritable` 等错误码。`trigger` 要求目标正在运行并持续出帧。详见 [MODULE.md](MODULE.md)。

## 实时目标控制

| 命令 | 用途 |
| :--- | :--- |
| `target list` | 枚举当前目标进程的 `@renderdoc_38920..38927` socket |
| `target status` | 读取连接快照 |
| `target query REQUEST_UUID` | 查询实时请求结果 |
| `target connect PID START_TIME PORT [OWNER] [TAKEOVER]` | 连接指定进程 |
| `target cycle SESSION` | 切换窗口 |
| `target trigger SESSION [FRAMES]` | 在已连接会话上截帧 |
| `target release SESSION` | 释放会话 |

实时连接要求协议 9，绑定当前会话，失败不会回退到全局属性触发。详见 [LIVE_TARGET_CONTROL.md](LIVE_TARGET_CONTROL.md) 和 [REALTIME_CONTROL.md](REALTIME_CONTROL.md)。

## 产物与导出

| 命令 | 用途 |
| :--- | :--- |
| `collect [full\|quick] [预算秒]` | 把完成的 RDC 归集到控制端媒体目录 |
| `capture list` | 列出产物索引 |
| `capture show ID` | 返回单个产物的 JSON 并复核文件身份 |
| `capture path ID` | 输出经核验的产物路径 |
| `capture sync` | 同步产物索引；实时服务就绪时走后台任务 |
| `capture sync-start` / `capture sync-status UUID` | 后台同步的提交与查询 |
| `capture delete ID` | 删除单个产物 |
| `capture delete-all --all` / `capture delete-all PKG` | 删除全部或指定包的产物 |
| `capture thumbnail ID APP_PRIVATE_OUTPUT` | 生成 JPEG 缩略图 |
| `capture export ID` | CLI 公共异步导出，返回 job 与 output |
| `capture export-start ID APP_PRIVATE_OUTPUT JOB_ID` | App 私有暂存的异步导出 |
| `capture export-status JOB_ID` / `capture export-cancel JOB_ID` | 查询或取消导出 |
| `capture cleanup` | 清理超过 7 天的终态导出任务 |

产物身份以持久化 `capture_id` 为准。缩略图和 App `export-start` 输出必须是 App 私有 `captures` 目录下已存在的普通文件。

CLI `capture export ID` 输出到 `/sdcard/Download/RDCParasite/`，自动返回 `job` 和 `output`。同名文件改用带 capture ID 的名称，仍冲突则返回 `export_exists`，不会覆盖。终态包含 `path` 和 `sha256`；取消或失败仅清理本次临时文件，原始 RDC 保留。详见 [API_4.md](API_4.md)。

## 捕获层

| 命令 | 用途 |
| :--- | :--- |
| `layer scan` | 扫描设备上的 extended 候选层 |
| `layer status` | 查看当前来源、能力与实际部署 |
| `layer select bundled` | 使用模块内置层 |
| `layer select extended [PACKAGE]` | 使用设备安装的 RenderDocCmd 层 |
| `layer-logs` | 手动清理超过 `layer_log_keep` 天的层日志 |

切换来源前必须解除全部附加、退出目标和连接。详见 [LAYER_SOURCES.md](LAYER_SOURCES.md)。

## Agent

| 命令 | 用途 |
| :--- | :--- |
| `agent start` | 启动 root 侧 agent |
| `agent stop` | 停止 agent 及其管理的 worker |
| `agent status` | 查看 agent 实际进程状态 |

App 不直接调用 `su`，所有特权操作都通过 agent 的私有文件请求通道。详见 [APP.md](APP.md)。

## 配置

| 命令 | 用途 |
| :--- | :--- |
| `set <key> <value>` | 修改 `config.sh` 中的配置 |
| `set launch_activity ''` | 恢复当前目标的自动启动入口 |
| `compat-set PKG hook_policy auto\|legacy` | 按目标设置 Hook 策略 |
| `compat-set PKG deployment_name parasite\|original\|khronos\|random` | 按目标设置投送名称 |
| `compat-set PKG frida_preload LIB.so` | 在加载 Frida gadget 前预加载一个目标库（空值清除） |
| `compat-set PKG frida_rename 0\|1` | 改名目标进程内 Frida 的线程（默认 1） |
| `compat-set PKG frida_unhook 秒数` | gadget 加载后这段时间内持续还原 libc.so / linker64 里的 Frida hook，0-600（默认 0） |

可设置的键：`targets`、`active_target`、`settings_gate`、`force_debuggable`、`trigger_wait`、`trigger_mode`、`agent`、`collect`、`layer_log_keep`、`overlay`、`launch_activity`。默认值和取值范围见 [MODULE.md](MODULE.md) 的配置表。

## 安装修复

| 命令 | 用途 |
| :--- | :--- |
| `repair start PKG` | 预检并启动 Play 增量安装 / PairIP 修复 |
| `repair status [JOB]` | 查询任务；无 JOB 时取最近任务 |
| `repair cancel JOB` | 在阶段边界取消 |
| `repair cleanup` | 清理 7 天前的终态任务 |

修复完成不会自动附加。状态机、错误码和回滚边界见 [REPAIR_INSTALL.md](REPAIR_INSTALL.md)。

## 常用流程

`help`、`help target` 和 `help capture` 可在设备上查看命令摘要。首次选择新目标时，`target use` 会在同一锁定操作中完成登记与选择；已有目标也可继续使用 `target-add` 和 `select-target` 分步操作。

附加、启动、截一帧、同步并导出：

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"
su -c "sh $SH trigger 1 auto"
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"
su -c "sh $SH disarm"
```

实时连接后截帧：

```sh
su -c "sh $SH target list"
su -c "sh $SH target connect <PID> <START_TIME> <PORT>"
su -c "sh $SH target trigger <SESSION> 1"
su -c "sh $SH target release <SESSION>"
```

安装修复：

```sh
su -c "sh $SH repair start com.example.game"
su -c "sh $SH repair status"
# 完成后手动重新附加
su -c "sh $SH arm"
```

## 注意

- `arm` 默认只附加当前目标；`disarm` 默认清理全部已配置目标，两者范围不同。
- `trigger` 的 `auto` 优先 socket；只有 socket 未产出且层支持属性时才回退 `debug.rdoc.capturenow`。
- 目标必须持续出帧；加载、暂停或冻结时不会立即产生捕获。
- 旧的 `capture delete PACKAGE media NAME.rdc` 一类按路径传参的写法属于 API 3 历史，当前以 `capture_id` 为准。
