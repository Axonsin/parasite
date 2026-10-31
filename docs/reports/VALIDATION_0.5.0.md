# Parasite v0.5.0 / App 0.2.0+2 验证报告

本报告保留 P0–P4 首次交付的安装包名称、哈希及实测证据。后续名称与 UI 修复后的安装包为 `local/release-parasite/parasite.apk`，新哈希见该目录 SHA256SUMS.txt，版本保持不变；附加状态修复的追加验收见下文。

2026-09-30 在设备 HA29QMVJ（Lenovo TB322FC，Android 15 / API 35，Adreno 830）完成 P0–P4 实现与本机验收。历史及本轮新 RDC 均完成绘制事件执行、颜色纹理读回和 PNG 输出。帧生成按约定保持禁用。

## 交付文件

交付目录：`D:\Projects\rdc_parasite\local\release-v0.5.0\`。设备已安装本次 release APK 与模块运行文件，未重启设备。

| 文件 | 大小 / 版本 | SHA-256 |
| --- | --- | --- |
| `parasite_v0.5.0.zip` | 9,459,169 字节，模块 v0.5.0 / API 3 | `80218a6b0529f6a61570cef9c2c6d8f4f409451a1ea39309d2bb024e45d3c4fb` |
| `RDCParasite-0.2.0+2-release.apk` | 49,595,312 字节，versionName 0.2.0 / versionCode 2 | `26f4fa3536289f0c327c84f004fc6beb794c47f6a861702b106983ac0eac525d` |
| `rdoc-capture` | 332,216 字节，ARM64 | `ca7ceec8e1c5d504b9520cce224d7c613ed046ee69486b9a9e63413788dcf154` |
| `rdoc-trigger` | 276,696 字节，ARM64 | `a16e015a6e2001b17c5c35ad08840f09da6881b2a22bb7ac65b3891fb708c399` |
| `libVkLayer_GLES_RenderDoc.so` | 29,094,528 字节 | `d6e780d59fdf4ca407a8e1f6e2cd4e03acf922495e1b3ae83612df3e6fdc0ec8` |

APK 使用仓库原 release keystore；旧 0.1.0+1 与新 APK 的签名证书 SHA-256 均为 `4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc`。使用 `adb install -r` 覆盖安装，保留 App 数据。私钥不进入交付目录。

`SHA256SUMS.txt` 包含交付文件、文档和 evidence 的实际哈希；`BUILD_INFO.json` 记录源码、工具链、Build ID 与外部符号文件路径。最终核对确认安装 APK 的 SHA-256 与交付 APK 相同，ZIP 内运行脚本、原生工具、WebUI、层文件与设备逐项相同。`customize.sh` 是安装阶段文件，运行目录不含该文件；设备 `module.prop` 的 description 会随附加状态更新，版本已单独校验。

## 验收结果

证据同时保留在仓库 `local/` 和交付 `evidence/`；部分完整排查日志仅保留在 `local/`。

| 项目 | 实测结果 | 主要证据 |
| --- | --- | --- |
| 备份、单条 / 全部删除 | 24 份先完成双端 SHA-256 校验；App 删除第二目标 media 与 data 中同名的两份 fixture，原 22 份游戏文件保留 | `backup-manifest.json`、`final-audit.json`；local 中的 `single-delete-status.txt` / `delete-dialog.json` |
| P0 悬浮窗 | 横竖屏、竖向小球拖动、标题拖动、刷新、收起 / 重开、附加、启动、隐藏、层日志通过；按钮触摸回调与 UUID 请求对应，截帧生成新 RDC，游戏保持同 PID 并持续出帧 | `overlay-acceptance.json`、两张 `overlay-*-final.png`；local `overlay-final.log` |
| 请求通道 | App / 悬浮窗 / 日志 / 状态共用队列、原子提交与 UUID 校验；实测 agent 停止后的排队、取消、恢复，App 进程结束后不接收旧响应；4 个并发 agent start 仅启动一个代理 | `export-recovery.json`、`export-retry.json`、`agent-concurrency.json`；协议测试 4 项通过 |
| 设置与 Activity | trigger、force_debuggable、settings_gate、等待时间、agent、overlay 写入回显；完整 component、旧相对类名、空值保存通过，空值启动由 PM 解析 | `module-validation.json` 26 项通过、`overlay-readback.txt`；local 设置 UI 和请求记录 |
| 目标与产物隔离 | 旧配置默认第一目标；两个目标可添加 / 选择 / 移除；附加期间切换拒绝；产物身份带 package / media或data / name，界面删除只绑定当前目标 | `module-validation.json`、备份中的两个同名 fixture；local WebUI 目标记录 |
| SO 导入 | 错误 ELF、非层 SO、错误架构被拒绝且原 SHA 不变；附加时拒绝替换；合法 SO 暂存校验、原版本备份与哈希校验成功；App UI 操作通过 | `app-import-invalid.txt`、`app-import-valid.txt`、`wrongarch.log`、`module-validation.json` |
| 日志与诊断 | App 读取筛选后的实际层日志；诊断包含配置、模块版本、层 SHA、agent 状态 / 日志及层日志尾部 | `app-diagnostics.txt`、`module-validation.json`；local `log-game-final.json` |
| 通知与悬浮窗授权 | 首次请求、拒绝、设置跳转、允许、关闭 / 重新开启渠道通过；拒绝通知时悬浮窗继续运行，后续不重复请求；悬浮窗设置返回后能显示实际服务状态 | local 权限 / 通知 UI 记录、`final-audit.json` |
| 缩略图 | ARM64 工具通过 OpenFile / GetThumbnail 提取 JPEG；App 私有缓存按身份和大小 / 时间区分，缺失显示占位；现有 RDC 在游戏运行和退出后可读取 | `history.jpg`，local 产物页 UI |
| 导出与分享 | 108,612,975 字节与 584,916,171 字节 RDC 导出成功；暂存、发布、读回 SHA 相同；同名生成 (1)–(4)；取消清理、失败重试、App 进程重建恢复通过；打开 content URI 系统分享面板 | `final-audit.json` 的 app_jobs、`export-recovery.json`、`export-retry.json`、`share.png` |
| 空间不足 | native copy 向 `/dev/full` 写入返回非零并报告 ENOSPC，源 RDC SHA 不变；App 增加两份文件及余量的可用空间检查 | `enospc.log`；未填满用户设备 |
| WebUI agent | 管理器回调接口封装后实际状态正常；启停与开机开关保存通过；从 WebUI 启动的 agent 能向 App 发布可读响应 | `webui-agent-app-status.json`；local WebUI 启停 / 开关记录 |
| action 菜单 | 音量＋切换 / 音量－确认的启动、停止、附加、解除全部通过；30 秒无操作退出，输入 reader / FIFO 清理 | `action-validation.json`、`action-idle.log`、`final-audit.json` |
| API 2 兼容 | 临时切换旧 agent / rdoc.sh 后，新 App 实际读取 API 2 状态、保留基础控制并显示升级提示；恢复 API 3。旧请求空参数与含空格 / 引号参数通过协议测试 | `api2-ui.json`、协议测试；未将 API 2 兼容测试写成完整截帧验收 |
| 完整回放 | 历史及新 RDC 均执行首 / 中 / 末绘制、读回颜色纹理、保存 PNG；两张 PNG 已实际查看 | 下表与 `history-replay.log` / `new-replay.log` |

本轮 P0 未发现必须改为同一窗口的残留输入问题，保留 TYPE_APPLICATION_OVERLAY、不抢游戏焦点及面板外触摸交给游戏。旧证据“agent 没收到 trigger”不足以单独证明触摸穿透；本次以真实触摸分发、按钮回调、UUID 和新产物联合验证。

设备 ROM 的 `Settings.canDrawOverlays()` 在窗口实际运行时仍可能返回 false；App 以实际运行状态优先显示，失败时回显窗口错误。通知渠道关闭也能显示设置入口。

## 完整回放与导出

使用手机自身的 Adreno 驱动，流程为 `OpenFile → OpenCapture → GetRootActions → 首/中/末 SetFrameEvent → GetTextureData → SaveTexture(PNG)`，不能以 OpenCapture 成功替代下列验收。

| RDC | 大小 | 绘制数量 | 执行事件 | 颜色输出 |
| --- | --- | --- | --- | --- |
| `com.hottagames.yh.laohu_2026.09.28_22.52_frame3462.rdc` | 592,647,325 字节 | 765 | 750 / 2593 / 4647 | 7,430,400 字节，1080 × 1720 PNG |
| `com.hottagames.yh.laohu_2026.09.30_12.27_frame1752.rdc` | 108,612,975 字节 | 148 | 108 / 859 / 1353 | 7,430,400 字节，1080 × 1720 PNG |

新 RDC 由本轮悬浮窗截帧产生，SHA-256 为 `238984454df0433afb8705ff0822a19e5c4b0f7e3cc71853a4076123210e7eac`。画面是游戏入口城市 / 人物，历史输出是实际游戏场景；PNG 保留捕获纹理的原始方向。

回放 PNG：[历史输出](D:/Projects/rdc_parasite/local/release-v0.5.0/evidence/history.png)、[本轮输出](D:/Projects/rdc_parasite/local/release-v0.5.0/evidence/new.png)。

大文件导出选用 `com.hottagames.yh.laohu_2026.09.30_03.15_frame55717.rdc`，584,916,171 字节，SHA-256 `df3ed7da9400ddb786ae6816ed3970e29e1230346c76c15b01a796a0de808a65`。原文件、root 私有暂存、MediaStore 写入及读回校验一致。

恢复测试在 agent 停止时启动用户导出，杀死 App PID 30057，再恢复 agent / App。相同 App ID 与 rootJob `444998e0-a1b2-4893-8ebb-85808b4f50ae` 最终 done、哈希正确；root 任务重复提交返回同一任务，避免重复复制。

失败重试测试暂时移走复制工具，root worker 返回 127，App 标为 error 并清理 part；finally 恢复工具后，从界面“重试导出”生成新任务并成功。取消测试在队列等待时点击取消，中断等待、清理 part，再次导出成功。最终不存在 copying 根任务、part 文件或运行中的 App 服务。

分享只验证系统选择器打开及 content URI / 读授权，没有向第三方应用发送文件。导出不调用 ePacket_CopyCapture，不改变游戏退出时原始产物的取回标记。

## 源码与构建对应

- Parasite 开发起点：`721d2f3da05e0c2cc71805d180168b218a0080bc`。本轮实现、验证脚本和文档纳入 v0.5.0 交付提交；具体提交号见仓库 git log 与交付 BUILD_INFO.json。
- RenderDoc 源码基线：`005177fb08d14e3d38d720e64fcb43add8929f33`；本轮仅增加 optical-flow / stale-handle 关联 TODO 及版本文档，严格句柄守卫和帧生成禁用行为不变。
- 层 Build ID：`9da069e77e56c17962b89fb38bafeaaf9cd645fb`；符号文件同 Build ID。
- 符号文件：WSL `/home/danny/build-android-arm64/lib/libVkLayer_GLES_RenderDoc.so.dbg`，387,872,920 字节，SHA-256 `463c4efd228d73811127ecfc523dea2426f46e006666822e3eb0ac3034fc977e`。
- 辅助工具 Build ID：`0bcc77bb651d5826bf45ea0b53d81f4416e5452a`。工具与当前层使用同版本 RenderDoc 头文件 / 库和 Android NDK r16b clang、ARM64、API 23、libc++_static；构建命令见 docs/reference/MODULE.md。
- 层运行日志仍含 CMake 缓存的旧提交标签 `61ebb9577097247ae1ff249482906970300a9750`。该标签不代表本轮源码基线；部署版本以实际 SHA-256 / Build ID 为准。历史 guard-only 版本另见 `D:\Projects\renderdoc\docs\HANDLE_GUARD_ANDROID.md`。

已运行并通过：Flutter analyze（无问题）、Flutter test（5 项）、release APK 构建；host agent 协议测试（4 项）；原生 rdoc-capture / rdoc-trigger 构建；模块 shell 语法、WebUI JavaScript 语法、两仓库 git diff --check。Flutter 测试覆盖多目标 / 同名来源隔离、API 2 默认目标、设置回显 / 空参数、导出状态和取消身份。协议测试覆盖 legacy 参数、UUID 回显与请求消费、shell 参数退出码、错误 token 不执行。

补充设备验证脚本位于 `scripts/validate_*.py`；备份脚本 `scripts/backup_captures.py` 本身不删除 RDC。交付审计 / 打包脚本 `scripts/finalize_release.py` 在断言通过后才生成交付目录与哈希清单。GitHub 操作及安装依赖均按要求使用 `127.0.0.1:7897` 代理。

## 数据保留与恢复状态

PC 备份位于 `E:\Download\RDCParasite\20260930-implementation\HA29QMVJ\<包名>\<来源>\`。manifest 共 24 份、11,566,511,566 字节，记录来源、大小、mtime、本机 / 设备 SHA-256、备份路径和 verified。包括原 21 份游戏 RDC、本轮新 1 份、用于删除隔离测试的 2 份 fixture。删除前已逐份校验成功。

删除验收仅删除第二目标 `com.rdcparasite.console` 的 `media/fixture.rdc` 与 `data/fixture.rdc`。游戏目录 22 份保留；完成的 Download/RDCParasite 导出也保留。最终审计再次核对保留文件的大小 / mtime 与已验证清单一致；未再次重复读取全部 11 GB。

恢复后的状态由 `evidence/final-audit.json` 与 `final-status.json` 记录：

- 原 config 完整恢复（LF），未增加 active_target，读取时默认选择游戏；settings_gate / force_debuggable=1、等待90秒、Activity空、agent默认1。
- 已解除附加，ro.force.debuggable=0、enable_gpu_debug_layers=0、gpu_debug_app=null，捕获 / overlay 属性清空。
- 游戏和 App 已停止，无 App 前台服务；root agent 保持测试前的运行状态，仅一个进程。
- 通知权限恢复未请求 / 未授予状态，USER_SET / USER_FIXED 清除，新引入的 notificationAsked 测试偏好清理；悬浮窗授权恢复 default。
- 未完成暂存、导出 worker、action getevent reader / FIFO 均不存在。已移除本轮 Download 中的非 RDC SO 导入测试输入。
- 原模块运行目录备份保留于设备 `/data/adb/parasite/module-v0.4-backup`。本轮更新没有重启设备。

最初 PC 配置备份的 Windows 换行转换曾导致直接回传时包含 CRLF；发现后已规范化为 LF、恢复原值，并重做最后悬浮窗验收。备份脚本已显式使用 LF，最终审计按原配置内容核对通过，没有删除或损坏游戏 RDC。

## 附加状态与反馈延迟修复（追加验收）

App 与 WebUI 原先把“附加”按钮固定设为主色，解除后仍保持高亮。现在未附加时高亮“解除”，已附加时高亮“附加”；执行期间立即显示“正在附加 / 解除”，禁用重复操作，返回后采用模块确认的实际状态。失败不会提前显示成功，操作前的迟到完整快照不能覆盖已确认状态。

App 原刷新先用完整 status 探测 agent，再查询一次完整 status；实机单次完整查询为 2.829 / 3.094 秒，重复查询解释了约 5–6 秒的等待。现在刷新只查询一次；附加 / 解除通过 `capabilities.fast_control` 使用同一操作返回的轻量状态，跳过后续 SO 哈希、产物枚举和日志扫描。旧模块仍使用原命令加一次新 status，不自动重试操作。WebUI 先绘制等待提示，再调用管理器 exec，避免桥接阻塞绘制。

2026-09-30 在 HA29QMVJ 完成追加验收：

| 场景 | 结果 / 证据 |
| --- | --- |
| App 两种状态与等待提示 | 已查看 armed / disarmed / pending 截图；顶部、按钮与属性一致，产物数保留 22；`control-app-*.png` / `control-app-*-ui.json` |
| App 实际通道响应 | 附加 0.502 秒、解除 0.501 秒；UUID 请求 / 响应时间匹配，后面没有额外 status；`control-app-agent.log` / `control-ui-validation.json` |
| WebUI 两种状态与等待提示 | 已查看附加、解除及两张正在处理截图；当前状态高亮正确；`control-webui-*.png` |
| 根命令与失败状态 | 附加 0.622 秒、解除 0.567 秒；缺失 SO 的附加失败返回非零与 armed=false；finally 恢复原配置、解除附加；`control-validation.json` |
| 回归与构建 | Flutter analyze 无问题，10 项 Flutter 测试通过，release APK 构建成功；3 项 WebUI 测试通过，覆盖先绘制提示、重复点击、迟到快照与失败状态 |

以上响应时间分别来自 App 请求 / 响应日志与 adb 根命令计时，不是 UIAutomator dump 的耗时，也不代表正在排队时的固定延迟。配置和权限未改动，游戏 / App 测试服务停止，root agent 保持原 PID 13773，原 22 份 RDC 的大小 / 时间与备份清单仍一致。交付文件已更新，哈希见 SHA256SUMS.txt；各次设备验收以对应审计时间和范围为准。

## 应用列表修复（追加验收）

用户截图中的选择器只有 Parasite。原实现 `loadApps()` 在列表非空时直接返回，后续打开和搜索永久复用首次读取的结果。实测同一个旧 APK 冷启动后已能列出其他应用，因此没有保留测试候选中的 QUERY_ALL_PACKAGES 权限；最终 APK 仍通过 launcher `<queries>` 枚举启动应用。最初返回自身列表的触发条件，原版没有查询日志，尚不能从截图确定。

现在每次打开选择器重新读取；原生桥接记录返回数量，并将查询异常交回 Flutter。失败显示错误提示，不继续展示旧缓存。13 项 Flutter 测试通过，新增覆盖首次只有自身、第二次列表恢复，中文应用名 / 大小写包名筛选及读取失败提示；Flutter analyze 无问题，release APK 构建成功。

实机同一 App PID 4456 的连续查询均为 45 个启动入口 / 45 个包，按 `FlClash` 找到 `com.follow.clash`，按大写 `COM.HOTTAGAMES.YH.LAOHU` 找到名称“异环”的当前目标。截图、UI 树及原生查询日志保留在 `picker-*`；`app-picker-validation.json` 校验实际搜索结果、安装 APK 哈希、原签名、模块 ZIP / 设备字节与测试前状态。

本次开始时已经附加，当前目标为异环。首次安装候选后的测试按钮定位与页面初始刷新发生布局变化，误触了解除；发现后按备份重新附加，并逐项确认 armed、props、targets、config、layer、agent 与基线相同，22 份 RDC 不变。最终保持开始时的附加状态，App 保留在选择器，未选择其他目标。首次完整验收的“结束未附加”属于历史状态，保留在 `prior-full-audit.json` / `prior-full-status.json`；最新 `final-audit.json` 明确标记本次为 App 更新审计。

## 终末地捕获修复（追加验收）

终末地 Unity 通过 `vkGetInstanceProcAddr(NULL, ...)` 取得 vkCreateInstance，系统短入口的 inline hook 失败，原有 create 名称的 PLT / dlsym 回退没有覆盖这条间接路径。SO 载入不等于渲染实例已注入；旧版只创建了控制 socket，没有捕获层初始化记录，实测 NO_CAPTURE。

现已拦截全局入口查询，非空 instance 的分派链保持原状。终末地层 overlay 出现，socket 和 App 按钮截帧均成功；App 的对应请求到成功响应为 1.605 秒。终末地新 RDC 完整回放执行 68 / 238 / 359，57 个绘制；异环回归执行 105 / 850 / 1343，147 个绘制。两次均读回纹理并输出 PNG，详细证据与新 SO 哈希见 [TARGET_ENDFIELD_2026-09-30.md](../games/endfield/TARGET_ENDFIELD_2026-09-30.md)。

本次模块 ZIP 已更新，APK 字节未改，版本保持 v0.5.0 / 0.2.0+2。保留开始时的终末地配置、已附加状态和 agent PID；测试游戏已停止。原 22 份异环 RDC 的大小 / mtime 与原备份一致，3 份新增 RDC 已备份并校验 PC / 设备 SHA-256，均未删除。截图中的 Parasite 悬浮窗权限仍为未授权，没有更改用户权限；RenderDoc 层 overlay 与该 App 悬浮窗是两个独立功能。

## 尚未覆盖的环境与后续范围

1. Android 8–9 系统文件保存器与持久 URI 授权已实现，当前只有 Android 15 实机，仍需旧系统设备验收。
2. ENOSPC 用 `/dev/full` 进行 native 写失败注入，没有人为填满手机；App 可用空间守卫已实现，未将“物理耗尽手机存储”标为已测。
3. 完整回放覆盖本报告的两份 Vulkan / Adreno RDC。其他 GPU、渲染 API、驱动或版本需分别验证；PC 缺少 QCOM 扩展不作为通过条件。
4. 帧生成恢复明确不属于本轮验收：扩展入口仍缺 optical-flow wrapper、句柄转换、捕获 / 回放支持，SDK 初始化失败后的非法清理也未根治。TODO 指向现有审计，禁止通过移除严格守卫代替修复。

后续交接见 [TODO.md](../TODO.md)，App 操作见 [APP.md](../reference/APP.md)，模块接口见 [MODULE.md](../reference/MODULE.md)。
