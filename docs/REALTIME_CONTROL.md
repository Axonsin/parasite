# Parasite v0.10.0 / App 0.6.0+6

API 4 和 RenderDoc Target Control 协议 9 保持不变。捕获 SO 未修改。v0.10.0 声明 `capabilities.realtime_control=true`；新 App 在实时服务就绪时使用独立通道，旧 App、CLI、WebUI 仍使用原同步命令并等待最终结果。

## 请求与状态

`rdoc-agent.sh` 启动独立 broker、日志流和后台维护。broker supervisor 不依赖慢代理队列；broker 异常退出时约 0.2 秒后重新启动。连接 worker 用 `inotify + poll` 同时处理请求和 RenderDoc socket。每个实时请求使用 App 私有 `parasite_realtime/UUID.req`；响应为 `UUID.res`，另有受理及实际发送回执。请求头为 token、`@protocol=4`、`@request=UUID`、`@deadline=设备单调毫秒`、`@instance=broker实例`，随后是命令及参数。

提交截止时间只限制受理，不截断已受理的捕获。过期或旧实例请求不能产生副作用。变更请求先登记 root journal；重复 UUID 返回原结果，不再次发送。读请求不积累持久 journal。连接快照包含 controller `instance/version/updated_elapsed_ms`，App 用控制版本和实例丢弃迟到读响应。全局部署锁仅短暂参与实时受理；缩略图和导出使用独立产物 pin，不占用实时通道。

新界面区分正在提交、命令已发送与最终完成。完成通知中的文件必须非空且字节数匹配；worker 先发布不忙碌快照再返回最终结果。收集、移动、缩略图和索引重建随后在后台运行。未知结果不能自动重发捕获；App 后台按原 ID 查询最多 10 分钟，未确认的日志和回执继续保留。

成功截帧回执在原有 `capture`（最后一个文件）及 `request_id` 等字段之外增加 `captures` 数组，每项包含 `path`、`name`、`package`、`origin`、`size`、`mtime`。连续帧按确认顺序记录，历史捕获不计入本次回执；属性模式等待请求数量的文件大小稳定后返回同样的数组。App 用原始名称、所属包、来源、大小和修改时间唯一匹配索引 ID，允许归集后路径改变；重复回执和延迟确认不会重复通知。API 保持 4。

```sh
sh /data/adb/modules/parasite/bin/rdoc.sh target query REQUEST_UUID
sh /data/adb/modules/parasite/bin/rdoc.sh capture sync-start
sh /data/adb/modules/parasite/bin/rdoc.sh capture sync-status REQUEST_UUID
```

App 首先读取现有缓存，再提交合并的后台同步。同步状态包含 request_id、queued/running/done/error、阶段及处理数量；指定 UUID 可查询持久保存的该次结果，不会读到后续任务结果。同步命令也合并到后台任务并等待本次最终结果。中断后继续原任务编号，重扫复用已经原子保存的元数据和移动 journal。完成事件按具体路径收集，并批量重建缓存，避免每个事件重扫全部列表。后台全量扫描仍可能耗时数秒，其时间不参与截帧忙碌判定。

只读轮询不发布操作进度，也不启动未知结果查询。实时 marker 完成 token 和协议初始化，后续慢请求沿用同一 token；已确认实时能力后服务暂未就绪会明确拒绝未提交的操作，防止截帧回退到慢队列。

通信错误、目标连接、操作忙碌和快照新鲜度独立处理。只读错误保留最近目标、附加状态与产物；首次无数据为未知。悬浮窗显示更新时间，App 在错误卡片显示最近有效快照时间。自动重连按 1、2、5、10 秒退避并复核 PID、启动时间及 socket；主动断开、关闭悬浮窗或其他客户端占用时不接管。

Android 冻结目标进程时，轻量状态通过 cgroup.events 和 wchan 报告 target_frozen，暂停连接尝试；心跳超时显示冻结原因，避免反复连接填满 socket 等待队列。目标恢复运行后清零退避时间，再核验同一目标并重连。该逻辑不改变系统冻结策略，也不自动切换到其他进程。

## 交互、文件与日志

悬浮窗按钮和进程项共享圆角水波纹、按下背景。反馈同步于 Android 触摸事件，取消或松手恢复；面板收到按下事件时取消捕获后的自动收起计时器。捕获期间切换明确拒绝并保持连接，完成后需用户重新选择。刷新合并，收起/隐藏不受普通操作锁阻塞。打开目录使用已核验产物父目录的 document URI 与 ACTION_VIEW；优先系统 FilesActivity，不授予未持有权限，不再回退到文件夹授权选择器。失败显示原因并提供复制路径。

日志按当地日期保存在 App 可见目录 `Android/media/com.rdcparasite.console/files/logs/`(写入走 lower 路径 `/data/media/0/...`,目录 0755、文件 0644,文件管理器免 root 可读;`RDOC_LOG_DIR` 供回归 harness 覆盖;存储不可用窗口回退到旧 `模块数据目录 logs/`)。v0.12.0 起 agent 启动时一次性把旧目录全部 `.log` 原样迁入新目录并留 `relocated` 标记。按当地日期保存 `agent-YYYY-MM-DD.log`、`control-YYYY-MM-DD.log`、`collect-YYYY-MM-DD.log`、`runtime-YYYY-MM-DD.log`。跨午夜切换，同日重启追加，全部历史保留。旧固定日志一次性原样归档为 `legacy-原名-migrated-日期`，不伪造原始日期。诊断只读取当天日志的尾部；App 和悬浮窗订阅同一后台源。runtime 落盘只运行一个增量 logcat 流，过滤授权信息及会造成布局日志反馈循环的调试消息。原生控制事件通过非阻塞 pipe 交给后台写日志。SO 原日志和 RDC 内嵌日志保持现状。

## 构建环境

本轮新增 Flutter 3.47.7 / Dart 3.13.5，目录 `C:\Users\Admin\Desktop\Projects\parasite\local\toolchain\flutter`；其 `bin` 已加入用户 PATH，重开终端生效，系统 PATH 未修改。复用 Android Studio JBR 与既有 Android SDK/NDK；Gradle 自动补充 android-36 和 build-tools 36.0.0。WSL Ubuntu 安装 build-essential、clang-format、zlib1g-dev 用于 Linux 回归，不参与 APK 签名。

原生控制器用现有 NDK 30.0.16248370，目标 aarch64-linux-android26，静态编译并开启 `-Wall -Wextra -Werror`。NDK 23 静态产物在该设备被 Bionic 的 TLS 对齐检查拒绝，本轮改用 NDK 30；旧捕获 SO 及其他原生工具不重编译。APK 使用仓库原发布密钥，同签名覆盖安装。Windows 可使用本地 Flutter 的 flutter.bat；模块包使用 scripts/build_module_zip.sh 构建。
