# 实时连接与实例选择

> 行为参考。版本以 `module/module.prop`、`app/pubspec.yaml` 为准。模块与 App 使用现有 RenderDoc 1.46 捕获层的 target-control 协议 9；新增静态 ARM64 工具 `rdoc-control`，不修改捕获 SO。Android 支持范围仍为 API 26+。

## 悬浮窗

附加表示层部署状态；绿色连接指示仅在完成协议握手和初始通知同步后出现。面板显示所连接进程的 PID、RenderDoc 上报的 API、支持状态和窗口数量。尚未收到窗口通知时显示等待上报。

打开悬浮窗后，只有一个经核验的目标连接会尝试自动连接。存在多个目标进程时，点击“连接/进程”选择进程；列表包含进程名称、PID 和 socket 端口。更换连接须先断开当前连接。普通连接不抢占桌面 RenderDoc；检测到占用后，只有点击明确的接管确认才发送接管握手。断开的占用记录显示“上次连接被……占用”，不当作持续存活检测。

“截帧”只对有效会话、正数窗口及受支持且正在 Present 的 API 开放。它绑定当前会话，失败后报告错误，不退回无法绑定该进程的全局属性触发。App 控制页与 WebUI 在已有实时连接时也明确绑定该会话；没有实时会话时保留其原有触发配置。

窗口数量是 RenderDoc 注册的设备/窗口配对数量，不是 Vulkan `VkInstance` 数量。现有协议没有窗口列表、当前窗口编号或轮换确认。多个窗口时可点击“下一个窗口”，成功仅表示命令已发送；通过下一张捕获缩略图确认变化。不会显示推测的窗口编号或承诺选择任意指定窗口。

API 项保留 `presenting`、`supported` 与 `supportMessage`。同时上报 Vulkan 与 GLES 不能证明“Vulkan 管线、GLES 最终混合”等执行顺序；单个 API 上报也不足以断言应用完全没有使用另一 API。界面展示协议事实，不给出未经验证的混合管线结论。

收起为气泡会继续维持连接。关闭悬浮窗会释放它拥有的连接；已经接受的捕获等全部请求帧结束后再释放。通过命令行创建的手动连接不随悬浮窗关闭。App 独立线程每 5 秒更新租约，15 秒未更新则释放；租约不经过串行 root agent，长捕获不会阻塞更新。实时控制使用设备单调时钟，前台恢复先续租；设备日期变化不会使租约失效。旧租约格式继续兼容。

## 专用命令

以下命令以 root 执行，前缀为 `sh /data/adb/modules/parasite/bin/rdoc.sh`。App 使用 API 4 参数数组和请求 UUID，不提供通用 shell。

```text
target list
target connect PID START_TIME PORT
target status
target cycle SESSION
target trigger SESSION FRAMES
target release SESSION
```

`target list` 只枚举当前目标包名或 `包名:子进程` 拥有的监听 socket，范围为 `@renderdoc_38920` 至 `@renderdoc_38927`。返回 `candidates`，每项包含 `package/process/pid/start_time/port`。连接前复核监听 socket 所有者、进程名称及启动时间，握手 PID 也必须一致。

`target connect PID START_TIME PORT [OWNER] [TAKEOVER]` 默认 `OWNER=manual`、`TAKEOVER=0`。悬浮窗用本次服务独有的 UUID 作为 OWNER，配合 App 私有租约文件；Root 控制器状态显示 `owner=overlay`。只有明确授权接管才使用 `TAKEOVER=1`。

`target status`、完整 `status` 和轻量 `overview` 都只读取连接快照，不创建连接。后两者增加 `capabilities.live_target_control=true` 与 `target_control`。旧 API 4 模块没有该能力时，新 App 提示升级并禁用新增连接操作。

连接快照字段：

| 字段 | 含义 |
| --- | --- |
| `state` | connecting、connected、busy、disconnected |
| `session` | 每次连接新建的 UUID；变更命令必须匹配 |
| `package/pid/start_time/port` | 经核验的目标身份 |
| `owner` | manual 或 overlay |
| `apis` | driver/name/presenting/supported/supportMessage 数组 |
| `windows` | 已上报配对数量；未上报为 null |
| `capturing` | 控制器是否仍等待本次请求的全部帧 |
| `client/message/updated_at` | 占用客户端、最近状态信息和快照时间 |

`target trigger` 支持 1–10 帧，等待全部新的捕获通知，并核对每个产物的存在、非空与服务器报告大小。历史或重复捕获不计入完成数量。返回 JSON `code/message/capture`，`capture` 为最后一帧路径；其余帧仍通过 RDC 身份清单访问。文件完整内容由导出/备份路径另行核验 SHA-256。

控制器只有一个请求槽，生命周期使用进程退出自动释放的文件描述符锁。请求携带会话及唯一请求 ID，响应文件按请求 ID 隔离。遇到超时、断连或无法确认的响应，客户端只重新探测状态，不重发变更命令。捕获原生等待预算为配置 `trigger_wait`，App 的总预算包含排队及额外 30 秒；已有实时会话不使用属性回退预算。

停止 agent、解除附加、切换目标、升级或卸载会停止身份核验通过的控制器。agent 同时跟踪请求、启动同步和周期维护子进程，停止时取消并等待退出，再释放自身生命周期。异常死亡后的状态不会继续宣称已连接，旧 PID 的复用不会使其成为有效连接。

## 验证与回滚

`scripts/test_native_control.py` 使用真实解析器验证分包、粘包、历史通知、API 字段、占用与接管、会话过期、总超时、租约关闭、多帧及文件失败。`scripts/test_target_discovery.py` 验证实际 procfs 发现与停止接单。Flutter/WebUI 回归验证绑定会话失败后不触发全局回退。

`scripts/build_target_fixture.py` 构建临时双窗口 GLES 与独立子进程夹具。`scripts/archive/v0.12-cleanup/validate_live_targets.py` 验证后端窗口红/绿轮换、多进程选择、实际捕获和恢复；`scripts/validate_live_overlay.py` 验证真实悬浮窗、接管确认、气泡租约和当前 Vulkan 游戏截帧；`scripts/archive/v0.12-cleanup/validate_live_inflight.py` 验证关闭服务后已接受的十帧捕获完整结束。脚本仅清理本轮新建文件并恢复原配置。

发布包保留逐项结果、截图、产物哈希和旧版本回滚包。回滚 APK 使用原签名及与当前 App 一致的 versionCode（不得低于当前安装版本），避免依赖降级安装。`scripts/archive/v0.12-cleanup/rollback_live_release.py --bundle PATH` 默认只校验，添加 `--apply` 才停止服务、隔离当前状态、恢复基线并覆盖安装回滚 APK；RDC 独立备份路径记录在 `baseline.json`，回滚前必须能够读取。API 26–28 的本轮新增悬浮窗流程未做旧系统真机覆盖。
