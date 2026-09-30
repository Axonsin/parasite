# TODO / 交接（RDC Parasite）

现状一句话：模块与手机 App 的主链路已在真机跑通（读状态 → 武装 → 启动 → 截帧 → 解除），层新增的
`debug.rdoc.capturenow`（属性触发）与 `debug.rdoc.overlay`（层内文字开关）也都实测生效。
**唯一已知坏功能是悬浮窗面板的按钮收不到触摸**（收起态小球正常），见 P0。

## 1. 已完成的验证（作为基线，不要重做）

| 项 | 证据 |
| --- | --- |
| 层属性触发 | 层日志 `core.cpp(1272) - debug.rdoc.capturenow=... - triggering 1 frame(s) from a property` → `Starting capture` → `Written to disk`；产物 `frame50944.rdc` / `frame55677.rdc` / `frame8473.rdc` / `frame11860.rdc` |
| 层 overlay 开关 | 同一屏 `debug.rdoc.overlay` 未设置 vs `0` 的截图对比：后者那行 `Capturing Vulkan. ...` 文字完全消失（截图见 `local/` 与 `docs/APP.md` 描述） |
| App 主链路 | 状态卡读到 已武装/目标/模块 v0.4.0/API 2/产物数；「武装」后 adb 侧确认 `ro.force.debuggable=1` + `gpu_debug_app` + 层文件进了游戏 lib 目录 |
| 模块化的截帧（无 PC） | `rdoc.sh trigger 1`（socket 模式）与 `trigger 1 prop`（属性模式）都产出过 .rdc |
| 悬浮窗 | 小球画在运行中的游戏之上；面板内容（状态/按钮/最近产物/日志尾部）正确；有悬浮窗期间游戏持续出帧、进程存活 |
| 反作弊 | 上面那些测试里游戏都没被踢（TP 无感） |

## 2. 待办

### P0 悬浮窗面板的按钮点不到（唯一的"坏功能"）

- 现象：收起态小球能收到点击并展开面板；展开后**面板里的按钮全部收不到点击**（触摸落到下面的游戏）。
  代码里 `runCmd()` 从未被调用（用 agent 日志判定：面板点「截帧」后 `/data/adb/parasite/agent.log`
  里没有 `trigger` 请求）。
- 已试：`FLAG_NOT_FOCUSABLE|FLAG_LAYOUT_NO_LIMITS` → `FLAG_NOT_FOCUSABLE|FLAG_NOT_TOUCH_MODAL`（无效）。
  注意小球（同一个 `baseParams`）是**能**收到触摸的，所以不是"overlay 收不到输入"这么简单。
- 位置：`app/android/app/src/main/kotlin/com/rdcparasite/console/OverlayService.kt`（`baseParams` / `showPanel` / `button` / `runCmd`）。
- 建议方向（按成本排序）：
  1. 面板窗口去掉 `FLAG_NOT_FOCUSABLE`（会抢输入焦点，但可先验证"是不是 flags 的问题"）；
  2. 面板高度不要用 `WRAP_CONTENT`，给固定 dp（怀疑触摸区域按 wrap-content 算错）；
  3. 换窗口类型（`TYPE_PHONE` / `TYPE_SYSTEM_ALERT`）或给窗口设 `setTouchableRegion`；
  4. 兜底方案：面板只做"只读展示"，操作走通知里的动作按钮（`Notification.Action`，已在 `buildNotification()` 里有雏形）。
- 验收：面板点「截帧」后 agent 日志出现 `request: trigger 1`，且断言游戏仍在前台继续出帧。

### P1 App 里已实现、但没在真机点过的功能

> 全部走「agent 通道」，所以先在设备上确认 agent 在跑：`rdoc.sh agent status`。

1. **产物页（`app/lib/pages.dart` 的 `CapturesPage`）**：单条删除 / 全部删除按钮没点过（模块命令本身在
   adb 侧验证过）。验收：删掉一条后列表与 `rdoc.sh status` 的 captures 数一致。
2. **日志页（`LogPage`）**：`startLog` 只验证到"请求发出去、返回 0 行"，因为当时游戏没跑、logcat 里没有
   `renderdoc` 标签。验收：**先武装并启动游戏**，再点「开始」，应能看到层日志滚动（每 2 s 拉一次 tail）。
3. **设置页（`SettingsPage`）** 的每个开关都没真机点过：触发方式（socket/prop/auto）、overlay
   （默认/强制显示/隐藏）、等待秒数、force_debuggable、settings_gate、启动 Activity。
   验收：每次改动后 `cat /data/adb/parasite/config.sh` 变了；`overlay off` 要能看到游戏里那行字消失。
4. **目标选择器的「选中」**：`Su.listApps()` 列表出来了，但点选 → `set targets <pkg>` 没验证。
   ⚠️ 这台设备的 KSU 开着**应用列表读取保护**：App 首次查询已安装应用会弹一个「正在尝试读取应用列表」
   的授权框（点允许后 App 会重启）。第一次点「选择目标」时注意这个框。
5. **层 .so 导入（`_SoImportTile`）**：从 Download/Documents 里挑一个 `.so`、ELF/arm64 校验、覆盖
   模块 `tools/`。验收：导入一个假文件应被拒绝；导入真层后 `status` 的 `layer.sha256` 变化。
6. **诊断导出**：写 `/sdcard/Download/rdoc_diag_*.txt`（status + 配置 + logcat 尾部）。验收：文件存在且内容完整。
7. **悬浮窗授权流程**：我只用 `appops set ... SYSTEM_ALERT_WINDOW allow` 授过权，App 里「去系统授权页」
   按钮跳转是否可用没验证。注意下一条。

### P2 通知权限（小但影响体验）

`AndroidManifest.xml` 声明了 `POST_NOTIFICATIONS`，但 App **没有运行时请求**它。Android 13+ 上如果用户没给，
前台服务的通知不显示（悬浮窗仍能存在）。要做的：启动悬浮窗时请求一次（或至少提示）。
位置：`app/android/app/src/main/kotlin/com/rdcparasite/console/HiderChannel.kt`（新增一个 channel 方法）+ `OverlayCard`。

### P3 第二版功能（用户之前明确推迟，别当前置任务）

1. **截帧缩略图 + 把 .rdc 拉回手机**：层的 `ePacket_NewCapture` 自带 JPEG 缩略图，`ePacket_CopyCapture`
   能整份 `.rdc` 走 socket 传回来（`renderdoc/core/target_control.cpp:382-408`）。因为 App 进程连不上
   抽象 socket（SELinux 分类），要在**root 子进程**里做（Agent 通道或模块里加一个小工具），然后把结果落到
   App 私有目录。
2. **多目标**：`targets` 支持空格分隔多个包名，App/WebUI 目前只管理一个。
3. **WebUI/action 加 agent 开关**：现在 App 提示"agent 没在跑"时只能让用户手敲 `rdoc.sh agent start`，
   模块的 action/WebUI 里加个开关更顺手（WebUI 保持"只做基本操作"的定位即可）。

### P4 层与文档遗留

1. **帧生成（framegen）非功能状态**：`renderdoc/driver/vulkan/vk_resources.h` 里
   `TODO(NTE-FRAMEGEN-STALE-HANDLE)` 写清了现象、证据、复现时机和两种根治方向；本轮没动。
   `/data/adb/parasite` 与 `tools/` 里的层是"句柄守卫 + 属性开关"版本，帧生成在挂层时仍不可用（optical-flow
   不做透传，这是有意的）。
2. **文档哈希不一致**：`renderdoc/docs/HANDLE_GUARD_ANDROID.md` 描述的是另一份交付 SO
   （`705a14ed…`），而现在模块里投送的是 `d6e780d5…`（= 句柄守卫 + 本轮属性开关）。要么更新那份文档，
   要么在它开头加一行"模块当前投送的是 X，见 rdc_parasite/tools/"。
3. **回放环境**：本机 NVIDIA 缺 `VK_QCOM_render_pass_shader_resolve`，`.rdc` 只能在 Adreno 机器或设备端
   回放；至今没有完成过一次完整回放。跨版本回放（token 化句柄）只做过"OpenCapture 成功"级别的验证。

### P5 收尾

1. 设备上游戏自己的 RenderDoc 目录已经堆了 **21 个 .rdc / 约 11 GB**
   （`/sdcard/Android/media/com.hottagames.yh.laohu/files/RenderDoc/`）：App 产物页「全部删除」或
   `rdoc.sh delete all` 都能清。
2. 检查是否还有旧名残留：`grep -rn "KSU_renderdochider\|rdoc_hider\|Hider" --exclude-dir=.git .`
   （应只剩下 RUNBOOK 里指另一个项目 `Zygisk_renderdochider` 的两处）。
3. `app/console.iml`、`app/.idea/` 是 IDE 生成的（已 gitignore），可留可删。

## 3. 环境与验证循环

```bash
# 模块 zip（含层 + 工具 + agent）到 local/parasite_vX.zip
bash scripts/build_module_zip.sh

# App（首次会自动生成签名 keystore；debug 版更适合看 logcat）
bash scripts/build_app.sh debug     # 或 release
adb install -r local/RDCParasite-<ver>-<mode>.apk

# 装模块：KSU 会先放 modules_update/，重启才生效；不想重启就手动提权（MODULE.md 里那段 cp -a）
su -c '/data/adb/ksu/bin/ksud module install /data/local/tmp/parasite.zip'

# 设备侧自检
su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh status'
su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh agent start|stop|status'
su -c 'cat /data/adb/parasite/agent.log'          # agent 收到/执行的每条请求

# 改层源码后（WSL，投送用 strip；排查崩溃别 strip）
cd ~/build-android-arm64 && source env.sh && rm -f lib/libVkLayer_GLES_RenderDoc.so* \
  && cmake -DSTRIP_ANDROID_LIBRARY=On . && make -j12 renderdoc
# 未 strip 的符号在 lib/libVkLayer_GLES_RenderDoc.so.dbg（387 MB，别提交）
```

真机测试的固定前提：**这台设备上应用进程 exec 不到 `su`**（见陷阱 1），所以 App 的一切特权操作都必须走
模块的 agent；用 `su -c` 从 adb 侧跑 `rdoc.sh` 也是验证的另一条独立路径，两边结果要能对上。

## 4. 陷阱（血泪，别重踩）

1. **应用看不到 su**：susfs 的 `try_umount` 把 KSU 的 mount 从应用命名空间摘掉，`/system/bin/su` 对应用 uid
   是 ENOENT（不是权限没给）。所以模块提供 root 侧 agent（`module/bin/rdoc-agent.sh`）：App 私有目录里
   `parasite_token` / `parasite_req` / `parasite_res` 三个文件做请求-应答。改动这个协议要同时改
   `rdoc-agent.sh` 和 `AgentClient.kt`。
2. **Flutter：别把读共享状态的页面写成 `const`**。本项目的 status 卡曾经一直不刷新，原因是页面是
   `const ControlPage()`：const 子树会被规范化，`notifyListeners()` 时被判定"同一个 widget"而跳过重建。
   `main.dart` 里那句 `// not const on purpose` 就是它的墓碑。
3. **Gradle 插件在代理下静默失败**：本机全局 `~/.gradle/gradle.properties` 把所有流量指向本地代理，会让
   `flutter_tools` 自带的 Gradle 插件解析失败且**日志里没有网络错误**（只报 `could not resolve plugin
   artifact org.gradle.kotlin.kotlin-dsl:...`）。`app/android/gradle.properties` 里的 `nonProxyHosts` 就是绕这个。
4. **Flutter 默认 NDK 本机没有**：AGP 会尝试用 sdkmanager 自动装并失败。`app/android/app/build.gradle.kts`
   把 `ndkVersion` 钉到了本机实际装的版本（App 无 native 代码，任意已装 NDK 都行）。
5. **层的 target control 是抽象 unix socket**（`@renderdoc_<port>`），不是 TCP；协议还有两条会静默失败的
   规矩：每个 chunk 必须 64 字节对齐、握手和截帧**不能写在同一次 write** 里（层读握手时会一次性读走并丢弃
   缓冲）。细节和反面教材写在 `module/src/rdoc_trigger.c` 顶部。
6. **KSU 模块安装要重启才生效**（staged 到 `modules_update/`）；不要为了测试去重启用户的设备，用
   `cp -a` 那招（`docs/MODULE.md`）。
7. **`Settings.canDrawOverlays()` 在这台 ROM 上不可信**：appops 已 allow 时它仍返回 false。所以授权状态只
   作提示，判据是"悬浮窗有没有真的加进窗口"（App 里已按这个逻辑写）。
8. **KSU 应用列表保护**：App 首次 `queryIntentActivities` 会弹管理器授权框（允许后 App 重启）。
9. **中文/转义**：写脚本给设备时注意用 `MSYS_NO_PATHCONV=1`，否则 Git Bash 会把 `/data/...` 改写成 Windows 路径。
10. **别用 `flutter build apk` 的 debug 包覆盖 release**：签名不同，装 release 前先卸载（仓库里的 keystore
    是刻意跟踪的，保留它才能一直覆盖安装）。

## 5. 当前产物与状态（2026-09-30）

| 产物 | 路径 | SHA256 |
| --- | --- | --- |
| App（签名 release，已装在设备上） | `local/RDCParasite-0.1.0+1-release.apk`（49.4 MB） | `0cd93a8e…0c970548` |
| 模块 zip | `local/parasite_v0.4.0.zip`（9.4 MB） | `d4e8f0d6…800eceff` |
| 层（仓库 `tools/` == 设备模块 `tools/`） | `tools/libVkLayer_GLES_RenderDoc_patched.so` | `d6e780d5…3e6fdc0ec8`（29,094,528 B） |
| 层符号（WSL，未提交） | `~/build-android-arm64/lib/libVkLayer_GLES_RenderDoc.so.dbg` | 387,872,920 B |

设备 HA29QMVJ：模块 `parasite` v0.4.0 已装，App `com.rdcparasite.console` 已装，agent 在跑；
属性干净（`ro.force.debuggable=0`、`gpu_debug_layers=0`），游戏已停（未武装状态）。
仓库：`rdc_parasite`（本仓库）与 `renderdoc` fork 都是 clean。

## 6. 交接时先读

- `docs/MODULE.md` — 模块结构、命令、配置项、双触发模式、agent 协议
- `docs/APP.md` — App 的构建/权限/已知问题/实测记录
- `docs/RUNBOOK.md` — PC 侧脚本流程 + 本机历史攻坚记录（含帧生成审计）
- `module/src/rdoc_trigger.c` 顶部注释 — target control 协议的全部坑
