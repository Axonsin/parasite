# Parasite 交接与待办

历史 P0–P4 与真机验证记录见 [VALIDATION_0.5.0.md](reports/VALIDATION_0.5.0.md)；当前版本、构建与安装以源码和 [BUILD.md](guides/BUILD.md)、[INSTALL.md](guides/INSTALL.md) 为准。帧生成按约定保持禁用。

## 核心洩漏與低 fork 修正（2026-10-13）

- [x] 將行程出生時間檢查改為 shell 直接讀取 `/proc/PID/stat`；支援的 shell 直接讀取 NUL 分隔 cmdline，保留前後出生時間核對以防 PID 重用。
- [x] 維護掃描沿用 30 秒週期，合併重複的 `catalog_sync` 與索引發布；成功收集後才發布同步完成結果。cleanup 不再無條件觸發索引重建。
- [x] 減少索引路徑的 basename、空值 base64 解碼與不必要的欄位解碼；歷史 metadata、鎖定與搬移日誌仍保留。普通 ASCII JSON 字串走快速路徑，特殊字元沿用原編碼。
- 離線驗證：WSL Ubuntu 執行 `test_low_fork`、`test_maintenance_worker`、`test_capture_collect`、`test_api4_regressions`、`test_agent_protocol`、`test_daily_logs`、`test_capture_notifications`、`test_property_capture_receipt`，unittest 回報 `Ran 50 tests / OK (skipped=1)`；通知測試類別因缺少 Gradle Kotlin compiler cache 跳過。當時 Android mksh 與實機效能尚未驗證，後續結果見下；核心存量記憶體不會因本修正自動回收。
- [x] 實機部署 `27a2a26` 的四個腳本；Android sh 語法檢查、部署 SHA-256、agent 停止／啟動、API 4 狀態、手動同步均通過。即時狀態與索引快取的 20 個 capture ID 一致；配置 SHA-256 前後一致，未主動觸發捕獲或刪除捕獲檔。
- 實測：同一重啟後設備，全系統約 90 秒取樣，fork 193.85 → 70.60 次/秒（降低 63.58%）；kmalloc-256 活躍物件增長 194.07 → 71.40 個/秒（降低 63.21%）。取樣包含其他系統活動及量測開銷，非 Parasite 獨立歸因；核心仍累積，不能宣稱已治本。原始記錄：`local/low-fork-verification/deployment.json`。
- [ ] 尚未覆蓋：App GUI、新增捕獲的實機端到端收集／通知、長時間穩定性。本輪只對既有索引與 CLI／快取執行驗證。
- [ ] **TODO(KERNEL-SCX-FORK-LEAK)**：本次僅降低 Parasite 產生子行程的負擔，沒有修復 kernel。先前短時追蹤顯示 `scx_pre_fork` 的 256-byte 配置在觀測期間未釋放，累積物件數與 fork 數接近；仍需核心維護者確認確切缺陷並驗證修復。不要將短時速率外推成確定的耗盡時間。
- [ ] 更換／修復核心後，以重複 fork/exit、延遲回收等待及長時間 slab 觀測確認不再累積；確認後刪除程式碼中的 `TODO(KERNEL-SCX-FORK-LEAK)` 註記。一般效能改善仍應保留，不要一併回退。

## 本轮完成

- P0：App、悬浮窗、日志和状态请求共用公平队列；原子提交、token / 请求 ID 校验、超时不重发。实测悬浮窗按钮、游戏前台截帧及持续出帧。旧证据“agent 未收到 trigger”不能证明触摸穿透；目前不需要改为抢焦点窗口。
- P1：设置状态回显、完整 / 相对 Activity、目标选择、来源隔离删除、安全 SO 导入、筛选后的日志与诊断导出。错误 ELF、架构、非层 SO 和附加中替换均被拒绝，原文件哈希不变。
- P2：Android 13+ 通知权限查询 / 首次请求 / 设置入口；拒绝后不重复请求，前台悬浮窗仍可运行。通知渠道关闭也能检测。
- P3：本地 RDC JPEG 缩略图；可取消、持久化、大小与 SHA-256 校验的前台导出；MediaStore Download/RDCParasite 发布和 content URI 分享。目标列表与 active_target；WebUI agent 启停 / 开机开关；action 音量键菜单。
- P4：历史及本轮新 RDC 的设备端完整回放（动作执行、纹理读回、PNG 输出）；当前层 / 符号哈希与 Build ID 已对齐。optical-flow 和 stale-handle 的关联 TODO 已保留。
- 后续 UI 修复：App / WebUI 附加与解除高亮跟随实际状态，点击立即显示处理中；控制响应直接返回状态，移除 App 重复 status 查询并拒绝迟到快照回退。实机 App 请求到响应约 0.5 秒，根命令约 0.6 秒，失败状态与旧模块回退有回归测试。
- 目标选择器修复：每次打开重新查询启动应用，移除首次受限列表的永久缓存；读取失败显示错误，原生查询记录数量。实机同一进程重复读取 45 个应用，名称 / 包名搜索通过，不新增完整应用查询权限。
- 终末地捕获修复：补上 `vkGetInstanceProcAddr(NULL, ...)` 路径，Unity 渲染实例实际注入，层 overlay 和 App 按钮截帧通过；终末地 / 异环新 RDC 均完成绘制、纹理读回和 PNG 验证。新 SO 与模块 ZIP 已同步，详情见 [TARGET_ENDFIELD_2026-09-30.md](games/endfield/TARGET_ENDFIELD_2026-09-30.md)。
- 交付（v0.5.0 历史）：模块 v0.5.0 / API 3、App 0.2.0+2、匹配 ARM64 工具。当时 APK 为 `parasite.apk`，使用原 release keystore 覆盖安装。`local/release-parasite/` 和 `local/release-v0.5.0/` 是 v0.5.0 快照，不是当前安装包；当前产物以本次构建为准。

## 数据与设备

- PC 备份：`E:\Download\RDCParasite\20260930-implementation\`。manifest 记录来源、大小、时间和两端 SHA-256；原 21 份游戏 RDC、本轮新 1 份、第二目标的 2 份测试 RDC 均校验成功。
- 删除测试只删除上述两份已备份 fixture；游戏目录的 22 份 RDC 保留。已发布到 Download 的导出文件也保留。
- 测试结束恢复原 config，解除附加，停止游戏 / App 测试服务；root agent 恢复为测试前的运行状态。最终设备状态以验证报告及 `local/final-status.json` 为准。
- 上一条是 P0–P4 收尾状态。后续应用列表修复开始时已附加，结束保留该状态、当前目标和原配置；本轮范围与状态见 `app-picker-validation.json`，先前完整验收保留在 `prior-full-audit.json`。
- 终末地修复收尾保留本轮开始时的终末地配置和已附加状态，停止两个测试游戏，agent 保持 PID 13773。原 22 份异环 RDC、两份新增终末地 RDC 和一份异环回归 RDC 均保留；新增备份在 `E:\Download\RDCParasite\20260930-endfield`。
- 模块旧版本备份保留在设备 `/data/adb/parasite/module-v0.4-backup`。

## 后续范围

1. 帧生成恢复不属于本轮：需要完整 optical-flow wrapper、句柄转换、序列化 / 回放与 SDK 非法清理的根治。不得仅去掉严格句柄守卫或透传未知 optical-flow 扩展。
2. Android 8–9 的系统文件保存器和 URI 持久授权已实现；当前只有 Android 15 实机，旧系统仍需另机验收。
3. ENOSPC 已用 `/dev/full` 注入验证原生复制失败；没有填满用户设备。完整回放仅覆盖本报告的两份 Vulkan / Adreno RDC。
4. 后续改捕获层时，重新构建匹配工具，并重算 SO / 符号 / 工具哈希与 Build ID，不能混用工具和其它 RenderDoc API 版本。

## 维护入口

- [BUILD.md](guides/BUILD.md)：构建 App、模块 ZIP、捕获层与原生工具。
- [INSTALL.md](guides/INSTALL.md)：安装、升级/热更新、安装修复、卸载与回滚。
- [APP.md](reference/APP.md)：App 使用、权限、导出与请求通道。
- [MODULE.md](reference/MODULE.md)：模块目录、API、目标、agent、菜单与配置。
- [VALIDATION_0.5.0.md](reports/VALIDATION_0.5.0.md)：P0–P4 实测矩阵和复现证据（历史）。
- [RUNBOOK.md](guides/RUNBOOK.md)：历史排查；其中旧版本的“未验证 / 待办”以本页为准。
- `D:/Projects/renderdoc/docs/HANDLE_GUARD_ANDROID.md`：当前 SO 与历史守卫版审计。

GitHub 操作、依赖安装前设置 HTTP_PROXY / HTTPS_PROXY / ALL_PROXY 为 `http://127.0.0.1:7897`。测试部署无需重启设备。

## 2026-10-14 过度防御清理重构

未发布状态下以简洁为目标移除全部旧版本兼容层，共 9 个提交（fix×2 / refactor×6 / chore×1）：

- 修复防御代码未覆盖的真实缺陷：`$_pkg_fs` 笔误、collect pin 失败误计、OverlayService 气泡赋值顺序、AgentClient 第三重 deadline 丢弃晚到响应、customize.sh 缺 rdoc-control 执行位、capture sync 前台空转 9.5 分钟。
- 删除兼容垫片：API 版本死分支、8 个能力位（fast_control / layer_sources / launch_profiles / repair_install / about / compatibility / realtime_control 及 install 可空）、AgentClient 旧协议探测（v4=false + token 轮换 + -5 报错）、ExportStore 迁移、minSdk 26 恒真分支、模块侧 layer/launch/日志目录三条迁移链路、tombstone 命令（delete / import-layer / shell / scan-layers / capture migrate）、so_file 配置键。
- C 侧：lease_alive 旧客户端 mtime 兜底、rt_request 与调用方重复的 .req 校验、恒真 range()、抵消的 +8192 条件；rdoc-control 以 NDK r30(30.0.16248370)/android-26 静态重建（-Wall -Wextra -Werror 通过；实际 ELF note 曾显示 API 37，后续重建以 `llvm-readelf -n` 核验为准），rdoc-trigger / rdoc-layer 以 NDK r16b/android-23 重建；rdoc-capture 未改动不重编。
- 收窄吞异常：_consumeCapture try 收窄、OverlayService 六处空 catch 删除、notifyAll 共享通知带日志、repair 解析失败不再静默归无。
- 去重：Bridge.module 委托 moduleArgs（原生 exec 仅 args 形态）、JSONArray?.objects()/isStatus/captureRejection()/showDirectoryError/try_、json_escape+install_mount_type+resetprop_tool 入 rdoc-platform.sh、验收脚本 make_check/make_wait/make_publish 入 validate_release 共享层、33+ 处未用 import。
- 轮询：产物页同步进度并入 1s 生命周期定时器；通知 deliver 忙等 500ms→2s、缩略图重试改 10s×3+30s 退避；service.sh 删除开机 20 秒等待。
- 行为变更（仅开发机可感知）：旧 dev 模块配新 App 直接报模块错误；capture sync shell 侧上限 50s；通知重试节奏变化。
- 归档 15 个一次性验收脚本至 scripts/archive/v0.12-cleanup/（rollback_release 因发布流程依赖保留原地）。
