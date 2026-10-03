# 碧蓝航线无 overlay 修复（2026-10-04）

## 现象

设备 `HA29QMVJ`（Android 15、Adreno 830）。武装 `com.bilibili.azurlane` 后启动游戏，左上/右上角没有出现预期的 RenderDoc overlay 与帧计时；历史上也只有绝区零、明日方舟：终末地产生过 RDC 捕获，碧蓝航线从未成功。

## 定位

层库确实被加载（`/proc/<pid>/maps` 有 `libVkLayer_Parasite.so`，且游戏进程打开了 `Android/media/com.bilibili.azurlane/files/RenderDoc/RenderDoc_app_*.log`），但层日志显示：

- `EGL_ANDROID_GLES_layers detected, disabling EGL hooks - GLES layering in effect`、`Not registering OpenGL hooks for Android`：游戏是 GLES 渲染（老 Unity），检测到系统的 GLES 层机制后，层放弃了自带 EGL hook；
- 唯一注册的捕获设备来自 `caller=/system/lib64/libhwui.so` 的 Vulkan 实例，即只接管了系统 UI 渲染器，游戏自己的 GLES 帧无人捕获——所以无 overlay、无捕获。

原因：Android 的 EGL 加载器把 `gpu_debug_app` / `enable_gpu_debug_layers` 等 settings 当作**门控**，而要装载的 GLES 层库列表读取的是系统属性 `debug.gles.layers`。武装时只写了 `settings put global gpu_debug_layers_gles`（该键在此机制里并非层列表来源），从未设置 `debug.gles.layers`，因此 EGL 侧从未装载层库；Vulkan 游戏（绝区零、终末地）走 Vulkan 层路径不受影响，这就是问题只在 GLES 游戏上暴露的原因。

对照实验：手动 `setprop debug.gles.layers libVkLayer_Parasite.so` 并重启游戏，层日志立即出现 `Initialising Android GLES layer`、`Adding OpenGLES frame capturer`，overlay 出现（`Capturing OpenGLES. Frame: 5216. 16 ms (59 FPS)`）。

## 修复

`rdoc.sh` 的 `cmd_arm` 在 settings 门控块内追加 `prop_set debug.gles.layers "$_deploy_file"`，取当前激活目标的投送文件名（与 `gpu_debug_layers_gles` 的取值一致；App 调 `arm` 不带参数，`first_target()` 即激活目标）。解除路径原有清理列表已包含该属性，无需改动。

`scripts/test_layer_deployment.py` 的测试桩让 `setprop` / `resetprop` 记录参数，新增断言：arm 后记录 `debug.gles.layers libVkLayer_Parasite.so`，disarm 后最后一次该属性记录为清空。8 项测试全部通过。

## 实机验收

推送修改后的 `rdoc.sh` 到 `/data/adb/modules/parasite/bin/`，执行 `rdoc.sh disarm` → `rdoc.sh arm`：`getprop debug.gles.layers` 返回 `libVkLayer_Parasite.so`。启动碧蓝航线，新层日志包含 `Initialising Android GLES layer` 与 OpenGLES frame capturer，截屏确认左上角 overlay：`Capturing OpenGLES. Frame: 1514. 16 ms (60 FPS)`。

多目标行为不变：属性只被 EGL 加载器在应用创建 EGL 上下文时读取，纯 Vulkan 渲染的应用不受影响；切换兼容设置后仍需重新武装生效（属性值在 arm 时固化）。

## 正式整合（同日后续）

一行属性修复只解决「层加载 + overlay」。随后对整条 GLES 截帧链路做了实测与正式整合。

### 链路实测（碧蓝航线，标题画面）

- socket 触发（配置 trigger_mode=socket）：`rdoc.sh trigger 1` 一次成功，产出 `com.bilibili.azurlane_2026.10.04_01.07_frame53658.rdc`（40.9 MB）。层日志显示 `gl_driver.cpp` 的 GL capturer 完成 `Starting capture / Finished capture`（93.6 MB 压缩到 41 MB），`Written to disk` 落在标准 media 目录；期间 hwui 的 Vulkan 捕获者已自行注销，无「GL 触发重定向到 Vulkan」干扰。
- prop 触发（auto 模式第一跳）：`rdoc.sh trigger 1 prop` 同样成功（frame57337，秒级）。
- 产物发现：两条捕获均出现在 status `captures` 数组（发现逻辑只按目录与 .rdc 后缀，无 API 过滤）。
- 缩略图 / 回放：`rdoc-capture thumbnail` 对 GLES 产物生成 20 KB PNG，内容为标题画面真帧。

### 模块侧

- `rdoc.sh` cmd_arm：`debug.gles.layers` 与 `gpu_debug_layers_gles` 改为本次 arm 全部目标的去重部署名逗号列表（EGL 加载器接受逗号分隔多库名，缺名自动跳过），覆盖多目标 deployment_name 不一致的场景；status 与 `control state` 的 `props` 新增 `gles_layers` 字段。
- `rdoc-compat.sh` compat_status：`engine_capture` 增加 GLES 证据分支（`Initialising Android GLES layer` + `Adding OpenGLES frame capturer`），新增 `graphics_api` 字段（vulkan / gles / unknown）标注证据来源。
- WebUI 状态区新增 `debug.gles.layers` 显示。
- `scripts/test_layer_deployment.py`：测试桩记录 setprop/resetprop 参数；断言 arm 设置属性、disarm 清空、多目标逗号列表；9 项全过。

### App 侧

- `parasite.dart` 解析 `propGlesLayers`；控制页状态明细卡新增 `debug.gles.layers` 行。
- 兼容设置「本次运行状态」改为「引擎捕获层：已观察到引擎注入及层初始化（Vulkan/GLES）」，按 `graphics_api` 标注证据来源（旧模块无该字段时退化为原文案）。
- 预览 mock 与测试同步；flutter analyze 无问题，57 项测试全过。

### 端到端验收（实机）

- 按更新规程（备份 → 停 agent → 复制 → 校验 → 重启 agent）部署三个模块文件后：`control state` 返回 `props.gles_layers=libVkLayer_Parasite.so`；碧蓝航线运行中 compat 报告 `engine_capture=observed, graphics_api=gles`（修复前永远 unknown）。
- Vulkan 回归：切换终末地 arm → 启动，层日志出现 Vulkan 捕获者注册与 `Initialised capture layer in Vulkan instance`，compat 报告 `observed, vulkan`；恢复碧蓝航线武装。两 API 互不干扰。
- App 实机 UI：状态明细卡显示 `debug.gles.layers = libVkLayer_Parasite.so`；兼容页显示「已观察到引擎注入及层初始化（GLES）」。

