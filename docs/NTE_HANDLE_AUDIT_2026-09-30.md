# NTE 外来 Vulkan 销毁审计（2026-09-29 夜至 09-30）

## 结论与处置

这次不是“句柄销毁不及时”，而是 **AFME 帧生成 SDK 初始化失败后，清理函数读取了构造函数没有初始化的句柄字段**。
已取得运行时 caller/偏移、四类资源的完整创建/释放记录，以及原始 SDK 构造函数的离线执行证据。

本次选择**保留现有守卫作为兼容缓解，记录已定性根因**。未修改注入范围、wrapper 布局、池分配或驱动转发语义，
未替换投送 SO。真正修复应落在 SDK：所有句柄成员初始化为 `VK_NULL_HANDLE`，失败清理只处理已成功创建的资源，
释放后清空成员。SDK 源码不在这两个仓库中，本轮未对游戏二进制打补丁。

不能把现有守卫宣称为完整、普遍安全的长期根治：每次除 9 次丢弃外，另有 **10 次指针形未初始化值被转发**。
本轮驱动没有因此崩溃，不代表其他堆布局也安全。增加 pool 存活检查不能修复 SDK 未初始化字段，
且若把“不存活的 wrapper”继续送进现有 raw-driver fallback，反而会把已释放 wrapper 的地址传给驱动。
这些日志同时说明本轮帧生成初始化没有成功；成功截帧不能证明帧生成功能可用。本轮未测帧率/功耗影响。

## Q1 / Q4：调用者与失败链

设备 `HA29QMVJ`，Adreno 830，包名 `com.hottagames.yh.laohu`。库来自本机当前安装包的 `lib/arm64/libframeestimationVK.so`，
大小 732,304 B，SHA-256：
`4a3b1af65a6c14dffcf28f453abf61928e79d10ea9d0523b03eba640a97a1963`。
与上一轮 Temp/rdoc0 中的库逐字节哈希一致。

Audit 1 的运行时顺序（23:58:29，同一 RHI 线程）：

1. `AFME20-VK: UnSupported vkCreateOpticalFlowSessionNV`。
2. `AFME20-VK: Init resource failed`。
3. 来自该库 `CFrameGenVK::DestroyResources()` 的 19 次非空销毁：Pipeline 2、PipelineLayout 1、DescriptorPool 8、DescriptorSetLayout 8。
4. 其中 9 次被地址形态守卫丢弃，其余 10 次被转发。全部 `member=0`。

反汇编确认：

- `PrepareVKOpticalFlowResources` 起始 `0x34f94`；`0x35000` 调用 `vkGetInstanceProcAddr` 查询 optical-flow 入口，
  `0x35004` 检查返回值为空，转到 `0x350bc` 的不支持分支。
- `InitResources` 在 `0x2ab7c` 调用该辅助函数。`Init` 在 `0x28fec` 调用 `InitResources`，
  `0x28ff0` 检查失败，转到 `0x29088`；日志后 `0x29118` 间接调用清理函数，返回地址 `0x2911c`。
- `InitPiplines`（SDK 原符号即如此拼写）位于上述成功分支 `0x28ff8`，本次未走到。
- RenderDoc 当前没有 optical-flow wrapper；`vk_layer.cpp` 的 GIPA 对不认识的入口返回 NULL，
  `extension_support.md` 把 `VK_NV_optical_flow` 列在不支持的扩展中。不能仅透传这个入口：device/image 等参数仍是 wrapper，捕获/回放也没有实现。
- `DestroyResources` 起始 `0x312b8`。它从 `this+字段偏移` 以 64 位 `ldr x1` 读取句柄，判断非零后销毁，随后清零。
  没有观察到这些调用点存在 32 位截断或 Vulkan 销毁函数签名不匹配；真正缺的是**首次读取之前的初始化**。

离线验证：`scripts/check_framegen_constructor.py` 在 0xa5 填充的对象上执行原始 ARM64 构造函数
`0x27d0c`，直到正常返回。唯一执行到的外部调用是 `vector<VkFramebuffer>::__append(3)`，以限定地址/数量的桩模拟。
19 个涉事 8 字节字段全部 **written_bytes=0，仍为 a5a5a5a5a5a5a5a5**。
这是对构造函数初始化缺陷的可重复验证，不是整个 SDK、驱动或 Init 路径的完整仿真。

## Q2：逐值与字段对应

以下偏移均是模块内返回地址（`ret - dli_fbase`），实际 `bl` 指令地址为其减 4。
全部调用者都是 `CFrameGenVK::DestroyResources`；本次归类为**未初始化垃圾销毁参数（交接中的形态 1）**。
没有证据把这组参数定为另一个已挂层实例的活对象（形态 3），或曾由本层创建并释放的 wrapper（形态 4）。
数值偶然指向旧堆内容不等于合法对象来源。

| 类型 | 返回偏移 | this 字段 | Audit 1 值 | Audit 2 值 | 守卫动作 |
|---|---:|---:|---:|---:|---|
| Pipeline | `0x31f8c` | `+0x338` | `0xb4000076875cacd8` | `0xb4000076875d2cf8` | 转发 |
| Pipeline | `0x3210c` | `+0x7e8` | `0x3e954d9` | `0xcaf65c66` | 丢弃 |
| PipelineLayout | `0x3228c` | `+0x7e0` | `0xaffffffff` | `0xaffffffff` | 丢弃 |
| DescriptorPool | `0x32540` | `+0x308` | `0x5` | `0x5` | 丢弃 |
| DescriptorPool | `0x32570` | `+0x378` | `0x511f5e16c0` | `0x511f5edaa0` | 转发 |
| DescriptorPool | `0x325a0` | `+0x3e8` | `0xb4000076875caca8` | `0xb4000076875d2cc8` | 转发 |
| DescriptorPool | `0x325b8` | `+0x430` | `0x511f5e1700` | `0x511f5edae0` | 转发 |
| DescriptorPool | `0x325d0` | `+0x468` | `0x5` | `0x5` | 丢弃 |
| DescriptorPool | `0x32660` | `+0x6a8` | `0xb4000076875cac00` | `0xb4000076875d2c20` | 转发 |
| DescriptorPool | `0x32678` | `+0x6f0` | `0x511f5e2ce0` | `0x511f5f7ce0` | 转发 |
| DescriptorPool | `0x32690` | `+0x798` | `0x511f5e21e0` | `0x511f606600` | 转发 |
| DescriptorSetLayout | `0x326a8` | `+0x310` | `0x1bffffffff` | `0x1bffffffff` | 丢弃 |
| DescriptorSetLayout | `0x326d8` | `+0x380` | `0x511f5e16c0` | `0x511f5edaa0` | 转发 |
| DescriptorSetLayout | `0x326f0` | `+0x3b8` | `0x5` | `0x5` | 丢弃 |
| DescriptorSetLayout | `0x32738` | `+0x470` | `0x3100000009` | `0x3100000009` | 丢弃 |
| DescriptorSetLayout | `0x32768` | `+0x4f0` | `0xb4000076875cad68` | `0xb4000076875d2d88` | 转发 |
| DescriptorSetLayout | `0x32798` | `+0x620` | `0x5` | `0x5` | 丢弃 |
| DescriptorSetLayout | `0x327f8` | `+0x7a0` | `0x511f5e21e0` | `0x511f606600` | 转发 |
| DescriptorSetLayout | `0x32810` | `+0x7d8` | `0x5` | `0x5` | 丢弃 |

`0xCAF65C66` 本轮 Audit 2 再次出现在 `this+0x7e8`，Audit 1 同一字段则为 `0x3E954D9`。
旧墓碑的 `DestroyResources+3664` 对应 `0x32108` 的销毁调用，也正是该字段。
这支持未初始化堆内容随布局变化的解释；没有证据证明 CAF6 是 SDK 主动写入的 canary/poison。

## Q3：泄漏量化与边界

两轮诊断对 Pipeline、PipelineLayout、DescriptorPool、DescriptorSetLayout 的创建不设数量上限，
同时记录 wrapper、real handle、ResourceId、manager、parent device，以及 API 层 caller。
释放按 manager + ResourceId 配对，避免把同一个槽位的后续复用混成同一对象。

- 19 个销毁值与当时已记录的同类 wrapper / raw-driver 创建值均无匹配；两个轮次均无生命周期配对异常。
- 这四类创建的 caller 全来自 UE 或 RenderDoc 内部，**frameestimation 为 0 次**。
- 配合“InitResources 失败，未进入 InitPiplines”和构造函数未写入字段，可判断这 9 次丢弃没有对应的待释放对象。
  **这组丢弃可归因的泄漏：Pipeline 0、PipelineLayout 0、DescriptorPool 0、DescriptorSetLayout 0，共 0 个，因而无对应对象字节泄漏。**
- 两轮均只在启动初始化失败时出现这组调用，观测窗口内没有重复增长。

整个进程的总内存泄漏、驱动内存残留、其他资源类别和更长运行时间不在该“0”的证明范围内。
Image/Buffer 等在失败之前可能已创建并走各自的正常清理，本轮没有把它们纳入完整字节账本。
也没有用“创建数减销毁数”直接当泄漏：游戏运行中保留的资源是合法存量。

| 内部日志快照 | Pipeline 创建/释放 | PipelineLayout 创建/释放 | DescriptorPool 创建/释放 | DescriptorSetLayout 创建/释放 |
|---|---:|---:|---:|---:|
| Audit 1 | 745 / 0 | 1835 / 0 | 485 / 424 | 564 / 0 |
| Audit 2 | 737 / 0 | 1835 / 0 | 455 / 382 | 564 / 0 |

上述数值覆盖整个层，不是帧生成模块的泄漏数；快照时间不同，不能用两轮相减测泄漏。

## Q5：回归与保留方案

| 轮次 | 配置 | 产物 | 验证 |
|---|---|---|---|
| Audit 1 | 未 strip，诊断开启，injectfrom=1 | frame3399，593,740,834 B | 两条实例注入线；19 调用/9 丢弃；无 Fatal signal；内部日志至 00:01:09，覆盖启动后至少 174 秒 |
| Audit 2 | 同一诊断 SO，injectfrom=2 | frame3463，598,389,344 B | 仅真实渲染实例注入；19 调用/9 丢弃，字段相同；无 Fatal signal；00:04:53 PID 14185 仍存活，启动后约 162 秒 |
| Regression 3 | 未 strip，全部诊断关闭，默认注入 | frame3486，605,252,629 B | 完整捕获链；0 探针行；无 Fatal signal；00:07:38 PID 15501 仍存活，启动后约 156 秒 |

三轮均满足 loader 发现层 → HT/UnrealEngine5.6 注入 → capture layer 初始化 → Starting/Finished capture → Written to disk。
跳过探测实例没有消除失败或减少异常调用；排除“多实例挂层”是这次异常的必要条件，未排除其他独立的跨实例 bug。

Regression 3 的 `.rdc` 已拉回并执行 `verify_rdc.py`：`OpenFile: Success`，最终 `VERIFY_FILE_OK_NO_LOCAL_REPLAY`。
本机 RTX 4070 SUPER 缺 `VK_QCOM_render_pass_shader_resolve`，因此未验证本机完整回放；不能把文件打开成功写成回放成功。

三轮结束都执行了 `cleanup_nte.ps1` 并检查 post-state：`ro.force.debuggable=0`，`debug.gles.layers` /
`debug.vulkan.layers` / `debug.rdoc.injectfrom` / `wrap.<pkg>` 为空，gpu_debug 只剩 `enable_gpu_debug_layers=0`，
游戏 lib 目录的 `VkLayer_GLES` 数量为 0。部署脚本已删除 `/data/local/tmp/rdc_stage.so`。
没有替换 `tools/libVkLayer_GLES_RenderDoc_patched.so`，仍使用 RUNBOOK 记录的既有投送产物。

## 复核与后续

对应 RenderDoc 提交：`7e143d71b`。最终源码在 WSL / NDK r16b 的 Release、未 strip 配置下编译通过。
审计脚本还以合成日志验证了释放后地址复用、按 ResourceId 区分对象和错误 manager 配对检测；两份实测日志均通过核对。

RenderDoc 新增探针由 `vk_resources.h` 的 `NTE_HANDLE_DIAGNOSTICS` 统一控制，最终值 **0**。
默认构建不执行 dladdr、日志、计数或额外 pool 检查；未改变正常销毁与外来句柄转发路径。
原 CREATELOG / DEVICELOG 等注释探针保留；DESTROYLOG 已升级为统一开关控制的 NTEDESTROY。此次取证使用完整审计，避免前 150/4000 次采样遗漏。

本机原始材料（`local/` 不提交）：

- `nte-diag-round{1,2}.log`、`nte-diag-round{1,2}-internal.log`、对应 `*-audit.json`。
- `nte-final-round3.log`、`nte-final-round3-internal.log`、`nte-final-verify.txt`。
- `framegen-disassembly.txt`、`libframeestimationVK.so`、`constructor-check.json`。
- `nte-diag.so`（探针开）、`nte-final.so`（探针关），两者均保留 DWARF；原 `.so.dbg` 未删除。

实测 SO 的 SHA-256：`nte-diag.so` = `d025138c5be5b8e9376ef7ce1bd10e3b43c2f64254bfe67db8967d3fbdc7f436`；
`nte-final.so` = `8e5e9fb337646e1f5277668ec0bcb9919725d675783992bdbec713c3e693dc39`。
测试后补充的源码修改仅为说明注释和探针缩进；以上哈希固定标识实际上机的产物。

复核命令：

```powershell
python scripts/audit_nte_handles.py local/nte-diag-round1-internal.log
# 依赖在 local/analysis-deps；若需安装，遵守仓库代理要求。
$env:PYTHONPATH = "$PWD/local/analysis-deps"
python scripts/check_framegen_constructor.py local/libframeestimationVK.so
```

诊断日志未设采样上限，单轮内部日志约 100 MB，必须用后关回 0；日志/二进制/rdc 不入 git。
后续 SDK 更新时先重新核对哈希、字段偏移和构造初始化，再复测失败清理。当前脚本会拒绝不同哈希的库，避免静默套用旧偏移。

旧交接材料需要一并纠正的判据：

- `wrong pool` 只证明不属于当前类型池，不能证明属于任何其他池，更不能直接证明跨实例。
- 全局按类型的池不存设备归属；同类型跨实例对象并不会仅因实例不同触发该日志。
- `IsMember` 只是范围+边界；释放槽位仍可匹配。全量 scrub 还会改变现有 descriptor stale-reference 行为，不能直接开启。
- “未在 CREATELOG 出现”单独不能排除未挂层的真实驱动对象，必须结合代码路径和字段来源。
- `0xAFFFFFFFF` / `0x1BFFFFFFFF` 超过 32 位，并非“32 位零扩展”；这些值也不构成 ABI 截断的证明。
- Vulkan 非分派句柄是 opaque；“高地址且 8 字节对齐”只是一项观察启发式，既不是有效性检查，也不是所有驱动的约束。
