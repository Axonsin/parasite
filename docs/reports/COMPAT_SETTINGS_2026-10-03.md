# 按目标兼容设置与实机部署验收

## 功能

Flutter 设置页增加折叠的「高级兼容设置」，显示当前包名，保存两项独立策略：

- Vulkan hook：自动（默认）或传统方式。传统方式仅跳过新增短入口处理，保留 interceptor 和 PLT/dlsym 回退。
- 默认层的投送名称：Parasite（默认）或原始名称。模块 tools 内的名称与自定义 SO 不变。

修改前必须解除附加，重新附加并启动生效；不会中途切换正在执行的 hook。配置保存在模块外的 `compat/PACKAGE`，不作为 shell 代码执行。层从投送目录中的 `parasite-compat.conf` 读取策略，不依赖应用可见的系统属性。解除及卸载清理投送的配置文件和两种层文件名。

状态明确区分所选配置与当前进程的日志证据：实际投送文件、PID、实际策略、短入口/常规 inline/PLT 回退，以及 Unity 注入和层初始化是否已观察到。缺失记录为 unknown，不能根据设置值显示成功。快速控制回复同步更新兼容状态，避免解除后继续显示旧进程结果。

本轮一起提交此前的短入口与缓存指针处理、GFL2 lazy-memory 修复、沙箱跳过及 ZZZ 部署名称修复。历史证据见 `docs/games/gfl2/GFL2_ZZZ_CAPTURE_COMPAT_2026-10-02.md` 和 `docs/games/zzz/ZZZ_STARTUP_FIX_2026-10-02.md`。

## 验证

设备 `HA29QMVJ`，Android 15 / Adreno 830。

| 检查 | 结果 |
|---|---|
| Flutter 静态分析 | 无问题 |
| Flutter 全套测试 | 29 项通过；随后新增窄屏大字体测试，新组件的 2 项测试均通过 |
| 模块部署与配置 | 8 项通过，涵盖按包隔离、非法值、附加期间保护、旧名称迁移、自定义层、失败保留、卸载 |
| 原有测试 | about 5 项、agent 协议 4 项、WebUI control 3 项通过 |
| 传统策略真机 | 终末地 PID 8560，原始文件名，runtime_policy=legacy、runtime_hook=fallback，引擎注入记录存在 |
| 自动策略真机 | ZZZ PID 10790，Parasite 文件名，runtime_policy=auto、runtime_hook=short，引擎注入记录存在 |
| Flutter 实机 | 折叠区展开、附加时禁用、运行状态显示正常；解除后从界面保存 legacy 再恢复 auto，文件内容核对通过 |
| 真机控制 API | arm / disarm / 缺失源文件失败状态通过，配置和捕获保留 |
| APK 覆盖安装 | 使用原签名，安装成功，已安装 base.apk SHA-256 与构建产物一致 |

新 SO 下绝区零再次进入 3D 教学场景。RDC 第 10212 帧有 339 个绘制，事件 201 / 1137 / 2131 回放通过，颜色纹理读回 15,498,984 字节，2487×1558 PNG 目视确认人物、环境和 HUD。没有把初始化日志当成最终截帧验收。

RDC `com.miHoYo.Nap_2026.10.03_00.38_frame10212.rdc`，167,187,606 字节，SHA-256 `7824df843fbb6b822eb5dd35b7c454733fec70071af8bfdafa4fbb4b5d6b32fa`，设备与本地一致。此次未重复 GFL2 全流程；其前一轮实际场景回归记录保留，本轮默认策略保持该修复路径。

## 交付与来源

RenderDic 源码提交：`5f3763615e5717e41b826bb392cd554a9a782fb6`。BUILD_INFO 在该提交前生成，因此记录基线 `dba8fba01` + dirty 与 source_digest；对应源码随后完整提交于上述提交，不伪改构建时的 Git 信息。

- 设备完整 SO：`61a36974ab9efa9f998e8a31e858a6f5b158974fe5896c94c071bb6fc6a1330b`。
- 分发 stripped SO：`68acdce401b6de908ca9a1db47ab1870f86bf9bfe12556e30fbf2897be7aa9c3`。
- APK：`local/parasite.apk`，SHA-256 `0855c2ce2364109a966951329e05f0a1f11c52672cab83893d926b793c7665b2`。
- ZIP：`local/lima-build/parasite_v0.5.0_lima_20261002-164147.zip`，SHA-256 `7ab284409c2e74591232006a15e245da9834f228eec17d0d20a30e135a45bf4b`。文件名采用 VM UTC。CRC、脚本与工作树一致、SO 与 BUILD_INFO 绑定、无 src 均验证通过。

设备已部署新脚本、完整 SO、匹配 BUILD_INFO 和 APK，未刷 ZIP 或重启。证据位于 `local/compat-settings-20261003/`，含构建/测试日志、两种策略 JSON、界面截图、保存验证、回放图、RDC 与交付校验。

结束时未附加，默认目标恢复 `com.hypergryph.endfield`，所有目标停止，agent PID 8268 运行。测试策略恢复自动/Parasite。原有 13 份 RDC 全部保留，新增加 1 份。配置和脚本备份保存在 `/data/adb/parasite/backups/compat-settings-20261003/`；层替换使用设备部署脚本的备份机制。未推送远端。
