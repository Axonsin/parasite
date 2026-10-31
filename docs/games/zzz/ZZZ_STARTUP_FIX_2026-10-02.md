# 绝区零启动退出修复（2026-10-02，验收延续至 10-03）

## 结果

设备 `HA29QMVJ`，Android 15、Adreno 830、SukiSU / SusFS。绝区零 `com.miHoYo.Nap` 已在完整捕获开启时进入可操作的 3D 教学场景，角色移动正常。按用户选择确认主角「铃」。未清理应用数据或登录态。

正式 SO 连续进程 PID 13984 从 23:46:20 运行到次日 00:02:44，至少 16 分 25 秒；期间完成登录、剧情、进入场景、截帧及移动。这个有界验证不代表所有章节或长时间游戏稳定性。

场景第 25820 帧：340 个绘制，回放事件 185 / 1126 / 2119 均通过，读回 15,498,984 字节；2487×1558 PNG 已目视确认人物、环境和 HUD。

## 定位依据

「不注入可以正常游戏」的用户反馈与本轮未附加对照一致。ExternalUA timeout 本身不能解释退出。

| 对照 | 结果 |
|---|---|
| 未附加 | 可进入角色选择 |
| 跳过 hooks，层不保持驻留 | 可进入 |
| 完整 hooks，但禁用引擎 VkInject | 仍退出 |
| 无 hooks，保留初始化与 SO 驻留 | 仍退出 |
| 上一项再关闭 target-control 服务 | 仍退出 |
| 仅保持 SO 映射，跳过初始化和 hooks，旧文件名 | 仍退出 |
| 上一项完全相同的二进制，仅改投送文件名 | 不再退出 |
| 新投送文件名，恢复完整 hooks 与 target-control | 可进入 |
| 移除所有临时诊断代码，重新构建正式 SO，新投送文件名 | 可操作场景、捕获及回放通过 |

短时内核追踪记录，同一个 `Thread-22-6888` 在 63660.328521 和 63660.341514 打开 `/proc/self/maps`，随后于 63660.348005 向自身主进程 6117 发送 SIGKILL。用户栈落在 `libil2cpp.so`，与此前记录的自杀调用点一致。

结合相同二进制、不同投送文件名的对照，证据支持旧部署文件名在映射中的存在触发此次退出。没有逆向出完整检查函数，不能断言具体字符串匹配规则，也不把“所有 RenderDoc 特征均会被检测”作为结论。

仅映射对照使用的诊断 SO SHA-256 为 `dd351ec42b48cde810723aee394cdcbb1772a120d15c583bc283df2531e8db54`。它只用于隔离变量；设备 tools 中的临时别名副本已移除。

## 修复

默认层在模块 `tools/` 内仍叫 `libVkLayer_GLES_RenderDoc.so`，以保持 `rdoc-capture` 的动态链接依赖和构建信息有效。只在投送到应用 lib 目录时使用 `libVkLayer_Parasite.so`，同时更新 GLES layer 设置；Vulkan 层标识不变。自定义导入 SO 保留原文件名。

`rdoc.sh` 的附加、状态、快速控制、action、解除，以及 `rdoc-files.sh` 的附加保护均识别新名称与旧名称。附加前检查源文件、停止运行的应用，再清理旧层并复制；停止失败时保留当前层并返回失败。解除和卸载清理两个名称。卸载脚本同时修复了未读取配置中小写 `targets` / `so_file` 的问题。

本次最终修复没有新增 RenderDic C++ 改动。保留前一轮已验收的短入口 hook、lazy-memory 修复、沙箱跳过及同步初始化。未修改游戏库、屏蔽 SIGKILL、清洗 SO 字符串或修改 SusFS。

## 构建与验证

临时诊断补丁已归档并从交付源码移除。Lima 重新构建的正式 SO 与前一轮正式版本逐字节相同：

- 完整 SO：`53c256927a6d94b23d875355c34fb6a2a58878a5aacd01d5a3ee352c49d5e7b5`
- stripped SO：`367429dc57669652e9de613bbe183dfa0c44ceca57cd548e79526accd4fffcad`
- Build ID：`000aeb19b5638010b07d08357fef30f6e39e106d`

`scripts/test_layer_deployment.py` 的 6 项测试通过，覆盖名称迁移、状态、配置保护、自定义文件名、失败保留和卸载。现有 about 5 项、agent 协议 4 项、WebUI control 3 项测试通过。真机 `validate_control.py` 验证 arm / disarm / 缺失源文件失败状态，并确认配置和全部 RDC 保留。shell 语法与两个仓库的 diff whitespace 检查通过。

模块 ZIP：`local/lima-build/parasite_v0.5.0_lima_20261002-155024.zip`，9,473,198 字节，SHA-256 `48ec23e4b32cbc0f96727c460aff05a538c20cbd8d71d1c034648c4927a795b2`。ZIP CRC、脚本与工作树一致、工具哈希、SO 与 BUILD_INFO 绑定及无 src 均验证通过。设备使用完整 SO，ZIP 使用同构建的 stripped SO。未刷 ZIP 或重启设备。

### 部署名称回归

少前 2 使用正式 SO、新部署名称重新进入教学战斗场景，第 3850 帧有 531 个绘制，事件 34 / 1215 / 2502 回放通过，读回 9,231,360 字节，1920×1202 PNG 目视通过。RDC `com.Sunborn.SnqxExilium_2026.10.03_00.03_frame3850.rdc` 为 163,889,518 字节，SHA-256 `efa24d41269919e2e40f6350d10be7ac4489995ed674f3c86f79e413436775b2`，设备与本地一致。证据为 `gfl-trigger.txt`、`gfl-verify.log`、`gfl-replay.png`。

终末地同样重新进入已有角色场景，第 4691 帧有 462 个绘制，事件 176 / 1288 / 2332 回放通过，读回 9,231,360 字节；1202×1920 PNG 保留交换链原始方向，人物、环境和 HUD 目视通过。RDC `com.hypergryph.endfield_2026.10.03_00.07_frame4691.rdc` 为 506,676,801 字节，SHA-256 `d151e7e6c76030fcc489bb89e3d2e93697b623a7124a9cde9c5149f4296913cd`，设备与本地一致。证据为 `endfield-trigger.txt`、`endfield-verify.log`、`endfield-replay.png`。

## 证据

本地目录 `local/zzz-isolation-20261002/`（不入 Git）：

- `parasite-zzz-open/events.txt`：maps 访问与 SIGKILL 时序；独立 tracing instance 和 kprobe 已删除，全局 tracing 保持关闭。
- `diagnostic-source.patch`：已撤销的诊断代码；`build-clean.log`：正式重建。
- `zzz-scene-trigger.txt`、`zzz-scene-verify.log`、`zzz-scene-replay.png`：实际场景验收。
- `zzz-moved.png`、`stability.txt`：捕获后移动及连续进程时长。
- `control-validation.json`、`deployment-tests.log`、`package-verification.json`：控制与交付验证。

RDC：`com.miHoYo.Nap_2026.10.02_23.46_frame25820.rdc`，166,544,718 字节，SHA-256 `975ec84cbd1baf06fe7baaa546f87fbf755724db4066ae4857937abf52f93b56`，设备与拉取副本一致。文件名日期取启动时间，实际捕获在 10-03。

设备原脚本备份：`/data/adb/parasite/backups/zzz-deployment-20261002/`。本轮没有提交或推送 Git。

收尾已解除附加并恢复 `com.hypergryph.endfield` 为默认目标；三个目标均停止、投送层均移除，agent PID 16006 保持运行。临时诊断属性已清空，独立 tracefs 探针及 instance 无残留，全局 tracing 为 0。最终状态见 `final-device-status.json` 和 `cleanup.txt`，全部捕获保留。
