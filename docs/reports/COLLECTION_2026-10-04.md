> 当前 v0.7.0 / API 4 行为与接口见 [API_4.md](../reference/API_4.md)。以下保留旧版本说明；文件身份、协议、锁与删除规则以 API 4 为准。

# 截帧产物统一归集（2026-10-04）

## 目标

截帧产物此前散落在每个目标游戏自己的 `Android/media/<游戏包名>/files/RenderDoc/`，产物页与管理都很分散。改为：模块在抓帧完成后由 root 把 `.rdc` 从游戏目录移动到控制端自己的 `Android/media/com.rdcparasite.console/files/RenderDoc/` 统一存放。注入层 `.so`、`rdoc-capture`、`rdoc-trigger` 均未改动——游戏进程受 scoped storage 限制只能写自己的目录，这个物理落点不变，归集是完成后的 root 侧搬运。

## 实现

### 模块端（shell 脚本）

- `bin/rdoc-files.sh` 新增归集器：
  - `collect_pending [quick|full] [budget_s]`：quick 只搬 mtime 超过 60 秒的文件（无 sleep，挂在 status 与 agent 周期上，不会与 trigger 的"新产物出现"判定竞争）；full 额外等待文件大小稳定（1 秒间隔两次采样相等，预算默认 30s），挂在 trigger 成功后与手动命令上。
  - 移动优先走 lower fs（`/data/media/0`）同分区 rename（任意大小瞬时完成），失败回退 FUSE 视图 `/sdcard` 路径；同名冲突保留较新副本；移动成功后 best-effort 触发一次 MediaStore 卷扫描。
  - `parse_capture_pkg`：从 RenderDoc 命名 `<包名>_<日期>_<时间>_frame<N>.rdc` 前缀解析回目标包名，产物协议字段（package/origin）不变。
  - `capture_path` 解析顺序改为 **归集目录 → 目标 media → 目标 data**，删除/缩略图/导出/重试导出继续可用；包名校验只做字符合法性，不要求在目标列表内（时间线会展示后续移除配置的目标的产物）。
  - 新命令 `rdoc.sh collect [full|quick] [budget_s]`（入 operation.lock 锁清单）。
- `bin/rdoc.sh`：新增配置 `collect`（默认 `1`，`set collect 0` 整体停用即回到旧行为）；`cmd_status` 枚举前 quick 归集（输出重定向到 `$DATADIR/collect.log`，status 保持纯 JSON）并追加归集目录枚举；`cmd_captures`/`cmd_delete`（含 delete-all 按包名清理归集目录）同步覆盖；`cmd_trigger` 成功后 full 归集（预算 10s，未稳定留给 sweep）。
- `bin/rdoc-agent.sh`：主循环每 ~15 秒跑一次 quick 归集，覆盖 PC 侧触发/无触发的产物。
- `customize.sh`：默认 config 增加 `collect=1` 注释行；`module.prop` 升 v0.6.0（versionCode 6）。

### App 端

- `ModuleChannel.kt` 分享白名单正则天然覆盖归集目录（包名段为通配 `[A-Za-z0-9_.]+`），仅补注释；`file_paths.xml` 的 `external-path Android/media/` 已覆盖 FileProvider，无需改动。
- `pages.dart`：删除全部确认文案改为"目标应用目录与归集目录"；足迹提示改为"产物归集到 Parasite 自己的 Android/media/<包名>/files/RenderDoc"。

### 测试

- 新增 `scripts/test_capture_collect.py`（9 项）：quick/full 判定、增长中文件 pending、collect=0 旁路、删除/按包 delete-all、导出读取归集副本、重名保留较新、无法解析包名兜底空串。通过临时树内 patch `/sdcard` 与 `/data/media/0` 前缀实现全流程真 shell 运行。
- 回归：`test_overview` / `test_compat_status` / `test_layer_deployment` / `test_about`（versionCode 断言随 v0.6.0 更新）/ `test_agent_protocol` / `test_launch_profiles` 全部通过；`test_webui_control.cjs` 12 项通过；`flutter analyze` 无问题，`flutter test` 63 项通过。

## 实机验收（HA29QMVJ，Android 15）

部署：App `adb install -r` 覆盖安装；模块按 docs/reference/MODULE.md 规程热更新（备份 `module-v0.5-bin-backup-20261004` → 停 agent → 推送 rdoc.sh / rdoc-files.sh / rdoc-agent.sh / module.prop → sha256 校验 → 启 agent），免重启。

| 项目 | 结果 |
|---|---|
| 存量迁移 | `rdoc.sh collect full` 一次归集 **37 个产物 ≈ 14 GB**（碧蓝航线 2、IO 卡拉彼丘 25、终末地 5、绝区零 5，含 732 MB 大文件），全部同分区 rename 瞬时完成；游戏目录只剩 `RenderDoc_app_*.log`（按设计保留） |
| status 枚举 | 37 条全部来自归集目录，`package` 解析正确（4 个游戏各自归组），`origin=media`，config 回显 `collect:1` |
| 触发归集 | 附加碧蓝航线并启动，`trigger 1` 输出 `CAPTURE`（游戏目录落点）后紧跟 `COLLECT`（归集目录），frame371（46 MB）只出现在归集目录，游戏目录无 `.rdc` 残留 |
| 缩略图 | `rdoc-capture thumbnail` 对归集目录产物生成 320×200 JPG；App 产物页新产物缩略图正常渲染 |
| 导出 | 模拟 App 的 `capture export-start`（源在归集目录）：worker 校验 SHA-256 一致，`state=done`，48609483 字节完整 |
| 删除 | `capture delete` 命中归集目录；`capture delete-all <包名>` 清掉该包归集副本与游戏目录残留，其他包产物完好（用合成包名验证，未触碰真实数据） |
| 开关 | `set collect 0` 后新产物留在游戏目录（兜底枚举仍可见）；`set collect 1` 后 status 即归集 |
| agent 周期 sweep | 放置超 1 分钟的产物，不做任何请求，25 秒内被 agent 自动归集（collect.log 有记录） |
| App 产物页 | 覆盖安装后刷新：统计卡"3 个产物 · 共 0.12 GB"按当前目标过滤正确，新旧行为兼容 |

## 已知边界

- 归集目录属于控制端应用：**App 卸载时 `Android/media/com.rdcparasite.console/` 会被系统一并删除**（已确认接受）。导出到 `Download/RDCParasite` 的副本不受影响。
- 层日志 `RenderDoc_app_*.log` 被游戏进程持有 fd，仍留在各游戏目录（compat_status 运行时状态读取不受影响）。
- `collect=0` 可随时整体停用，行为与 v0.5 完全一致。
