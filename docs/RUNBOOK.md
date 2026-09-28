# RenderDic KSU 截帧 Runbook（联想 TB322FC / Android 15 / NTE 验证）

目标：在 SukiSU Ultra root 的原厂 Android 15 上，对 release 构建、非 debuggable 的游戏
（已验证：异环 NTE `com.hottagames.yh.laohu`，UE 引擎 + 腾讯 TP 系保护）做隐藏式截帧。

## 已验证的最终配方（hide 判定：进入游戏 122s 存活，TP 无感）

### 设备前置
- SukiSU-Ultra 3.1.9（自带 `/data/adb/ksu/bin/resetprop`）+ susfs v1.5.9 内核模块
- root 授权给 adb shell（su）

### 属性链（最小集，测试结束务必清理）
```
su -c '/data/adb/ksu/bin/resetprop ro.force.debuggable 1'   # 打开 GraphicsEnv 层加载门控
```
- **不要**设 ro.debuggable=1 / ro.secure=0 / ro.adb.secure=0 / dalvik.vm.dex2oat-flags：
  实测 zygote 带这些状态启动后 layer 门控反而失效（原因未查清），且暴露面更大。
- `settings put global art_verifier_verify_debuggable 0` 可选（GLES 层加载实测不需要）。

### Settings 门控（gpu_debug，走 IPC，进程内 TP 拦不到）
```
settings put global enable_gpu_debug_layers 1
settings put global gpu_debug_app com.hottagames.yh.laohu
settings put global gpu_debug_layers_gles libVkLayer_GLES_RenderDoc.so
settings put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture   # vulkan 游戏才需要
```

### layer .so 的放置（关键决策：放游戏自己的 native lib 目录）
- 位置：`/data/app/~~xxx/com.hottagames.yh.laohu-yyy/lib/arm64/libVkLayer_GLES_RenderDoc.so`
- `chown system:system`、`chmod 644`、`chcon u:object_r:apk_data_file:s0`（apk_data_file 是
  untrusted_app 可执行映射的上下文；shell_data_file 会被 SELinux 拒绝 → 假成功/直接死）
- 该目录在 LayerLoader/Vulkan loader 的搜索路径里（app nativeLibraryDir），且对模块来源审计是
  "游戏自带库"本尊，比 /data/local/tmp 更隐蔽。
- push 时先推 /data/local/tmp 再 su cp（adb push 对 system 属主目录会假报成功）。

### 已知机制事实（本机型实测）
1. **wrap.<pkg>+LD_PRELOAD 不可用于 renderdoc 本体**：renderdoc 的 GetEnvVariable 是 spawn
   getprop 子进程实现的，LD_PRELOAD 被继承 → getprop 递归炸弹（端口 38920→38927 耗尽），
   应用 10s 内退出。wrap 属性只可用来传纯环境变量或 preload 不 spawn 子进程的 hider。
2. **NTE(UE) 的 GL 路径绕过系统 libEGL**：yhwrapper 直连 vendor 驱动（进程内无 libEGL 日志，
   无 "Debug layer list"/"GLES layer found"）。因此：
   - GLES layering（层链）不接游戏帧 → 无 overlay、TriggerCapture 无效；
   - 但 layer so 仍会被加载（游戏 wrapper 扫描 libVkLayer_* 时误抓），进程稳定。
3. **经典 inline hook 路线（debug.rdoc.IGNORE_LAYERS=1）**：hook 注册成功但
   `glEGLImageTargetTexture2DOES` 真实指针查找失败（libEGL 壳不导出该符号）→ wrapper 调空指针
   → HWUI/GameThread SIGSEGV（v1.44/v1.46 官方 so 均崩）。
4. **修复**：renderdoc fork（D:\Projects\renderdoc，feature/renderdic_customhook 分支）已打补丁：
   `GLHook::GetUnsupportedFunction` 增加 GLES shim 链（libGLESv3/v2/v1_CM）dlopen+dlsym 兜底。
   构建产物：`build-android-arm64/librenderdoc.so`（构建命令见下）。
5. **Android 15 上 libnativeloader 在 /apex/com.android.art**，任何 root 模块都无法覆盖 APEX
   → 2021 文章"改 libnativeloader"路线彻底死亡。
6. debug.gles.layers prop（免 settings、免 root）对普通应用有效（计算器/newskyer/Unity 验证），
   可用于无对抗目标的快速调试；对 NTE 无效（游戏绕过 libEGL，见 2）。

### 截帧流程（PC 端，Windows）
1. 部署（见 scripts/setup_nte.ps1）：属性链 + settings + layer so 入 lib 目录
2. am start 启动游戏 → 点击"进入游戏" → 2 分钟监控确认存活（scripts/monitor 逻辑）
3. PC 端 python 3.13 + 官方 pymodule v1.44（Axonsin/renderdic release，协议 v9 兼容）：
   `scripts/capture_nte.py attach` — CreateTargetControl(u, 38920) → TriggerCapture → 收 NewCapture
4. `adb pull <cap.path>` 拉取 .rdc，qrenderdic.exe 打开验证回放
5. 清理（scripts/cleanup_nte.ps1）：属性还原 0、settings 全清、lib 目录 so 删除

### 版本配对
- 设备 so：官方 v1.46（renderdoc-apk-mirror），协议 TargetControlProtocolVersion=9
- PC host：renderdic.dll（fork v1.46）/ pymodule：官方 v1.44 或 v1.46 py3.13，同为协议 9
- 注意：官方 v1.44 so 有第 3 条的崩溃 bug；v1.46 未单独验证该 bug 是否修复（fork 补丁版最稳）。

## 待办 / 后续
- [ ] 用 NDK 构建移植版 hider（Zygisk_renderdochider 的 hide_* 套件，standalone so，
      wrap+LD_PRELOAD 加载，config so_pattern 匹配 libVkLayer_GLES_RenderDoc）
- [ ] renderdic fork 安卓加固：IGNORE_LAYERS 自动探测 preload、socket 名/端口改_random、
      debug.rdoc 前缀改名、full strip
- [ ] TP 长时游玩稳定性观察（当前仅 2 分钟判定通过）

## NTE 截帧的未解问题（2026-09-28 状态）

隐藏判定已通过，但 NTE 截帧尚未打通。已定位的完整因果链：
1. NTE 的 `libyhwrapper.so` 运行时用 dlsym 替 UE 解析 EGL 函数 → UE 的 swap 调用
   （eglSwapBuffers/WithDamage）绕过 PLT/GOT hook，capture 触发标志无人消费。
2. settings 门控（GraphicsEnv debugLayerEnabled = prctl(PR_GET_DUMPABLE)）对 NTE 恒为关闭
   （疑似 TP 早期清 dumpable，或 Lenovo HyperEngine 游戏识别；禁用 hyperengine 无效），
   因此 GLES/Vulkan layering 的 layer 路径不装载。layer so 实际是被游戏自身
   wrapper 扫描 `libVkLayer_*` 时"误抓"进进程的（这也解释了稳定无 overlay）。
3. 官方 so（v1.44/v1.46）经典 inline hook 路线存在两个稳定 bug（已在 fork 修补）：
   - `GLHook::GetUnsupportedFunction` 对 shim 不导出的扩展函数（如
     glEGLImageTargetTexture2DOES）返回 NULL → wrapper 调空 → SIGSEGV；
     修补：增加 libGLESv3/v2/v1_CM shim 链 dlopen+dlsym 兜底（gl_hooks.cpp）。
   - `WrappedOpenGL::DeleteContext` 对未跟踪 context（hook 生效前创建）解引用
     NULL shareGroup → SIGSEGV；修补：shareGroup 判空（gl_driver.cpp）。
   - 另：`hooked_dlsym` 改为无条件注册（dlsym 解析的指针绕过 PLT hook 的兜底）。
4. 剩余路径（按优先级）：
   a. 补齐 interceptor-lib（inline hook，需 LLVM 4.0 精确版本交叉构建——官方 CI 在
      ubuntu 镜像内置；建议 WSL 或 linux 容器里按官方 CI 脚本构建，产物替换即可）；
   b. 或逆向 yhwrapper 的解析表，确认其 dlsym 的 handle 来源后针对性 hook；
   c. 或测试官方 qrenderdic GUI 完整 Launch 流程（会多推 conf/CAPOPTS，可能有差异）。
5. 环境注意：运行时 resetprop + `ctl.restart zygote` 与开机脚本方式行为不一致；
   ro.debuggable=1 / ro.secure=0 / ro.adb.secure=0 / dex2oat-flags 全开时 settings 门控
   反而失效（原因未查清），保持只设 ro.force.debuggable=1。

## 本仓库结构
- `tools/libVkLayer_GLES_RenderDoc_patched.so` — fork 补丁构建（arm64, stripped），
  构建命令：见 renderdic 仓库 `build-android-arm64/`（cmake+ninja+NDK r30）
- `scripts/setup_nte.ps1` / `cleanup_nte.ps1` / `capture_nte.py` — 一键部署/还原/截帧
- `module/` — KSU 兼容模块壳（customize.sh，非 Magisk update-binary）

## 2026-09-28 深度攻坚更新：QGL GLES-on-VK 真相与 VK 层路线

### 颠覆性因果链修正（IDA + simpleperf + tombstone 实证）
1. **libyhwrapper.so 无罪**：纯 JNI 转发壳，全库 0 个 egl*/gl* 符号（导入表/dynsym/字符串
   三重验证，交叉复核确认）。真正主库 = libUnreal.so（yhwrapper nativeLoadLibrary dlopen，
   运行时 logcat 行 "load ===> <路径>" 可直接读到）。
2. **NTE 的"GLES"实际是高通 QGL（GLES-on-VK）**：simpleperf 采样 RHIThread 调用栈出现
   qglinternal::vkCmd* ；渲染命令与 present 全部走 vulkan.adreno.so。GLES 上下文仅 Aux
   （视频/插帧）。
3. **present 不经过任何可钩的 EGL 入口**：系统 libEGL 与 vendor libEGL_adreno 的
   eglSwapBuffers（GOT 重写 + dlsym 拦截 + 内联钩三路全布防）均零命中——present 是 QGL
   内部直接提交 Vulkan。

### 本轮落地（renderdic fork 提交 0dce0b0f1）
- **interceptor-lib BTI/PAC 修复**：识别 HINT 空间指令；入口保留 paciasp/bti；跳板间接跳回
  槽写 bti。修复前所有内联钩在 Android 15 全部失败（hint #25 unhandled）。
- **入口自 GOT 跳过**：dl_iterate 回调跳过导出库自身（libEGL 内部驱动加载路径自重入
  egl_init_drivers 死锁根因）。
- **dlsym 放宽**：RTLD_DEFAULT/RTLD_NEXT 与解析落点在 libEGL_adreno 的钩子符号返回包装器。
- **vendor swap 内联钩**：sphal 命名空间不可 dlopen，经 /proc/self/maps + 磁盘 dynsym 定位
  libEGL_adreno 的 swap 族并内联钩（eglGetDisplay 后触发）。
- **vkCreateInstance 注入（一次性）**：注入 VK_LAYER_RENDERDOC_Capture；进程内多个 VK 实例
  （qgl 主实例 + frameest 辅助实例）只链第一个，混链会崩。
- **DESTROY_IMPL 外来句柄守卫**：frameest 预层资源销毁不再崩（vkDestroyPipelineCache/
  Pipeline 实证）。
- 实测：游戏带完整捕获武装稳定运行（10-25 分钟，TP 无感，零崩溃），但截帧仍未完成。

### 剩余缺口与下一步（按优先级）
1. **QGL 内部 present 的拦截**：层已在实例链中且初始化成功
   （"Initialised capture layer in Vulkan instance"），但 present 走 QGL 内部路径绕过
   loader 包装链。下一步：内联钩 libvulkan.so 的 vkQueuePresentKHR（BTI 修复已就位），
   在钩子内查询已武装层的资源管理器执行捕获逻辑（swapchain 经 loader 创建应已被层跟踪）。
2. TP 对 debug.vulkan.layers 全局属性敏感（设置后 2 秒干净退出）——避免全局属性足迹；
   /data/local/debug/vulkan 隐式层目录该 loader 不扫描。
3. libframeestimationVK/GL、libMFRC_SDK、libPatcherSDK 与层的兼容性需持续观察。
4. 部署 so 路径不变；WSL 构建配方（JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64 +
   android-ndk-r16b + llvm install_arm64）见 renderdic 仓库构建记录。
