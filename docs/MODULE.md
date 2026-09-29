# RenderDoc Hider 插件（KSU / SukiSU）使用与实现说明

这是一个 KernelSU / SukiSU Ultra 模块：在管理器里打开模块的 **WebUI**，选好目标应用、武装，
之后**在手机上就能完成截帧**，不需要 PC。本文只讲插件这一层；PC 侧的脚本流程（`scripts/`）仍然
保留，适合批量/可复现的跑法。

设计前提：**未武装时模块完全惰性**。没有 `post-fs-data.sh` / `service.sh`，不写属性、不碰任何
应用目录，开机无任何足迹；所有动作都由 WebUI / action 按钮 / 命令行显式触发。

## 安装

```sh
bash scripts/build_module_zip.sh          # 产出 local/KSU_renderdochider_v0.3.0.zip
```

然后在 SukiSU Ultra 管理器「模块 → 从存储安装」选择该 zip（或 `ksud module install <zip>`）。

> **注意：KernelSU 把新模块先解压到 `/data/adb/modules_update/`，重启后才生效。**
> 不想重启时（本次实测用的方法）：
> ```sh
> su -c 'cp -a /data/adb/modules_update/KSU_renderdochider/. /data/adb/modules/KSU_renderdochider/ \
>        && rm -rf /data/adb/modules_update/KSU_renderdochider \
>        && rm -f /data/adb/modules/KSU_renderdochider/update'
> ```
> 管理器刷新后即可看到模块卡片、WebUI 按钮和 action 按钮。

## 模块结构

```
module/
  module.prop            模块卡片；description 会被脚本改写为当前状态（已武装/未武装 + 目标）
  customize.sh           安装：设置权限、生成 /data/adb/rdoc_hider/config.sh
  action.sh              卡片上的 action 按钮：是"武装/解除"的开关
  uninstall.sh           卸载：删除已投送的层、还原属性/settings、清理 /data/adb/rdoc_hider
  bin/rdoc.sh            全部动作的唯一实现（status/arm/disarm/trigger/launch/captures/delete/log/set/action）
  bin/rdoc-trigger       arm64 静态小工具：在设备上直连层的 target control 抽象 socket 触发截帧
  bin/rdoc-agent.sh      root 侧代理：手机 App 通过它执行 rdoc.sh（本 ROM 上应用看不到 su）
  src/rdoc_trigger.c     上面这个工具的源码（CMakeLists.txt 同目录，NDK 交叉编译）
  webroot/index.html     WebUI（单文件，内联 CSS/JS，无外部依赖）
  tools/libVkLayer_GLES_RenderDoc.so   要投送的捕获层（打包时从仓库 tools/ 拷入）
```

配置与状态放在 **`/data/adb/rdoc_hider/`**（模块目录之外），升级模块不会重置。

## WebUI 能做什么

- **寄生目标**：列出已安装的用户应用（图标 + 名称 + 包名，支持搜索），点一下即切换目标。
  配置里支持多个包名（空格分隔），但卡片与启动/截帧只用第一个作为"主目标"。
- **武装**：设 `ro.force.debuggable=1`、写 `gpu_debug_*` settings，并把层 `.so` 拷进目标应用的
  `lib/arm64/`（`chown/chmod/chcon` 尽力而为，随后以目录列表状态为准）。
- **解除**：强停应用、从 lib 目录删除层、还原属性与 settings。
- **启动应用**：`monkey -c LAUNCHER` 解析启动 Activity（可用 `launch_activity` 覆盖）。
- **截帧**：调用 `bin/rdoc-trigger`，等 `.rdc` 落盘后把路径显示出来（默认最多等 90 秒）。
- **状态 / 产物 / 日志**：属性现状、层哈希、lib 目录、进程 pid、target control 端口；
  产物列表（大小/时间，可单条删除或全部删除）；层相关 logcat 行。

命令行等价物（都在设备上以 root 运行）：

```sh
sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh status
sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh arm
sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh launch
sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh trigger 1
sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh disarm
```

配置项（`/data/adb/rdoc_hider/config.sh`，或用 `rdoc.sh set <key> <value>` 改）：

| key | 默认 | 含义 |
| --- | --- | --- |
| `targets` | `com.hottagames.yh.laohu` | 空格分隔的包名列表，层会被拷进每个包的 `lib/arm64` |
| `settings_gate` | `1` | 是否同时写 `enable_gpu_debug_layers` / `gpu_debug_app` / `gpu_debug_layer_app` / `gpu_debug_layers*` |
| `force_debuggable` | `1` | 武装时设 `ro.force.debuggable=1`（打开 GraphicsEnv 的层加载门控） |
| `so_file` | `libVkLayer_GLES_RenderDoc.so` | 从 `tools/` 里投送哪个文件 |
| `trigger_wait` | `90` | 截帧等待上限（秒） |
| `launch_activity` | 空 | 显式指定启动 Activity；留空则交给包管理器解析 |

## 两种触发模式（`trigger_mode`）

| 值 | 行为 |
| --- | --- |
| `prop`（层支持时用这个） | 写 `debug.rdoc.capturenow=<序号>[:帧数]`，层的 `Tick()` 每帧读一次属性，值一变就截帧。**不需要 socket、不需要那个 276KB 工具** |
| `socket` | 用 `bin/rdoc-trigger` 直连层的 target control 抽象 socket（下面的实现说明） |
| `auto`（默认） | 层的 `.so` 里有 `debug.rdoc.capturenow` 字样就先用属性模式，失败再退回 socket |

属性模式是给手机侧用的：App 只要 `setprop` 一句话。它依赖 2026-09-30 那次层改动
（`renderdoc/core/core.cpp` 的 `Tick()` 里读属性），旧层会自动被 `auto` 识别并走 socket
（`status` 里的 `layer.prop_trigger` 就是这个能力探测）。

另外新增 `debug.rdoc.overlay`（`0` 隐藏 / `1` 显示 / 空 = 层默认显示），用来开关游戏里那行
`Capturing Vulkan. ... Frame: N` 文字；它同样由层每帧读一次，所以改完立即生效。

## 设备端截帧是怎么做到的

层的 target control **不是 TCP 端口**：`renderdoc/os/posix/android/android_network.cpp` 用的是
抽象 unix socket，名字 `renderdoc_<port>`（层启动时日志里的
`Listening for target control on <port>`）。PC 之所以能用，是因为要
`adb forward tcp:<port> localabstract:renderdoc_<port>`；设备上没有 adb、没有 python，`nc`
也开不了抽象 socket，所以这里带了一个静态小工具 `bin/rdoc-trigger`。

协议是 renderdoc 的 stream serialiser（`SetStreamingMode(true)`）：
`u32 chunkID | u32 length(流模式下恒为 0，读取端忽略) | payload`。
握手 `u32 协议版本(9) | u32 名字长度 + 名字 | u8 kick`，截帧 `u32 帧数`。

**两条很容易踩、且失败时完全静默的规则**（都写在 `src/rdoc_trigger.c` 顶部）：

1. `EndChunk()` 会把流对齐到 **64 字节**（`ChunkAlignment`），收发两侧都是。
   所以**每个 chunk 必须从连接起点的 64 字节边界开始**，必须补零填充。
2. 层读取握手时会把 socket 里**已经缓冲的全部数据**一次性读走，而那块缓冲随读线程消失。
   因此**握手和截帧不能写在同一次 write 里**，必须先读到握手应答再发截帧。

配套事实：新客户端一连上，层会把**已存在的所有截帧**当成一批 NewCapture 重放给它，
所以 `rdoc-trigger` 会先记下握手阶段看到的历史路径，只把"触发之后出现的、不在历史里的"
路径当作本次结果。

另外，截帧是"下一帧呈现时完成"，所以目标应用必须在**出帧**状态（前台、有画面变化）。

## 本次实测（2026-09-30，设备 HA29QMVJ / Android 15 / Adreno 830）

| 步骤 | 结果 |
| --- | --- |
| `ksud module install` + 手动提权到 `modules/` | 模块卡片出现，`/data/adb/rdoc_hider/config.sh` 生成 |
| `rdoc.sh status` | 完整 JSON：目标、属性、lib 目录、pid、端口、产物列表 |
| `rdoc.sh arm` | 层投送成功，`ro.force.debuggable=1`、`enable_gpu_debug_layers=1`、`gpu_debug_app` 正确 |
| `rdoc.sh trigger 1` | `CAPTURE /storage/.../frame55677.rdc`，退出码 0 |
| `bin/rdoc-trigger -n 1` 直接调用 | `CAPTURE .../frame50944.rdc`，文件头 `RDOC`、585,659,493 字节 |
| `rdoc.sh disarm` | 属性回到 0/null，目标 lib 目录里只剩联想自带的 `libVkLayer_mfrc.so` |
| `action.sh` | 正向切换武装/解除，输出"状态：已解除" |
| `rdoc.sh delete <name>` | 单条产物删除成功 |

> 本次测试期间产生的 `.rdc` 产物仍留在设备上（每份 ≈580 MB，见 WebUI 产物列表）；
> 不需要时用 WebUI 的"全部删除"或 `rdoc.sh delete all` 清掉。

## 边界与已知限制

- **只对能加载层、且能出帧的应用有效。** NTE（UE + Vulkan）已验证；其他应用取决于是否走系统
  loader、是否响应 `gpu_debug_*` settings。GLES 应用另说。
- **武装会留下痕迹**：`ro.force.debuggable=1` 对进程内可见，层文件出现在目标应用的 lib 目录。
  解除会还原；但武装期间的痕迹无法回溯抹除。
- **截帧产物很大**（本机 ≈580 MB/帧，LZ4 已默认开启），且直接写在
  目标应用的 `Android/media/<pkg>/files/RenderDoc/`。别忘删。
- **不做隐藏保证**：本插件不包含 Zygisk 隐藏套件（`RUNBOOK` 里的隐藏判定是针对具体反作弊
  实测的结论）；susfs 之类的隐藏由你已有的模块负责。
- **层版本**：当前 `tools/` 里放的是 `28348bfd…`（28,938,872 字节，strip 过、带符号备份）。
  想换成新的"句柄守卫"版本（`705a14ed…`，见 `renderdoc/docs/HANDLE_GUARD_ANDROID.md`）：
  覆盖 `tools/libVkLayer_GLES_RenderDoc_patched.so` 后重新打 zip 即可，脚本不用改。
- **协议版本**：`rdoc-trigger` 硬编码协议版本 9（renderdoc 1.46）。换用其它 renderdoc 版本的层
  时，需要改 `src/rdoc_trigger.c` 里的 `PROTOCOL_VERSION` 重新编译。

## 手机 App（RD 控制台）

`app/` 是一个 Flutter 工程，作为模块的"大头设置 + 悬浮窗"界面；它不直接调 su，而是通过
`bin/rdoc-agent.sh` 这个 root 侧代理执行 `rdoc.sh`。安装、权限、已知问题和实测记录见
[APP.md](APP.md)。

## 维护说明（两个仓库的分工）

- 本仓库（KSU_renderdochider）：**部署与编排**——模块、脚本、文档、审计报告。设备上的一切
  操作（武装/截帧/清理）都在这里。
- `D:/Projects/renderdoc`（fork，分支 `feature/renderdic_customhook`）：**层的源码**——
  注入逻辑、句柄守卫、探针、strip 选项。在设备上跑出来的那个 `.so` 出自这里，所以改截帧逻辑
  只能改那边；本仓库 `tools/` 里只是它的构建产物。

## 重新构建

```sh
# 1) 层（WSL + NDK r16b，详见 RUNBOOK「流程固化」）
#    投送用：-DSTRIP_ANDROID_LIBRARY=On；排查崩溃时不要 strip
# 2) 设备端触发工具（NDK 交叉编译，产出自带 -static）
cmake -S module/src -B /tmp/rdoc-trigger-build \
  -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DCMAKE_BUILD_TYPE=Release
cmake --build /tmp/rdoc-trigger-build   # 产物拷到 module/bin/rdoc-trigger
# 3) 模块 zip
bash scripts/build_module_zip.sh
```
