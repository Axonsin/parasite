# Parasite API 4：捕获身份、协议与存储

> 接口与协议参考。模块、App、WebUI 和本地工具必须同步更新。App 仅允许 API 4 的操作；旧模块只可读取状态确认版本。构建见 [BUILD.md](../guides/BUILD.md)，安装与回滚见 [INSTALL.md](../guides/INSTALL.md)。

## 捕获身份和存储

每个文件使用持久化 32 位十六进制 `capture_id`。归集不会改变 ID，同路径文件被替换会取得新 ID。归集目录为 `/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc`，索引为隐藏 `.parasite-index`。文件保留原名；重名增加 `--<完整ID>.rdc`，相同内容也保留。已归集文件只补索引，无法确定来源时记录 `legacy`，无法确定包名时界面显示来源未知。移动前写入 journal，启动恢复中断步骤。

`status`、`overview` 均只读。新文件由 agent 启动/周期同步、截帧结束或显式 `capture sync` 注册；`collect quick` / `collect full [秒]` 归集。扫描覆盖已移除目标的原始目录，操作 ID 不依赖目标仍在配置中。

`status` 新增 `health` 对象：`state` 为 `running` / `problems` / `not_running`，`reason` 为首个失败原因，`checks` 给出 `enabled/agent/api/version/layer/target` 布尔值。`rdoc.sh health` 返回同一对象；`overview` 不包含 health，保持轻量。详见 [CLI.md](CLI.md) 的「模块健康」。

## 操作命令

命令索引与常用流程见 [CLI.md](CLI.md)。设备 root 前缀：`sh /data/adb/modules/parasite/bin/rdoc.sh`。

| 操作 | 命令 |
| --- | --- |
| 只读完整状态 | `status` |
| 查询单个产物 / 已核验路径 | `capture show ID` / `capture path ID` |
| 目录同步 | `capture sync` |
| 删除唯一文件 | `capture delete ID` |
| 删除全部/按应用删除 | `capture delete-all --all` / `capture delete-all PACKAGE` |
| 缩略图 | `capture thumbnail ID EXISTING_PRIVATE_OUTPUT` |
| CLI 公共导出 | `capture export ID` |
| App 私有导出 | `capture export-start ID EXISTING_PRIVATE_OUTPUT JOB_ID` |
| 查询/取消导出 | `capture export-status JOB_ID` / `capture export-cancel JOB_ID` |

全部删除返回 `deleted`、`failed` ID 数组；部分失败返回非零退出码。缩略图和 App 的 `export-start` 输出只能是 App 私有 captures 目录下已有的非符号链接文件。导出持续持有文件描述符占用锁，覆盖复制、源属性复核和两端 SHA-256；被占用文件不能删除、暂不归集。进程退出释放锁，查询可恢复死亡 worker 的错误状态。

CLI 的 `capture export ID` 自动生成 job，输出到 `/sdcard/Download/RDCParasite/`，提交时返回 `job` 和 `output`。默认沿用产物名；同名时改用 `--<capture_id>.rdc`，仍冲突则以 `export_exists` 失败，不覆盖已有文件。worker 以独占、拒绝符号链接的临时文件复制，校验完成后设置普通可读权限并触发媒体扫描（具体 owner/mode 由 Android/FUSE 映射）；终态包含 `path` 和 `sha256`。取消或失败只清理本轮临时文件，原始 RDC 和已有导出均保留。该新增命令不改变 App 的 `export-start` 参数、幂等语义或 MediaStore 发布流程。

## Agent 文件协议

请求每行依次为 token、`@protocol=4`、`@request=<UUID>`、命令、参数（可为空）。响应依次为 token、相同协议和请求 ID、退出码、输出。请求/响应使用原子替换。仅旧格式 `status` 可做版本探测；其他旧格式操作返回升级错误。新 App 不回退到旧变更协议。超时后已提交操作不自动重发，必须先重新探测状态。

App、悬浮窗及 WebUI 使用总截止时间，包含排队：socket 截帧为 `trigger_wait + 30` 秒，auto 另加 `min(trigger_wait, 30)` 秒（socket 未产出后的属性回退预算）。原生工具匹配现有 RenderDoc 1.46 / socket 协议 9；捕获 SO 没有修改。

## 升级、清理及回滚

升级、卸载与回滚的完整步骤见 [INSTALL.md](../guides/INSTALL.md)。升级前停止旧 agent/App/任务并完整备份。历史导出仅在包名、来源、文件名、大小和时间唯一匹配时补充 ID；歧义记录保留，重试须重新选择。未完成旧任务显示升级中止，已发布文件保持不变。

锁使用内核 flock 和显式继承的描述符；缺少 ROM flock 时使用 `rdoc-trigger --lock-fd`。附加使用部署及属性/settings journal，失败恢复先前部署；解除失败保留剩余真实状态并允许重试。卸载先停止接单/agent/worker，再解除部署，失败保留管理状态。卸载 App 本身会由 Android 删除应用所属 media 目录，卸载前须备份。

缩略图按最近使用时间限制到 256 MiB。仅终态超过 7 天且没有活跃 worker/App 引用的 Root 任务可自动清理；不自动删除 RDC、Download 文件或 App 导出历史。

`scripts/backup_captures.py` 不调用旧 status，独立枚举全部 media/data/归集文件，按身份分别保存，检查清单数量和两端哈希，遗漏/变化/校验失败退出失败，空目录报告 BACKUP_EMPTY。

发布验证读取 `module.prop`、`pubspec.yaml` 和实际 API；旧验证脚本保留在 `scripts/archive/v0.5.0/`。当前入口为 `scripts/validate_release.py --exercise --real-capture`，支持 `--device` / `--output` 等参数。回滚入口为 `scripts/rollback_release.py --check` / `--apply`；回滚 APK 必须使用原签名，且 versionCode 不低于当前安装版本，具体基线由本次发布包决定。设备、原始文件和 archive 必须保持可访问。

## 捕获层来源

`layer scan|status|select` 管理来源选择；来源切换需先解除附加。详情见 [LAYER_SOURCES.md](LAYER_SOURCES.md)。

## 日志目录

四类日志（agent / collect / control / runtime）落盘在 App 可见的 `Android/media/com.rdcparasite.console/files/logs/`（写入走 `/data/media/0` lower 路径，0755/0644，免 root 可读；存储不可用窗口回退到模块数据目录 logs/）；status / overview 的 `module` 对象与 about 的 `module_details` 新增 `log_dir`（/sdcard 视图路径）。

## 安装修复

API 4 增加 `capabilities.repair_install`、`repair start|status|cancel|cleanup` 命令族，status 的 targets[] 与 overview 的 active target 新增 `install` 探测对象（fs / installer / pairip）；arm 对增量安装目录快速失败并输出 `install_incremental` 错误码。协议、状态机与回滚边界见 [REPAIR_INSTALL.md](REPAIR_INSTALL.md)。
