# Parasite v0.10.0 / App 0.6.0+6 验证报告

在 HA29QMVJ（Lenovo Y700 / Android 15）部署同签名测试版本。API 4、RenderDoc 协议 9、捕获 SO 保持不变。测试结束恢复原配置、系统捕获属性和设置，保持未附加、代理运行；原有 20 个 RDC 的 ID 与 SHA-256 全部一致。6 个真实 Vulkan 测试捕获完成校验后与夹具产物一并清理，保留截图、请求回执及文件校验和。最终 APK 和模块文件与设备实际安装字节逐项匹配。

## 时序与状态

独立实时 broker / 连接 worker 同时处理请求和 socket。捕获完成并检查文件尺寸后先发布非忙碌快照，再返回结果；移动、索引、缩略图、诊断和导出走后台。UUID 去重、截止时间、实例/version 防止重复或迟到请求；未知捕获按原 ID 查询。只读失败保留有效缓存，不设全局操作锁。

30 次连续双窗口子进程夹具捕获均成功，期间并行扫描、诊断、缩略图与导出；App/悬浮窗使用共享增量日志源。

| 指标 | 实测 P95 | 目标 | 结果 |
|---|---:|---:|---|
| 物理点击到命令发送 | 3.44 ms | ≤100 ms | 通过 |
| 完成通知及文件校验到按钮恢复 | 9.94 ms | ≤200 ms | 通过 |

真实 Vulkan 游戏 `com.studiobside.starMain` 共 6 次捕获：首次启动加载阶段 3 次，稳定标题画面额外 3 次。按 UI 单调时钟、控制器回执的 elapsed/unix 时间和 SO logcat 的微秒时间关联：

| 次数 | 点击→发送 ms | 发送→SO启动 ms | SO启动→帧结束 ms | SO报告捕获秒数 | 完成→按钮恢复 ms |
|---|---:|---:|---:|---:|---:|
| 加载阶段 1 | 2.82 | 7258.15 | 61.80 | 0.285 | 10.00 |
| 加载阶段 2 | 3.82 | 69.76 | 32.68 | 0.234 | 7.03 |
| 加载阶段 3 | 3.73 | 26.46 | 112.41 | 0.520 | 11.93 |
| 稳定标题画面 1 | 6.54 | 6.21 | 67.79 | 0.389 | 11.08 |
| 稳定标题画面 2 | 6.57 | 29.63 | 67.01 | 0.389 | 4.75 |
| 稳定标题画面 3 | 4.05 | 8.56 | 59.04 | 0.373 | 24.43 |

SO 启动→帧结束包含 GPU 准备与一帧工作，可作为准备时间上界；release SO 没有 Attempting capture 调试标记，未能精确分离纯准备时间。SO 报告秒数是其现有捕获计时器数据，不属于 Parasite 提交延迟。捕获文件通过原生文件尺寸校验、产物索引登记和 SHA-256 校验。

加载阶段第一次命令在 2.82 ms 内发送，但 SO 到 7.26 秒后才进入 StartFrameCapture；该异常仍存在并保留原始记录。按本地 SO 源码，TriggerCapture 先设置待捕获帧数，Vulkan 在后续 Present 检查并进入 StartFrameCapture；结合当时启动画面，延迟来自目标/SO 执行阶段，加载中缺少及时 Present 是合理推测，当前日志不足以确定具体阻塞位置。稳定标题画面的 3 次发送→SO启动为 6.21、29.63、8.56 ms。保留 SO 和协议 9 的本轮边界下，无法保证目标停止 Present 或正在长时间加载时立刻开始实际帧捕获。

## 闲置、并发与交互

真实等待 1、5、15 分钟，连接和原会话保持。锁屏 60 秒恢复、夹具 cgroup 冻结/解冻、broker 被杀且并发诊断、连接 worker 退出均记录恢复耗时，详见 evidence/idle.json；可恢复目标均在 5 秒内恢复。首次 15 分钟测试发现后台子进程被 Android 冻结，重复连接填满 socket 队列。修复后状态报告冻结原因并暂停重连，目标恢复运行后清零退避。保留首次失败证据 idle-before-freezer-fix.json。闲置回归完成后修复了日志进度隔离、实时 token 初始化、同步结果持久化和触摸取消收起计时器；闲置恢复核心实现未再改变，实时控制实现另外完成 30+6 次捕获和交互验收。之后最终 APK 仅补充 Flutter 产物同步提示，实时控制 Kotlin/原生实现不变；最终 APK 单独完成同步界面和安装字节验收。

全部 10 个按钮及两个进程项按下后背景变化，触摸移出取消后恢复且未提交操作。捕获中选择进程显示“正在截帧，完成后请重新选择”，重复截帧有明确拒绝，保持当前 PID/会话。进程切换、重复刷新和收起保持连接通过。主动断开/隐藏禁止自动接管，协议占用及过期/重复请求由自动化回归覆盖。

App 的“打开所在文件夹”实机进入系统 DocumentsUI FilesActivity，定位 RenderDoc 目录，没有“使用此文件夹”。目录入口使用 ACTION_VIEW，不再使用 ACTION_OPEN_DOCUMENT_TREE；失败保留复制路径入口。按类型及当地日期落盘，跨午夜/同日重启/旧日志原样归档经可注入时钟回归，没有修改设备系统时间；历史不清理。

目录 VIEW 路由与 [AOSP DocumentsUI Manifest](https://android.googlesource.com/platform/packages/apps/DocumentsUI/+/refs/heads/android16-s1-release/AndroidManifest.xml)声明一致；实机 Activity 和屏幕验证见 evidence/folder-final.json 与 folder-final.png。

## 自动化、构建与回滚

Linux 回归结果为 Ran 140 / OK（3 个 JVM 测试类在 Linux 跳过，Windows 单独验证共 17 项）。其中实时客户端 5 项通过，覆盖只读进度隔离、只读超时不查询、提交/受理/发送、未知捕获查询而不重发，以及实时请求后慢请求复用 token 和实时服务未就绪时明确拒绝。Flutter 全套测试 89 项通过，最终 analyze 无问题；原生控制器以 -Wall -Wextra -Werror 编译，APK release 构建成功。原回滚 APK 已实机安装成功后重新升级，没有卸载或清除数据，见 evidence/rollback-install.json。兼容 APK 仅完成签名和原代码/资源逐项校验，未单独实机安装。完整模块/配置回滚包通过校验，未执行完整模块回滚演练。

首组 Vulkan 测试的后台同步遇到大批夹具索引时超过脚本 180 秒等待预算，捕获本身全部完成且按钮正常恢复。之后按同一任务 ID 取得 done 结果并继续文件校验，没有重发截帧；后续脚本使用 660 秒后台等待预算及完成后读取缓存索引。完整同步在压力下仍耗时数分钟，其 queued/running/done 和进度可查询，这部分没有按实时截帧指标验收。

产物页显示排队、正在后台同步及已处理数量、完成或失败原因。最终 APK 实机下拉刷新观察到运行状态和完成提示，整个过程保留原有 20 项列表且产物操作入口可点击，见 evidence/sync-ui.json、sync-progress.png 和 sync-complete.png。该观察不占用全局操作锁，重复刷新合并到同一后台任务。

Flutter 3.47.7 / Dart 3.13.5 下载至 `C:\Users\Admin\Desktop\Projects\parasite\local\toolchain\flutter`，bin 已加入用户 PATH，重开终端生效；系统 PATH 未改。复用 Android Studio JBR 和 Android SDK，补充 android-36 / build-tools 36.0.0。控制器使用现有 NDK 30.0.16248370 / arm64 / API 26；旧 NDK 23 静态产物在该设备触发 TLS 对齐错误，所以改用 NDK 30。WSL 补充 build-essential、clang-format、zlib1g-dev 用于 Linux 测试。

回滚兼容 APK 按 [AOSP Android 二进制资源结构](https://android.googlesource.com/platform/frameworks/base/+/refs/heads/main/libs/androidfw/include/androidfw/ResourceTypes.h)定位 versionCode 的 typed value，仅修改该值并用原签名重签；所有原 APK 代码、资源和 SO 解包内容校验一致。原 APK 完整备份仍保留。

未验证项：纯 SO 准备时间的精确边界；完整模块回滚演练；Android 26–28 的真机浏览器界面。本轮没有修改捕获 SO 来添加计时标记。构建与实机验证基于提交前工作树，提交记录以仓库为准。已提供 APK、模块 ZIP、回滚 ZIP、校验和及实机截图/逐次时间原始记录。
