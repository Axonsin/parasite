# v0.7.0 / API 4 / App 0.3.0+3 验收报告

本轮覆盖 4 项 P1、14 项 P2、6 项 P3，以及专用 SO 扫描接口和通用 Root shell 移除。代码、App、模块、原生工具和协议同步更新；捕获层 SO、帧生成和外部 RenderDoc fork 未修改。

## 产物与数据

- 设备：HA29QMVJ，Android 15 / API 35。模块 v0.7.0 / versionCode 7 / API 4；App 0.3.0 / versionCode 3，包名 `com.rdcparasite.console`，minSdk 26。
- release 签名沿用原证书，SHA-256：`4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc`。
- 两个原生工具为 ARM64；使用 NDK r16b、Android 23 和静态 libc++ 构建，`rdoc-capture` 继续链接现有 SO 的 `libVkLayer_GLES_RenderDoc.so` SONAME。RenderDoc 1.46 socket 协议版本为 9。
- 原有 4 个 RDC 来自已经不在目标配置中的 Sunborn 应用。升级前完整枚举并独立备份，核对数量及设备／本地 SHA-256；最终逐个核对，数量、原路径及内容保持一致。
- 备份：`E:/Download/RDCParasite/20261007-215829-p1-p3/`。完整模块、状态、App 私有文件的基线 archive 和原 RDC 单独保留在此；签名私钥与源码基线 archive 不放入发布包。
- 验收仅删除本轮按 ID 创建的夹具和测试导出记录。原有 Download 文件及导出记录核验保留。最终恢复原目标、配置、解除状态、属性、设置和悬浮窗授权；仅一个 agent，App 无遗留服务。

## 逐项结果

每项“通过”对应下列回归和真机证据。JVM 测试调用生产生命周期／AgentClient 类；shell 测试执行实际模块脚本；socket 测试通过伪服务器驱动实际 C 客户端。模拟覆盖的边界单独列明。

| 编号 | 问题及修复 | 回归与验收 | 结果 |
|---|---|---|---|
| P1-1 | 同名误操作与归集覆盖：持久化 ID、原子索引、冲突完整 ID 后缀；删除／缩略图／导出按 ID | `test_api4_regressions`：同内容同名、多来源、替换路径、中断及重复迁移；真机三个同名副本均保留、ID 稳定、精确删除／导出／缩略图 | 通过 |
| P1-2 | 备份遗漏和空目录误报：独立完整目录清单，独立身份目录，数量和双端哈希核对 | `test_backup_captures` 4 项：同名、源变化、遗漏、空目录；原 4 个未配置目标 RDC 的实际备份及最终核对 | 通过 |
| P1-3 | 悬浮窗销毁后异步回调：实例销毁标记、generation 和完整提交入口保护 | Android 15 快速开关、挂起刷新时隐藏、实际触发时隐藏；无 Fatal／RejectedExecutionException | 通过 |
| P1-4 | 卸载遗留进程：先停止接单、取消并等待 worker／原生子进程，成功后才删除状态 | 真机隔离沙箱：带活动 worker 卸载、保留 RDC、失败保留恢复信息、重试成功 | 通过 |
| P2-1 | 导出与归集竞争：源 ID 内核占用锁覆盖复制和双端校验，提交时固定源签名 | shell 占用／部分删除、复制前和复制后替换；真机 mksh 实际锁继承、取消／死亡释放；导出 SHA 一致 | 通过 |
| P2-2 | 异步 I/O 异常漏接：缩略图、初始化、复制、进度和错误回写入口保护，合法数字 JSON | stat 故障回归；真机 `/dev/full` 和进度发布失败；实际 App 非法初始化得到错误且后续队列成功 | 通过 |
| P2-3 | agent 单实例、PID 复用与启动入口：FD 生命周期锁、启动时间和命令身份核验 | 真机四次并发启动只一个 agent；五轮停止／重启；退出 PID、旧锁复用回归；开机与手工入口统一 | 通过 |
| P2-4 | 空目录锁永久忙：FD 操作锁及旧锁迁移，退出自动释放 | 空目录和持有者崩溃 shell 回归；真机 native flock 兼容入口、父进程持锁及退出释放 | 通过 |
| P2-5 | 附加／解除失败状态不收敛：前置检查、停止核验、部署 journal、属性回滚、真实剩余状态 | 部分复制、属性失败、目标停止失败、解除删除失败回归；真机附加部署、悬浮窗经 agent 启动目标、截帧、解除及设置还原 | 通过 |
| P2-6 | 固定／排队超时：所有入口使用同一总截止时间，socket 为 wait+30 秒，auto 另加最多 30 秒 | AgentClient 排队截止／配置预算；WebUI 超时不重发；归集全局等待预算；真机配置 wait=90 可成功截帧 | 通过 |
| P2-7 | socket 半包／粘包／历史通知：完整缓冲解析、历史 ID 排除、EINTR／SIGPIPE／总超时 | 原生 6 项：同批历史握手、拆包、持续消息总超时、半包断连、写前断连、FD fallback；真机 socket 截帧 | 通过 |
| P2-8 | 导出服务完成窗口丢请求：串行队列和对应 startId，去重并至多完成一次 | 生产 Kotlin 队列 JVM 完成窗口／重复启动；真机一个初始化错误及两个连续成功导出 | 通过 |
| P2-9 | 全部删除部分失败误报：明确 `--all`，返回逐 ID 成功与失败，前端核验 | 被占用的部分删除回归、移除目标／未知源全枚举；真机删除指定 ID 只影响该文件 | 通过 |
| P2-10 | 附加与刷新竞争：操作快照和状态版本，控制成功回复优先 | Flutter 刷新失败保留快照／迟到状态不得覆盖控制回复；WebUI 迟到 overview 回归 | 通过 |
| P2-11 | API 26–28 保存器失败后 BUSY：PendingLaunch 槽位在启动失败、取消和清理时释放 | 生产 PendingLaunch JVM 模拟缺失保存器、取消和 Activity dispose 后再次启动；无 API 26–28 真机 | 通过（模拟） |
| P2-12 | 引擎销毁资源泄漏：统一注销通道／监听、停日志、关闭池、取消待处理回调 | Android 15 Activity／引擎重建后 API 4 通道正常；JVM 清理及单次完成约束；Flutter 日志错误可重试 | 通过 |
| P2-13 | 新旧协议／迟到响应／重试风险：API 4 与请求 ID，旧请求仅 status 发现；超时仅重探测 | Agent 协议旧 status、旧变更拒绝、坏 token；AgentClient 旧模块、迟到错误 ID、超时不重发；WebUI 同样拒绝重发 | 通过 |
| P2-14 | 面板创建失败失去入口：attachPanelSafely，错误记录、恢复气泡或停止服务 | 生产 Kotlin helper JVM 双失败分支；Android 15 正常收起恢复气泡、实际 WindowManager 授权失败安全停止 | 通过 |
| P3-1 | 兼容设置待应用标记时机：保存成功才标记，部署对应配置成功才清除 | Flutter 失败附加／状态刷新不得清除，成功部署清除；兼容设置交互回归 | 通过 |
| P3-2 | 隐藏轮询、主线程历史读取及缓存／工作目录增长 | Flutter 隐藏／后台无轮询、单请求；历史读取在 IO；生产 LRU JVM 256 MiB／活跃引用；shell 七天终态清理不删 RDC／历史 | 通过 |
| P3-3 | SO 扫描错误不复位：专用 scan-layers、退出码、去重、finally 复位和可重试反馈 | 真机专用扫描返回去重路径；Flutter 设置扫描异常与重试回归；shell 接口不接受通用 shell | 通过 |
| P3-4 | 验收脚本版本／Activity 过期：读取真实版本、规范化 Activity 和清单，归档旧脚本 | release_spec 和当前真机版本／Activity 核对；原报告保留在 archive；最终 runtime 字节核对 | 通过 |
| P3-5 | 打包相对路径／临时文件／清理异常：绝对输出、明确文件白名单和安全 trap | 实际相对路径输出构建成功，ZIP 不含 src／module.prop.til；清单与设备文件逐项哈希核验 | 通过 |
| P3-6 | CMake 最低版本错误：提高至 3.13 | NDK 实际重新配置并构建两个 ARM64 工具；ELF ABI／NEEDED 及运行验证 | 通过 |
| 额外 | 移除 App／Kotlin／agent 通用 Root shell，专用 SO 扫描接口 | API 4 `shell` 明确拒绝回归；App 使用专用 scan-layers，真机返回去重结果 | 通过 |

## 回归与证据

- Python：102 项通过（包括生产 Kotlin 生命周期 6 项、AgentClient 5 项、原生 socket／锁 6 项、备份 4 项和 API 4 身份／故障 20 项、升级任务停止／PID 复用／历史保留 3 项）。`evidence/python-tests.log`。
- Flutter：82 项通过；静态分析无问题。`evidence/flutter-tests.log`、`evidence/flutter-analyze.log`。
- WebUI：12 项通过。`evidence/webui-tests.log`。
- 真机核心：`device-validation.json`／日志；故障沙箱：`device-faults.json`／日志；停止流程：`device-agent-stop.json`；App：`app-validation.json`／日志／截图；最后状态与产物核验：`final-audit.json`、`final-status.json`。
- APK、模块 ZIP、原生工具、构建信息、回滚 APK／脚本和证据均由 `SHA256SUMS` 覆盖。构建与签名日志保留。

## 回滚与覆盖限制

基线回滚 APK 使用原签名、versionCode 3，版本名保持 0.2.0，避免 release APK 降级安装。已实际演练恢复旧模块 API 3、旧 App 和四个原文件哈希，再重新部署新版本。回滚先停止接单及任务，保存当前运行目录，再恢复基线和配置；备份／APK／archive 的哈希在执行前校验。独立备份不依赖旧 status 的自动归集行为。

发布目录中的 `rollback/rollback_release.py --check` 为只读校验，`--apply` 执行恢复。须连接该设备，保留上述本地备份及设备 `/data/local/tmp/parasite-p1-p3-baseline.tar`。完整 archive 包含 App 私有数据，未重复打入发布包；备份位置在 BUILD_INFO.json 和 rollback/backup-location.txt。

本轮只有 Android 15 真机，API 26–28 的保存器缺失／取消／清理通过生产 Kotlin 类的 JVM 模拟验证；面板 addView 失败通过生产 helper 的 JVM 故障注入验证，Android 15 另验证真实窗口授权失败。ENOSPC 通过真机 `/dev/full` 注入，未填满用户设备。SIGPIPE／持续消息总超时／协议分包由本地原生伪服务器验证。未修改捕获 SO 或外部 RenderDoc fork，也未通过设备重启验收开机时序；统一入口和单实例锁已有脚本及并发真机验证。

## 真机差异的补充修复

真机发现 mksh 的 exec FD 带 CLOEXEC，已通过显式复制到 helper FD 和 worker 继承源 FD 修正，并验证真实占用与退出释放；FUSE 下层 rename 的缓存旧路径已通过优先 FUSE 移动和下层身份检查修正。Binder 命令对 Root 私有输出文件的 FD 有限制，settings／am 使用管道封装，保留原退出码；悬浮窗经 agent 启动及截帧已通过。Android tr 直接读取刚退出进程的 procfs cmdline 会持续空转，改为 cat 文件后转换并再次验证启动时间，连续五轮真机停止／重启已通过。升级脚本另保存任务状态、终止经过身份验证的 worker、标注升级中止并清除停止期间的旧请求文件，已通过三项升级任务／PID 复用回归。
