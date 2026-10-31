# RenderDic KSU 截帧 Runbook（联想 TB322FC / Android 15 / NTE 验证）

> 历史排查记录。当前构建见 [BUILD.md](BUILD.md)，安装、升级与回滚见 [INSTALL.md](INSTALL.md)；本页的旧版本、旧哈希和早期 `make renderdoc` 配方不代表当前流程。历史验收见 [VALIDATION_0.5.0.md](../reports/VALIDATION_0.5.0.md)。

目标：在 SukiSU Ultra root 的原厂 Android 15 上，对 release 构建、非 debuggable 的游戏
（已验证：异环 NTE `com.hottagames.yh.laohu`，UE 引擎 + 腾讯 TP 系保护）做隐藏式截帧。

## 完整链路：一个 .so 从入盘到截帧（2026-10-15 补）

上面的配方是"要设哪些开关"，这一节讲"为什么这些开关缺一不可"——按实际执行顺序走一遍
`rdoc.sh arm` → 启动 → `trigger` 的全过程。所有引用的行号对应 `module/bin/rdoc.sh`。

整件事只有两个动作：**把 so 放进游戏目录**，**让游戏的加载器知道该加载它**。前者是文件操作，
后者是门控。

### 第 0 步：为什么"放进去"就有效

Android 给每个 app 一个私有 native 库目录，它天然在动态链接器的搜索路径里：

```
/data/app/~~<hash>/<pkg>-<hash>/lib/arm64/
```

往这里丢文件，游戏进程就"看得见"了——不改 APK、不重装、不 hook。但看得见 ≠ 会加载：
一个普通 `.so` 躺在那里没人理，能否被当作 layer 装载由第 3 步的门控决定。这也正是"寄生"的含义：
so 住在游戏自己的目录里、跑在游戏自己的进程里，模块在外面只负责**摆位置 + 开门**。

### 第 1 步：定位目录（无需 root）

`app_libdir()`（`rdoc.sh:103`）：

```sh
_p=$(pm path "$1" | head -1 | sed 's/^package://')   # → .../<pkg>-<hash>/base.apk
echo "$(dirname "$_p")/lib/arm64"                     # → .../<pkg>-<hash>/lib/arm64
```

`base.apk` 与 `lib/` 是**同一安装目录下的兄弟**，所以从 APK 路径退一层即可。`pm path` 普通进程可查。

### 第 2 步：拷进去（**整条链唯一需要 root 的地方**）

实测目标目录属性（2026-10-15，NTE）：

```
drwxr-xr-x 2 system system u:object_r:apk_data_file:s0  .../lib/arm64
```

两道**互相独立**的墙，缺一不可绕过：

1. **DAC 权限位**：`drwxr-xr-x`，属主 `system:system`。游戏自己跑在 `u0_aXXX`，只命中 `other`
   位的 `r-x`——**连游戏自己都写不进去**，这个目录不归它的 uid 所有。
2. **SELinux**：标签 `apk_data_file`，`untrusted_app` 域对其无写权限。**改成 777 也照样被拒**。

因此必须是 uid 0。模块的 agent 本身就是 root 进程，不需要 `su` 命令介入：

```sh
cp -f "$_so" "$_libdir/$_deploy_file"        # 366
cmp -s ...                                    # 367 逐字节校验，防止写坏
chown system:system ...                       # 368
chmod 644 ...                                 # 369
chcon u:object_r:apk_data_file:s0 ...         # 370 ← 最关键
```

`chcon` 分量最重：新文件默认标签不对，**链接器会拒绝加载**。所以 `rdoc.sh:388` 回读验证：

```sh
_state=$(ls -laZ "$_libdir/$_deploy_file")
case "$_state" in
  *apk_data_file*) echo "  $pkg: deployed ($_libdir)" ;;
  *) echo "  $pkg: deployed but unlabelled - loader may refuse: $_state" ;;
esac
```

#### 拷之前的三道前置检查

- **必须先杀游戏**（`rdoc.sh:365` `am force-stop`）：运行中的进程已把旧 `.so` mmap 进内存，
  替换文件会产生难以归因的故障。
- **Play 增量安装检测**（`rdoc.sh:351` → `install_mount_type`）：若该 app 由 Play 流式安装，
  `lib/` 挂在 `incremental-fs` 上，**连 root 都创建不了文件**。提前探明并给出可读报错，
  而不是让 `cp` 抛一个裸 errno（曾误报为 `cp: No such file or directory`）。
- **试探写**（`rdoc.sh:358`）：`touch .parasite-probe` 真写一次，失败即报 `libdir_unwritable`。

#### 部署名可以伪装（`deployment_file()`，`rdoc.sh:123`）

| 策略 | 落盘文件名 | 用途 |
|---|---|---|
| `parasite`（默认） | `libVkLayer_Parasite.so` | 自有命名 |
| `original` | `libVkLayer_GLES_RenderDoc.so` | 原生名 |
| `khronos` | 模仿 Android 自带 GPU 校验层名 | 反检测 |
| `random` | 每次 arm 随机新后缀 | 反检测 |

伪装名记入同目录的 `parasite-compat.conf`，**卸载时必须靠这条记录才能找回删除**——否则
`random` 部署的文件会永久留在游戏目录里。同时写入 `parasite-layer.conf`（层指纹：构建 ID、commit）。

### 第 3 步：开门——让加载器真的去加载它

文件就位只代表"可被找到"。Android 对第三方 layer 有严格门控，release 版非 debuggable 的
游戏默认**不会**加载任何层。要连过四关：

**关 1 —— `ro.force.debuggable=1`**（`rdoc.sh:397`）

决定系统是否给非 debuggable 应用开放 GPU layer 加载能力。这是 `ro.` 只读属性，`setprop` 会被拒，
所以必须用 **`resetprop`**——它绕过属性系统的只读保护，直接改写内存中的属性表。这是模块唯一
真正依赖 root 框架的能力；`resetprop` 在 KSU（`/data/adb/ksu/bin/`）与 Magisk
（`/data/adb/magisk/`）都存在，`rdoc-platform.sh:58` 的 `resetprop_tool()` 两个路径都探。

**关 2 —— Vulkan 侧四个 global settings**（`rdoc.sh:401`）

```sh
settings put global enable_gpu_debug_layers 1        # 总开关
settings put global gpu_debug_app    <游戏包名>       # 对谁生效
settings put global gpu_debug_layer_app <层所在包>    # 从哪个包的 lib 目录找
settings put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture
```

最后一行是**层名**，必须与 so 内导出的 layer 名一致。平台据此去 `gpu_debug_layer_app` 的
`lib/arm64` 找文件并加载。

**关 3 —— GLES 侧的两个额外设置（最容易漏的坑）**（`rdoc.sh:411`）

以上四个 settings **只管 Vulkan**。GLES 的 EGL 加载器不读 settings，只读一个属性：

```sh
settings put global gpu_debug_layers_gles "$_gles"
prop_set debug.gles.layers "$_gles"          # ← EGL 真正读的是这个
```

源码注释（`rdoc.sh:411-414`）专门记录了这个坑：该属性为空时，**纯 GLES 游戏会正常渲染但层
完全不生效**——没有 overlay、截不到帧，且**不报任何错**，是最难定位的失败模式。若用 `random`
伪装名，各目标名不同，故把所有本次产生的名字去重拼成逗号列表；加载器遇到不存在的名字会跳过。

**关 4 —— 清掉残留 nonce**（`rdoc.sh:422`）

`prop_set debug.rdoc.capturenow ""`：上一会话遗留的触发指令会让**下一个启动的游戏莫名截一帧**，
arm 时主动清空。

### 第 4 步：启动注入

启动游戏后，加载器读到属性链，把 `lib/arm64/<部署名>.so` mmap 进游戏进程，层的构造函数挂上
RenderDoc 的 hook，此后所有 `glDrawArrays` / `vkCmdDraw` 类调用被记录。

### 第 5 步：截帧（`cmd_trigger`，`rdoc.sh:461`）

两种触发路径：

- **属性**：`prop_set debug.rdoc.capturenow "<nonce>:<frames>"`，层在每帧末尾 `Tick()` 检查该
  属性，见到新 nonce 即开始抓。无需 socket、无需辅助二进制（需层已打 `prop_trigger` 补丁）。
- **socket**：层在游戏进程内监听一个**抽象 unix socket**（`renderdoc_<port>`，非 TCP 端口，
  `netstat` 看不到），设备侧客户端 `module/bin/rdoc-trigger` 连上去下指令。

`auto` 模式下先试属性、超时上限 30s，失败再退回 socket（`rdoc.sh:487` 注释说明为何要限制属性
尝试时长：避免调用方等两遍）。截完后 `collect_pending` 把游戏 RenderDoc 目录内的 `.rdc` 搬进
console app 的媒体目录统一展示。

### 第 6 步：还原（`_cmd_disarm_impl`，`rdoc.sh:437`）

1. 杀游戏
2. `remove_deployed_layer`：按固定名 + `parasite-compat.conf` 记录的伪装名删除，并清掉两个 conf
3. `ro.force.debuggable` 归 0
4. 五个 settings 全部清空（`enable_gpu_debug_layers` 置 0，其余四个 `delete`）
5. 七个属性全部清空：`debug.gles.layers`、`debug.vulkan.layers`、`debug.rdoc.IGNORE_LAYERS`、
   `debug.rdoc.injectfrom`、`debug.rdoc.foreigndestroy`、`debug.rdoc.capturenow`、`debug.rdoc.overlay`
6. 任一项清理失败会报 `ERROR: properties/settings cleanup incomplete; retry disarm` 而非静默通过

### 全链一览

```
 模块侧（agent，root 进程）                        游戏侧
 ═══════════════════════════                      ═══════════
 ① pm path 定位 lib/arm64            ← 无需 root
 ② am force-stop 杀游戏
 ③ cp 层文件入 lib/arm64             ← 需 root：权限位 + SELinux 双墙
    chown / chmod / chcon + 回读验证
 ④ resetprop ro.force.debuggable=1   ← 开加载门控（ro. 属性，只能改内存）
 ⑤ settings put gpu_debug_*          ← Vulkan 门
    prop_set debug.gles.layers        ← GLES 门（漏了则静默失效）
    prop_set debug.rdoc.capturenow "" ← 清残留 nonce
                                              ┌→ 启动游戏
                                              │  加载器读门控，允许装载层
                                              │  mmap lib/arm64/<部署名>.so
                                              │  层构造函数挂 hook，每帧 Tick() 待命
                                              └→
 ⑥ trigger ──── 属性 nonce ──────────────────→ 层见新 nonce，开始抓
              └── 抽象 socket ───────────────→
 ⑦ .rdc 落盘 → collect_pending 搬回 app 目录
 ⑧ disarm：删文件 + 5 settings + 7 属性全部归零
```

### 迁移相关结论

整条链中**除 `resetprop` 外没有任何 KSU 特有环节**，而 `resetprop` 的 Magisk 路径已在探测列表里；
`service.sh` 在 Magisk 同为 root 启动，`cp`/`chcon` 逻辑可原样沿用。主机侧路径
（`/data/adb/modules/parasite`、`/data/adb/parasite`）两者一致。唯一 KSU 专属功能是 `webroot/`
的 WebUI（依赖 `window.ksu` 桥），而 `cmd_packages` 已注明 shell 侧是 fallback，功能可由
App + `rdoc.sh` CLI 完全覆盖。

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
setprop debug.gles.layers libVkLayer_GLES_RenderDoc.so            # GLES 游戏必需（2026-10-04）
```

GLES 游戏的关键在最后一行：settings 只是门控，EGL 加载器要装载的层库列表读的是系统属性
`debug.gles.layers`（逗号分隔多库名，见 NDK「GLES layers」指南）。缺了它，GLES-only 游戏
（如碧蓝航线）里层会因检测到 `EGL_ANDROID_GLES_layers` 而放弃自带 EGL hook，只剩系统
UI（hwui）的 Vulkan 捕获者，无 overlay、无截帧。属性是全局的，多目标按部署名去重逗号列出；
`rdoc.sh` 的 arm/disarm 已自动设置/清理，截帧触发（prop nonce 与 socket 协议）与产物发现
对 GLES 均实测可用（2026-10-04，详见 docs/games/azurlane/AZURLANE_GLES_FIX_2026-10-04.md）。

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

### Play 增量安装（incremental-fs）与 PairIP（2026-10-10 实测定性）
- Play 流式安装把 `/data/app/~~hash/` 挂成 incremental-fs：**root 也无法在其中创建文件**，
  arm 的层复制必然失败（曾误报为 `cp: No such file or directory`）。检测：`mount | grep incremental-fs`，
  或模块 v0.11+ 的 status `install.fs` 字段。
- adb 全量重装后（`pm install -r`），安装来源变为 `com.android.shell`；带 PairIP 的应用
  （starMain 实测）启动即死：`com.pairip.licensecheck.LicenseActivity` 本地校验
  "Local install check failed due to wrong installer"，无崩溃日志、无对话框。卸载数据不减。
- 安装来源修复：root 停框架 → `abx2xml` 转出 `/data/system/packages.xml` → 改目标包
  `<package>` tag 的 `installer/installerUid/installInitiator`（= com.android.vending 与其 uid）
  和 `packageSource="0"` → `xml2abx` 原子换回 → `start`。改前必须备份。
- Play 商店页验证：显示「开始游戏/卸载」即识别正常；账号成就不受影响；后续 Play 更新由
  商店本尊提交会话，安装来源被写回真实值。**该类应用不可从 TapTap/APKPure 更新**。
- 手工流程仅适用于 v0.11 之前的模块；v0.11+ 一律走 App 内「修复安装」或
  `rdoc.sh repair start PKG`，见 [REPAIR_INSTALL.md](../reference/REPAIR_INSTALL.md)。

## 待办 / 后续
- [x] **KSU 插件化（2026-09-30）**：`module/` 变成可用模块（WebUI 选目标应用 / 附加 / 启动 /
  设备端一键截帧），设备端脚本与触发工具实测通过；见 [MODULE.md](../reference/MODULE.md)。
      剩下的是**界面本身未经人眼确认**：WebUI 只在 PC 上过了 JS 语法检查，需要你在管理器里
      打开看一眼布局与交互。
- [ ] 用 NDK 构建移植版 hider（Zygisk_renderdochider 的 hide_* 套件，standalone so，
      wrap+LD_PRELOAD 加载，config so_pattern 匹配 libVkLayer_GLES_RenderDoc）
- [ ] renderdic fork 安卓加固：IGNORE_LAYERS 自动探测 preload、socket 名/端口改_random、
      debug.rdoc 前缀改名
      （full strip 已在 2026-09-29 落地：`-DSTRIP_ANDROID_LIBRARY=On`，见文末「流程固化」）
- [x] **帧生成外来销毁已定性（2026-09-30）**：SDK 初始化失败后清理未初始化句柄字段。
      两种注入范围均为 19 次调用（9 丢弃 + 10 启发式转发）；这 9 次丢弃可归因泄漏为 0 个对象。
      守卫保留作兼容缓解，不能视为完整根治；见 [专项报告](../games/nte/NTE_HANDLE_AUDIT_2026-09-30.md)。
- [ ] SDK 上游修复 / 后续版本验证：初始化全部句柄并正确处理失败清理；地址形态守卫仍会转发
      指针形垃圾，不宣称任意运行条件安全。
- [ ] TP 长时游玩稳定性观察（当前仅 3 分钟判定通过）
- [ ] 回放环境：本机 NVIDIA 缺 `VK_QCOM_render_pass_shader_resolve`，需 Adreno 机器或设备端回放。
      .rdc 已是 LZ4 压缩后体积（capture 端默认开，`vk_core.cpp` 的 SectionFlags），如需更小可换
      ZSTD（读取端已支持），2026-09-29 决定本轮不动。

## NTE 截帧的未解问题（2026-09-28 状态）

> 历史归因更正（2026-09-30）：旧记录中“陈旧 wrapper / 跨实例 / 丢弃必泄漏”的说法均非当时证据
> 能推出的结论，以文末专项审计为准。`wrong pool` 只说明不属于当前类型池，未证明属于其他池；
> `IsMember` 只查边界，不查存活。非分派句柄是 opaque 值，8 字节对齐且大于 32 位只是本机启发式。

> **本节的"yhwrapper 直连 vendor 驱动 / GLES 路径"结论已被当晚更新推翻**：NTE 是纯 Vulkan 应用，
> present 走标准 loader 链。修正后的根因见文末「2026-09-28 深夜更新：真实根因」。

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
- `app/` — **手机 App（Parasite，Flutter）**：细分设置 + 悬浮窗；通过模块的 root 侧代理执行
  `rdoc.sh`（本 ROM 上应用看不到 su）。见 [APP.md](../reference/APP.md)
- `scripts/build_app.sh` — 构建/签名 APK（`local/parasite.apk`）
- `module/` — **KSU 插件本体**（WebUI + 设备端脚本 + 触发工具）：选目标应用、附加、启动、
  一键截帧都在管理器里完成，不需要 PC。详见 [MODULE.md](../reference/MODULE.md)
- `scripts/build_module_zip.sh` — 打可刷入的模块 zip（`local/parasite_vX.zip`）
- `tools/libVkLayer_GLES_RenderDoc_patched.so` — fork 补丁构建（arm64，stripped ~28.9MB）。
  构建环境：WSL `~/build-android-arm64`，NDK r16b + interceptor-lib(LLVM 4.0.1)，Makefile 生成器；
  投送用 `-DSTRIP_ANDROID_LIBRARY=On`，上机排查用**不要** strip（见文末「流程固化」）
- `scripts/setup_nte.ps1` / `cleanup_nte.ps1` / `capture_nte.py` — PC 侧一键部署/还原/截帧
  （模块化后仍保留：批量、可脚本化、以及模块覆盖不到的场景）
- `scripts/round.sh` — 一轮完整流程（部署→启动→点击→截帧→拉回→判读→产物校验）；
  `scripts/vkcheck.sh` — logcat 判读；`scripts/verify_rdc.py` — 产物校验（pymodule）
- `local/` — 本机产物（logcat dump、拉回的 .rdc、rdpy pymodule、模块 zip），gitignore

## 2026-09-30：插件化 + 设备端免 PC 截帧

`module/` 从"模块壳"变成可用插件；PC 侧脚本流程保留不变。同日又加了两样东西：层的
**属性触发**（`debug.rdoc.capturenow`）与 **overlay 开关**（`debug.rdoc.overlay`），以及给手机
App 用的 **root 侧代理**（`module/bin/rdoc-agent.sh`，因为这台 ROM 上 susfs 的 `try_umount`
把 KSU 的 su mount 从应用命名空间里摘掉，应用根本 exec 不到 `su`）。App 侧见 [APP.md](../reference/APP.md)。

### 关键事实：target control 在设备上是抽象 unix socket

`renderdoc/os/posix/android/android_network.cpp` 的 `CreateServerSocket` 走的是
`CreateAbstractServerSocket`，即 Linux 抽象命名空间 socket，名字 `renderdoc_<port>`
（`/proc/net/unix` 里显示为 `@renderdoc_38920`）。所以：

- PC 侧能连是因为 `adb forward tcp:<port> localabstract:renderdoc_<port>`；
- 设备上没有 adb/python，`nc` 也开不了抽象 socket，因此设备端触发必须自带客户端
  （`module/src/rdoc_trigger.c` → `module/bin/rdoc-trigger`，静态 arm64）。

### 协议两条静默失败规则（定位过程留下的教训）

1. **chunk 必须 64 字节对齐**：`EndChunk()` 在读写两侧都做 `AlignTo<ChunkAlignment=64>()`，
   即每个 chunk 起始于"从连接起点算起 64 的整数倍"。少补零就会让后续 chunk 错位，
   表现是"握手正常、截帧无反应"。
2. **握手与截帧不能同一次 write**：层读握手时会把 socket 里已缓冲的所有数据一次性读走，
   而该缓冲随读线程销毁 —— 后到的字节就丢了。必须先读到握手应答（chunk id 2）再发截帧。

另有两条实测行为：新客户端连上时层会把**已有截帧**整批重放（NewCapture），所以判定"本次截帧
成功"必须排除握手阶段见过的历史路径；截帧在**下一帧呈现**时完成，目标应用必须在出帧。

### 实测（设备 HA29QMVJ，Android 15，Adreno 830）

`ksud module install` → 手动从 `modules_update/` 提到 `modules/`（KSU 的暂存语义，避免重启）→
`rdoc.sh status/arm/launch/trigger/disarm` 与 `action.sh` 全部通过；设备端触发产出
`frame50944.rdc`（585,659,493 字节，文件头 `RDOC`）与 `frame55677.rdc`，未经过 PC。
细节、配置项、边界与重新构建步骤见 [MODULE.md](../reference/MODULE.md)。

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
- 实测：游戏带完整捕获附加稳定运行（10-25 分钟，TP 无感，零崩溃），但截帧仍未完成。

### 剩余缺口与下一步（按优先级）
> **第 1 条已被推翻**（"present 走 QGL 内部路径绕过 loader 链"是误判）：present 就是 vkQueuePresentKHR，
> 走 loader 层链；真正的问题是层没被启用（注入只做一次被探测实例吃掉），见文末更新。
1. **QGL 内部 present 的拦截**：层已在实例链中且初始化成功
   （"Initialised capture layer in Vulkan instance"），但 present 走 QGL 内部路径绕过
   loader 包装链。下一步：内联钩 libvulkan.so 的 vkQueuePresentKHR（BTI 修复已就位），
   在钩子内查询已附加层的资源管理器执行捕获逻辑（swapchain 经 loader 创建应已被层跟踪）。
2. TP 对 debug.vulkan.layers 全局属性敏感（设置后 2 秒干净退出）——避免全局属性足迹；
   /data/local/debug/vulkan 隐式层目录该 loader 不扫描。
3. libframeestimationVK/GL、libMFRC_SDK、libPatcherSDK 与层的兼容性需持续观察。
4. 部署 so 路径不变；WSL 构建配方（JAVA_HOME=/usr/lib/jvm/java-8-openjdk-amd64 +
   android-ndk-r16b + llvm install_arm64）见 renderdic 仓库构建记录。

## 2026-09-28 深夜更新：真实根因 = 层注入只做一次，被启动早期探测实例吃掉

### 推翻的旧结论
- 旧判断："NTE 是 QGL(GLES-on-VK)，present 绕过 loader 包装链，需要去钩 QGL 内部提交"。
- 现结论：**NTE 是原生 Vulkan 应用**。游戏用的是 `com.epicgames.unreal.GameActivity`
  （GameActivity 本身是 Vulkan-only 的活动类），经系统 loader(`/system/lib64/libvulkan.so`)
  → ICD(`/vendor/lib64/hw/vulkan.adreno.so`) 渲染；present 就是标准 `vkQueuePresentKHR`，
  走 loader 层链，**没有任何东西绕过它**。GLES 上下文只服务辅助模块（插帧/视频）。

### 实证（本机实测）
- simpleperf 采样正在运行的游戏（登录界面，进程内无 renderdoc）：
  `libUnreal.so` 64.8%、**`vulkan.adreno.so` 10.3%**、libc 9.5%；vendor GLES 库不在采样前列。
- `libUnreal.so` 字符串含 `VK_LAYER_MFRC`：游戏创建实例时**显式启用联想帧率层**。
- 游戏写 `VulkanProgramBinaryCache/VulkanPSO_*.5143.44050001`（213MB PSO 缓存；5143:44050001 = Adreno 830）。
- 层 so 是**被 Android Vulkan loader 的 app-local 层发现机制自动加载**的（无需 debuggable、无需 settings）：
  logcat：`D vulkan: added global layer 'VK_LAYER_RENDERDOC_Capture' from library
  '/data/app/~~<hash>/com.hottagames.yh.laohu-<hash>/lib/arm64/libVkLayer_GLES_RenderDoc.so'`。
  即：把 so 放进游戏 native lib 目录，loader 就会发现它；但**"发现"≠"启用"**，启用仍靠注入层名。

### 根因（renderdic fork `renderdoc/driver/vulkan/vk_layer.cpp`）
`hooked_vkCreateInstance_inject` 里的 `static bool injected` **只对进程内第一个 `vkCreateInstance`
注入层名**。上一次附加运行（injonce_run.log，20:13:11）日志：
1. 唯一一次 `vkCreateInstance intercepted - injecting VK_LAYER_RENDERDOC_Capture`；
2. 同秒内 `Adding Vulkan device frame capturer` → `Initialised capture layer in Vulkan instance.`
   → `Removing device frame capturer` → `Clearing Vulkan frame capturer (0 remaining)`
   —— 该实例创建 device 后立刻销毁，是启动早期的能力探测（大概率是联想 MFRC/帧率模块）；
3. 之后到日志结束再无任何 `vk_*` 记录，而游戏后续仍在跑 Vulkan（PSO 缓存持续更新）。
→ 游戏**真实渲染实例**创建时注入已被跳过，层不在链里 → 没有 present → 截不到帧。

### 修复方向（待上机验证）
- 把"只注入第一个实例"改成**注入所有实例**（保留 `IsReplayApp()` 判断），并在注入/跳过两条路径都打日志
  （`pApplicationInfo->pApplicationName`、线程、实例指针），用于分辨哪个实例是渲染实例。
- present 路径加低成本探针日志（前 5 次 + 之后每 600 帧一次），确认 present 确实进入层。
- 风险：MFRC/frameest 辅助实例也会挂层。实测该探测实例在挂层状态下并没有引发崩溃
  （20:13:11 那次就是挂着层跑完并销毁的）；若出现不稳定，按 `pApplicationName` 把辅助实例排除。
- 另一个可用的判据：**游戏渲染实例会请求 `VK_LAYER_MFRC`**，可用它精确挑选要注入的实例。

## 2026-09-29 凌晨：截帧打通（首个 .rdc 落盘 + overlay 显示 + 不被踢）

**结论：三个目标全部达成。** renderdic fork 提交 `d8eb45b56`。

### 实测结果（游戏进程存活 3 分钟以上，TP 无感）
- 截帧产物：`/storage/emulated/0/Android/media/com.hottagames.yh.laohu/files/RenderDoc/com.hottagames.yh.laohu_2026.09.28_22.52_frame3462.rdc`
  （592,647,325 字节；宿主 pymodule 打开成功，识别为 Vulkan / Adreno 830；
  PC 端 NVIDIA 卡因缺 `VK_QCOM_render_pass_shader_resolve` 无法回放——跨厂商限制，非文件损坏）
- overlay：进游戏后设备屏幕上可见 `Capturing Vulkan. | 32 ms (30 FPS) | Frame: 4829 | Captures saved.`
- 稳定性：`am start` 后 frame 计数器持续增长（frame 600 @+14s、1200 @+34s、2400 @+78s、3600 @+121s），
  进程 3 分钟以上仍在，无崩溃、无被踢。

### 打通前卡住的两个缺陷（都在 renderdic fork 里修掉）
1. **层没进游戏真实渲染实例**：`hooked_vkCreateInstance_inject` 只给进程第一个 vkCreateInstance
   注入层名，而引擎第一个实例是能力探测（同毫秒内建/销 device），真实渲染实例
   （ICD banner `Application=HT / Engine=UnrealEngine5.6`）创建时注入额度已用尽 → 层不在链里 → 无 present。
   修：注入覆盖前若干个实例，并支持 `debug.rdoc.injectfrom=N` 跳过前 N-1 个（本机用 N=2 跳过探测实例）；
   每次 create 都记录 app/engine 名、线程与调用库。
2. **挂上层后帧生成模块崩溃**：`libframeestimationVK.so` 用非本层的句柄销毁 pipeline——
   一个被 `wrapped_pool.h:116` 判为 "not a member of this pool"，另一个是截断值 `0xCAF65C66`，
   直接送进驱动 → SIGSEGV at 0xcaf65c72（RHIThread）。根因：`IsWrappedHandle` 只比较池地址区间，
   落在区间内的陈旧句柄被误判为活对象。
   修：`WrappingPool::IsMember`（必须正好落在对象边界）+ 销毁路径一律用 `IS_OUR_WRAPPER`；
   非本层句柄仅在"看起来像句柄"（8 字节对齐且高于 32 位范围）时才转交驱动，否则丢弃并记日志。
   实测这条修复是充分条件：把探测实例也挂上（injectfrom=1）同样不崩、同样能截帧。

### 新的可用配方（与旧配方相同，不需要额外属性）
```
su -c '/data/adb/ksu/bin/resetprop ro.force.debuggable 1'
settings put global enable_gpu_debug_layers 1
settings put global gpu_debug_app com.hottagames.yh.laohu
settings put global gpu_debug_layers_gles libVkLayer_GLES_RenderDoc.so
settings put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture
# 层 so 放游戏 native lib 目录（loader 会作为 app-local global layer 自动发现）
```
- 屏幕 3040x1904 横屏，"进入游戏"按钮坐标 **(1519,1566)**（旧文档里的 2560x1600 假设是错的）。
- **实测两种注入面都可用**：默认（每个实例都挂层，探测实例也挂）与
  `resetprop debug.rdoc.injectfrom 2`（跳过引擎的能力探测实例）都能活着截到帧
  （22:52 frame=3462 / 22:56 frame=3473 两次成功，游戏均存活 2 分钟以上）。
  说明崩溃的真正来源是"陈旧句柄被误判为本层对象"，不是"挂了探测实例"；
  `injectfrom` 保留为诊断开关（默认 1），日常投送不需要它。
- 一键复现：`bash scripts/round.sh <so路径>`（部署→启动→点击→截帧→拉回→判读→产物校验），
  日志判读 `scripts/vkcheck.sh`，产物校验 `scripts/verify_rdc.py`；
  每轮结束必须跑 `scripts/cleanup_nte.ps1` 还原设备（见下「流程固化」）。

### 流程固化 / 可复现性（2026-09-29）

脚本从 renderdic 仓库的 `.zcode/scratch` 迁到本仓库 `scripts/`，路径全部参数化（默认用本仓库
`tools/` 里的产物，可用参数覆盖；Windows 路径转换交给 `cygpath`）：

```
bash scripts/round.sh [so路径]      # 一轮：部署→启动→点击(1519,1566)→截帧→adb pull→vkcheck→verify_rdc
                                    #   PULL=0 可跳过拉取；PKG/TAP_X/TAP_Y/START_WAIT/ENTER_WAIT 可覆盖
bash scripts/vkcheck.sh [logcat]    # 判读；默认 ../local/verify_run.log
python scripts/verify_rdc.py <rdc>  # 产物校验；pymodule 从 RDPY_DIR 或 ../local/rdpy 找
powershell -File scripts/cleanup_nte.ps1   # 每轮收尾必跑：还原属性/settings、删除层 so
```

构建（历史 WSL 工作树配方；当前已由 `scripts/wsl/build.sh` + `scripts/wsl/package.sh` 取代，见 [BUILD.md](BUILD.md)）：

```
# 上机测试/排查崩溃（保留 DWARF，~383MB）
cd ~/build-android-arm64 && source env.sh && make -j12 renderdoc
# 投送部署（stripped；当时约 21MB，当前体积以实际产物为准）
rm -f lib/libVkLayer_GLES_RenderDoc.so lib/libVkLayer_GLES_RenderDoc.so.dbg
cmake -DSTRIP_ANDROID_LIBRARY=On . && make -j12 renderdoc
```

**注意：需要上机测试/归因崩溃时不要 strip**——去掉 DWARF 后设备 tombstone 没法用
addr2line / llvm-symbolizer / ndk-stack 符号化。这条警告写在 renderdic 的 `CMakeLists.txt`
选项处、`renderdoc/CMakeLists.txt` 的 strip 命令处和 `docs/CONTRIBUTING/Compiling.md`；
`scripts/setup_nte.ps1` 也会对 >100MB 的 so 打警告（提示这看起来是未 strip 的构建）。

探针策略：2026-09-29 起所有临时诊断探针（DESTROYLOG/CREATELOG/DEVICELOG/VKPRESENT/GL 路径探针）
都改成**注释保留**，以 `NTE-DIAG` 标记，`grep -rn NTE-DIAG` 可以一次找全并按需取消注释重编译；
只留 `VKINJECT: injecting/already enabled ...` 一行（每进程 ≤3 行，是"层有没有进渲染实例"的直接
证据）。因此 `vkcheck.sh` 的第 1/4 段在默认构建下只会看到那一行注入判定。

## 2026-09-29 收尾：探针回收 / SO 瘦身 / 流程固化

### 本轮改动
1. **探针回收**：上一轮为定位"注入进不了渲染实例"和"帧生成陈旧句柄崩溃"加的探针
   （DESTROYLOG / CREATELOG / DEVICELOG / VKPRESENT + GL 路径 3 处）全部**注释保留**，标记
   `NTE-DIAG`：`grep -rn NTE-DIAG` 一次找全，取消注释即可重编译复用。只留
   `VKINJECT: injecting/already enabled ...` 一行（每进程 ≤3 行）；所有守卫
   （`IS_OUR_WRAPPER` / `FORWARD_OR_DROP_FOREIGN` / `IsWrappedHandleStrict`）保持启用。
   renderdic 提交：`598027dfe`。
2. **帧生成模块留详细 TODO**：`TODO(NTE-FRAMEGEN-STALE-HANDLE)`（renderdic 源码
   `renderdoc/driver/vulkan/vk_resources.h`）写清了现象、日志/墓碑证据、复现时机、现有缓解的代价
   （丢弃 ⇒ 泄漏）与两种根治方向。renderdic 提交：`d17da000e`。
3. **SO 瘦身**：`-DSTRIP_ANDROID_LIBRARY=On` 落地：**383,077,272 ⇒ 28,938,872 字节**（约 13×）。
   注意不是早先估的 21MB——本构建静态链了 interceptor-lib 的 LLVM，`.text` 本身 ~19MB；21MB 那份是
   另一个构建树的产物。符号没丢：strip 前会先复制 `<so>.dbg`（383,077,272 字节，与未 strip 版逐字节
   相同），`readelf --dyn-syms` 数量 strip 前后一致（11651），入口点与 build-id 都在。
   "测试/排查不要 strip" 的警告写进 renderdic 的 `CMakeLists.txt` 选项处、`renderdoc/CMakeLists.txt`
   的 strip 命令处、`docs/CONTRIBUTING/Compiling.md`；本仓库 `setup_nte.ps1` 对 >100MB 的 so 打警告。
4. **流程固化**：`round.sh` / `vkcheck.sh` / `verify_rdc.py` 迁入本仓库 `scripts/`（路径参数化、
   `cygpath` 转 Windows 路径、判读串改成实测真实字符串），构建/部署/清理命令见上一节。

### 实测（两轮，均通过）
| 轮次 | 层产物 | 结果 |
|---|---|---|
| Round 1 | 未 strip 383MB（符号齐全，排查用） | `frame3433` 591,179,524 B；OpenFile Success；进程存活 7 分钟以上 |
| Round 2 | **stripped 28.9MB（投送版）** | `frame3425` 582,121,718 B；OpenFile Success；进程存活 6 分钟以上 |

两轮都走完：loader 发现 `added global layer 'VK_LAYER_RENDERDOC_Capture'` → 两条 VKINJECT 注入线
→ `Initialised capture layer in Vulkan instance.` → `Starting capture` / `Finished capture, Frame N` /
`Written to disk: <path>.rdc`；logcat 里**没有任何探针行**（证明注释生效）；无 `Fatal signal`。
PC 端 `verify_rdc.py`：`OpenFile: Success`；`OpenCapture` 因本机 NVIDIA 缺
`VK_QCOM_render_pass_shader_resolve` 无法回放，现在报 `VERIFY_FILE_OK_NO_LOCAL_REPLAY`（退出码 0，
把"文件有效"与"本机可回放"分开）。

压缩（层日志原话）：`Compressed from 908312384 bytes to 590686872 (65.03 %)`（Round 1）、
`907600640 to 581626502 (64.08 %)`（Round 2）——`.rdc` 的体积已经是 LZ4 压过一遍的结果。

### 新发现：守卫在日常运行中就会触发
两次运行的启动后 ~11-14 秒处都有同一组丢弃日志（logcat 与层文件日志都能看到）：
```
DestroyPipeline: dropping implausible handle 0000000003E954D9
DestroyPipelineLayout: dropping implausible handle 0000000AFFFFFFFF
DestroyDescriptorPool: dropping implausible handle 0000000000000005
DestroyDescriptorSetLayout: dropping implausible handle 0000001BFFFFFFFF / 0000000000000005 / 0000003100000009
```
这些值都不可能是驱动句柄（小整数 / 未映射值），说明某个模块确实会用"非句柄"的值来销毁对象。
不会崩（守卫拦住），但每个丢弃要么真泄漏一个对象、要么只是重复销毁（无害）——日志区分不了，需要
DESTROYLOG 探针拿到 caller。这条已补进源码 TODO，说明泄漏不是崩溃那一次才有的特例。

### 投送产物
- `tools/libVkLayer_GLES_RenderDoc_patched.so` = 28,938,872 字节，
  sha256 `28348bfd2b092b51719f2d7dc4b55c0d34b397a9aa1a0e07663c431c7b613159`
  （对应 renderdic 分支 HEAD `0aa4daab2` 的源码；旧那份 21MB 是注入/守卫修复之前的，实际已失效）
- 设备侧两个旧 `.rdc`（09-28 的 frame3462/frame3473）保留未动；本轮两个新 `.rdc` 在 `local/`，
  桌面 `NTE-rdc\` 另有 09-28 两份的副本

### 判定成功的日志特征（2026-09-29 更新：探针已注释，判据改为下面这些）

- loader 发现并加载：`added global layer 'VK_LAYER_RENDERDOC_Capture' from library '<libdir>/libVkLayer_GLES_RenderDoc.so'`
  + `Loaded layer VK_LAYER_RENDERDOC_Capture`
- 注入：`VKINJECT: injecting VK_LAYER_RENDERDOC_Capture app='HT' engine='UnrealEngine5.6' caller=.../libUnreal.so`
  （默认还会有 `app='UE' engine='UE'` 的能力探测实例也被注入——这是设计行为）
- 层起来：`vk_device_funcs.cpp(984) - Log - Initialised capture layer in Vulkan instance.`
- 截帧（层自己的文件日志 `RenderDoc_app_<日期>.log` 最直接）：
  `Starting capture` → `Finished capture, Frame N` →
  `Finishing write to section 1 (renderdoc/internal/framecapture). Compressed from X to Y (65.03 %)` →
  `Captured Vulkan frame with 866 MB capture section in 2.2 seconds` → `Written to disk: <path>.rdc`
- 设备上出现新 `.rdc`（约 590MB），PC 端 `scripts/verify_rdc.py` 报 `OpenFile: Success`
- 无 `Fatal signal`，进程存活（本轮实测 7 分钟以上）
- **旧的 `VKPRESENT: frame N` 判据已随探针注释而消失**（需要时 `grep -rn NTE-DIAG` 取消注释重编译）；
  overlay 是画面上的字，日志里没有，只能肉眼确认
- 若出现 `dropping implausible handle ...` / `not one of our wrapped objects ...`：说明又有模块拿
  非句柄值来销毁对象。不会崩，但可能泄漏——见 `TODO(NTE-FRAMEGEN-STALE-HANDLE)`

## 2026-09-30：外来销毁根因审计收口

**SDK 初始化失败后的未初始化字段销毁，不是“RenderDoc 销毁不及时”。**
`UnSupported vkCreateOpticalFlowSessionNV` → `Init resource failed` → `CFrameGenVK::DestroyResources`。
已把 19 次调用逐个落到 caller 偏移与 this 字段；构造函数离线执行证实这 19 个字段均未写入。
9 次丢弃的可归因泄漏为 **0 个对象**，其余 10 次指针形垃圾仍被启发式转发，是已有守卫的剩余风险。

| 本次轮次 | 配置 | 截帧 | 结果 |
|---|---|---|---|
| Audit 1 | 未 strip，诊断开，injectfrom=1 | frame3399 / 593,740,834 B | 19 调用、9 丢弃，无 Fatal signal，内部日志覆盖至少 174 秒 |
| Audit 2 | 同一诊断 SO，injectfrom=2 | frame3463 / 598,389,344 B | 字段/数量相同，pipeline 值变成 CAF65C66，无 Fatal signal，约 162 秒仍存活 |
| Regression 3 | 未 strip，全部诊断关，默认注入 | frame3486 / 605,252,629 B | 完整捕获链，0 探针行，无 Fatal signal，约 156 秒仍存活 |

最终帧已拉回并通过 `OpenFile: Success` / `VERIFY_FILE_OK_NO_LOCAL_REPLAY`；本机缺 Adreno 扩展，未验证完整回放。
三轮都已 cleanup：ro.force.debuggable=0，层属性/injectfrom/wrap 为空，gpu_debug 只剩 enable_gpu_debug_layers=0，
游戏 lib 目录 VkLayer_GLES 数量为 0。原投送版 SO 未替换，size/sha256 不变。

源码 TODO 已更新为定性结论和剩余风险。新增 `NTE_HANDLE_DIAGNOSTICS=0`，集中控制完整审计；
需复查时临时改 1，构建未 strip 版本，取完日志恢复 0。原 CREATELOG / DEVICELOG 注释探针保留，DESTROYLOG 已升级；诊断可产生每轮约 100 MB 日志。

详细材料：
- [专项报告：逐值分类、根因、量化边界、回归及处置](../games/nte/NTE_HANDLE_AUDIT_2026-09-30.md)
- `scripts/audit_nte_handles.py <完整单进程日志>`：资源配对/统计，存量不等于泄漏。
- `scripts/check_framegen_constructor.py <原始SDK.so>`：固定 SHA-256 的离线构造验证，依赖 unicorn/pyelftools。
- 原始日志、SO、rdc、反汇编和 JSON 在 local/，不入 git。
