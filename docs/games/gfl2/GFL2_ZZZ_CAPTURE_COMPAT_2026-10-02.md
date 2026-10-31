# GFL2 / 绝区零捕获兼容性开发（2026-10-02）

> 后续更新：绝区零启动退出已定位并修复，实际 3D 场景捕获与回放通过。参见 [绝区零启动修复报告](../zzz/ZZZ_STARTUP_FIX_2026-10-02.md)。下文保留前一阶段的结果及当时尚未验证的判断。

## 验收范围

设备 `HA29QMVJ`，Lenovo TB322FC，Android 15、Adreno 830、SukiSU / SusFS。

- **GFL2：实际场景捕获与回放通过。** 最终 SO 重新启动、使用已有登录态进入教学战斗场景，截取第 847 帧。532 个绘制，事件 34 / 1219 / 2506 回放通过，颜色纹理读回 9,231,360 字节；1920×1202 PNG 已目视确认人物、场景和对话 UI。
- **绝区零：启动帧捕获与回放通过，游戏内场景仍未通过。** 启动 logo 帧 84 有 18 个绘制，事件 23 / 82 / 129 回放通过，读回 15,498,984 字节；PNG 可见 miHoYo 标志和提示文字。另一个启动动画帧 213 同样有 18 个绘制，事件 25 / 99 / 143 通过。进程随后自行发送 SIGKILL，尚未到达可操作游戏场景。
- **终末地回归通过。** 最终 SO 进入已有角色场景，截取第 9261 帧；468 个绘制，事件 185 / 1312 / 2367 回放通过，读回 9,231,360 字节，PNG 已确认角色、环境和 HUD。保留原始交换链的竖向图像方向。
- 不将“文件生成”“启动画面可回放”当成绝区零完整兼容。没有清理游戏数据、登录态、协议状态或修改游戏库；没有修改 SusFS 配置。

## 实现

RenderDic 基于 `dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c`，改动仍在工作树。

1. `aarch64_thunk_hook.h`：新增窄范围 ARM64 短入口处理。此设备 Vulkan loader 导出为 `BTI c; B implementation`，只有 8 字节。使用单条 4 字节直接分支到近地址跳板，不扩大覆盖范围；对明确匹配的 `PACIASP + SUB sp` / `STP [...sp]!` 实现入口，在帧分配处安装分支，覆盖引擎预先缓存的实现指针。保留 BTI、恢复原映射保护；处理原 LR 签名和回调签名，未知形式继续现有 fallback。
2. `android_hook.cpp`：Vulkan 优先尝试上述处理。全部 API 入口已 inline 挂接时，仅在 Vulkan loader 上保留避免重复加载层所需的 `android_dlopen_ext` 导入处理，不再遍历修改全部应用/SDK 导入。失败路径仍保留原有 GOT/dlsym fallback。保留从 libdl GOT **读取** `__loader_dlopen` 的自加载路径，删除未注册的 dlopen 漏斗实验函数。
3. `vk_get_funcs.cpp`：捕获期间，两个 memory-properties API 均不再报告 `LAZILY_ALLOCATED` 能力，保留类型下标和堆。层已有的图像改写会移除 `TRANSIENT_ATTACHMENT`；继续报告 lazy 能力使 GFL2 Unity 走不匹配的内存分配路径。实测修复前 D24S8 深度图像未绑定内存、view 创建失败，随后 Adreno framebuffer 路径崩溃；修复后正常进入场景并回放。
4. `posix_libentry.cpp`：保留此前的 `sandboxed_process` 跳过库 hook，以及同步注册与 15 **毫秒**等待。删除实验标记，避免将未经验证的反篡改推测写成确定因果。

未添加驱动 present hook、全局 dlopen 漏斗、延迟 hook、SO 改名或反检测字符串清洗。诊断期间添加的 image/view/bind 日志已移除；交付 SO 不含这些临时改动。

## 对交接假设的修正

GFL2 无需写其受保护的 Unity GOT，也无需直接改 Adreno：loader 的短入口和缓存指针问题可在 loader 处解决。引擎成功进入层之后，还必须修复 transient/lazy 内存能力不一致；仅解决注入不足以进入游戏。

绝区零的 ExternalUA timeout 在未附加且能进入标题的对照运行中也存在。因此它本身不能证明退出原因，日志中的 OAID 子进程 `killProcess` 也不能作为主进程自杀证据。

最终版本使用独立 tracefs instance 短时记录 `signal_generate`，得到：

```text
Thread-22-18774 ... signal_generate: sig=9 errno=0 code=0
  comm=com.miHoYo.Nap pid=18444 grp=1 res=0
user PC: 0x77165b7630 -> libil2cpp.so file offset 0x538b630
```

对应指令前一条为 `svc #0`。这次明确是游戏内线程发信号杀死主进程，非系统 OOM 或 RenderDoc 原生崩溃。仍未确定该线程的判定条件；“SO 特征被检测”“协议 stale 导致杀进程”均不能据此认定。单独关闭 GLES 层以及缩小导入 hook 范围均未消除退出。独立 tracing instance 已删除，全局 tracing 保持关闭。

后续应围绕该调用点和未附加对照追踪触发条件，避免继续按协议超时猜测，或在没有证据时清数据、改名层库。当前未实现绝区零游戏内截帧。

## 构建与测试

Lima `rdoc-build` / Rosetta / Linux x86_64 NDK r16b，API 23、arm64-v8a、interceptor 开启。修改后 touch 相关源文件，确认构建日志确实编译 `android_hook.cpp`，并检查导出 SO 哈希变化。

新增 `renderdic/util/test/android/short_thunk.cpp` 与说明：覆盖分支边界、前/后向短入口、PAC 回调、未知序言不修改、BTI 保留、缓存 GIPA/CreateInstance 指针以及真实 Vulkan 实例创建/销毁。NDK 30 ARM64 真机普通构建和 `-mbranch-protection=standard -Wl,-z,force-bti` 构建均通过。测试工具链只用于测试程序，交付层仍使用 NDK r16b。

最终完整 SO SHA-256：`53c256927a6d94b23d875355c34fb6a2a58878a5aacd01d5a3ee352c49d5e7b5`。

分发 stripped SO SHA-256：`367429dc57669652e9de613bbe183dfa0c44ceca57cd548e79526accd4fffcad`。

Build ID：`000aeb19b5638010b07d08357fef30f6e39e106d`。完整/stripped 的运行时节一致；详细源码指纹、工具链和工具哈希记录在 `tools/BUILD_INFO.json`。设备 BUILD_INFO 已按完整 SO 更新。

ZIP：`local/lima-build/parasite_v0.5.0_lima_20261002-150644.zip`，9,472,726 字节，SHA-256 `2565f96c9b8a5138e02254ed755efca6db3f9863944778b9c7f541943dcf9b12`。CRC、内含层/工具与仓库文件哈希、BUILD_INFO 绑定均通过；无 src 目录。未刷 ZIP、未重启设备。

## 本地证据

所有 RDC、PNG、触发/回放日志、构建日志与信号记录在 `local/capture-compat-20261002/`（不入 Git）。

| 捕获 | RDC 文件 | 字节数 |
|---|---|---:|
| GFL2 最终场景 | `com.Sunborn.SnqxExilium_2026.10.02_23.03_frame847.rdc` | 166402911 |
| GFL2 首次场景 | `com.Sunborn.SnqxExilium_2026.10.02_22.50_frame3369.rdc` | 163968408 |
| 绝区零启动 logo | `com.miHoYo.Nap_2026.10.02_22.56_frame84.rdc` | 2166739 |
| 绝区零启动动画 | `com.miHoYo.Nap_2026.10.02_22.56_frame213.rdc` | 5282873 |
| 终末地最终回归 | `com.hypergryph.endfield_2026.10.02_23.07_frame9261.rdc` | 490197348 |

GFL2 最终场景证据：`gfl-final-trigger.txt`、`gfl-final-verify.log`、`gfl-final-replay.png`。绝区零证据：`zzz-logo-verify.log`、`zzz-logo-replay.png`、`zzz-later-verify.log`、`parasite-zzz-trace/`。绝区零两个启动 RDC 来自清理诊断后的前一轮 SO `a1470849…`；最终 SO 的信号诊断复现了相同退出。

最终 SO 再次回放绝区零 logo RDC 通过，记录为 `zzz-logo-final-verify.log`。终末地回归记录为 `endfield-final-trigger.txt`、`endfield-final-verify.log`、`endfield-final-replay.png`。

GFL2 最终 RDC SHA-256：`4d1cb20f7cfb885e266b12e158703dc6c37316f2abf503158cf8f027009f4213`。

绝区零 logo RDC SHA-256：`270e43bed5f3ec2b144a0be0d374f558f62101d2a712921ac030b1340d89655e`。

终末地回归 RDC SHA-256：`af8ba0d89731f104746962d700b6d88034b836d2d7639b63d90a70c58017b4e3`。

本轮开始的设备层备份：`/data/adb/parasite/backups/short-thunk-20261002/`；更早 Lima 基线仍在 `/data/adb/parasite/backups/dlopen-funnel-20261002/`。源码继承改动已另存 `renderdic-before.patch`，便于区分本轮改动。

收尾已执行 disarm 并选择 `com.hypergryph.endfield`；所有受测目标均停止、投送层已移除，agent PID 16632 继续运行。最终完整 SO 保留在模块 tools 中，配置和日志见 `final-device-status.txt`。没有提交或推送 Git。未进行此次最终版本的长时间稳定性或异环回归测试。
