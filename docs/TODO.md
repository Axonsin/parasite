# Parasite v0.5.0 / App 0.2.0+2 交接

P0–P4 已实现，Android 15 真机验证记录见 [VALIDATION_0.5.0.md](VALIDATION_0.5.0.md)。帧生成按约定保持禁用。

## 本轮完成

- P0：App、悬浮窗、日志和状态请求共用公平队列；原子提交、token / 请求 ID 校验、超时不重发。实测悬浮窗按钮、游戏前台截帧及持续出帧。旧证据“agent 未收到 trigger”不能证明触摸穿透；目前不需要改为抢焦点窗口。
- P1：设置状态回显、完整 / 相对 Activity、目标选择、来源隔离删除、安全 SO 导入、筛选后的日志与诊断导出。错误 ELF、架构、非层 SO 和武装中替换均被拒绝，原文件哈希不变。
- P2：Android 13+ 通知权限查询 / 首次请求 / 设置入口；拒绝后不重复请求，前台悬浮窗仍可运行。通知渠道关闭也能检测。
- P3：本地 RDC JPEG 缩略图；可取消、持久化、大小与 SHA-256 校验的前台导出；MediaStore Download/RDCParasite 发布和 content URI 分享。目标列表与 active_target；WebUI agent 启停 / 开机开关；action 音量键菜单。
- P4：历史及本轮新 RDC 的设备端完整回放（动作执行、纹理读回、PNG 输出）；当前层 / 符号哈希与 Build ID 已对齐。optical-flow 和 stale-handle 的关联 TODO 已保留。
- 后续 UI 修复：App / WebUI 武装与解除高亮跟随实际状态，点击立即显示处理中；控制响应直接返回状态，移除 App 重复 status 查询并拒绝迟到快照回退。实机 App 请求到响应约 0.5 秒，根命令约 0.6 秒，失败状态与旧模块回退有回归测试。
- 目标选择器修复：每次打开重新查询启动应用，移除首次受限列表的永久缓存；读取失败显示错误，原生查询记录数量。实机同一进程重复读取 45 个应用，名称 / 包名搜索通过，不新增完整应用查询权限。
- 终末地捕获修复：补上 `vkGetInstanceProcAddr(NULL, ...)` 路径，Unity 渲染实例实际注入，层 overlay 和 App 按钮截帧通过；终末地 / 异环新 RDC 均完成绘制、纹理读回和 PNG 验证。新 SO 与模块 ZIP 已同步，详情见 [TARGET_ENDFIELD_2026-09-30.md](TARGET_ENDFIELD_2026-09-30.md)。
- 交付：模块 v0.5.0 / API 3、App 0.2.0+2、匹配 ARM64 工具。当前名称为 Parasite，APK 为 `parasite.apk`；最新安装包与 SHA256SUMS 在 `local/release-parasite/`，使用原 release keystore 覆盖安装。最初 P0–P4 验收文件保留在 `local/release-v0.5.0/`。

## 数据与设备

- PC 备份：`E:\Download\RDCParasite\20260930-implementation\`。manifest 记录来源、大小、时间和两端 SHA-256；原 21 份游戏 RDC、本轮新 1 份、第二目标的 2 份测试 RDC 均校验成功。
- 删除测试只删除上述两份已备份 fixture；游戏目录的 22 份 RDC 保留。已发布到 Download 的导出文件也保留。
- 测试结束恢复原 config，解除武装，停止游戏 / App 测试服务；root agent 恢复为测试前的运行状态。最终设备状态以验证报告及 `local/final-status.json` 为准。
- 上一条是 P0–P4 收尾状态。后续应用列表修复开始时已武装，结束保留该状态、当前目标和原配置；本轮范围与状态见 `app-picker-validation.json`，先前完整验收保留在 `prior-full-audit.json`。
- 终末地修复收尾保留本轮开始时的终末地配置和已武装状态，停止两个测试游戏，agent 保持 PID 13773。原 22 份异环 RDC、两份新增终末地 RDC 和一份异环回归 RDC 均保留；新增备份在 `E:\Download\RDCParasite\20260930-endfield`。
- 模块旧版本备份保留在设备 `/data/adb/parasite/module-v0.4-backup`。

## 后续范围

1. 帧生成恢复不属于本轮：需要完整 optical-flow wrapper、句柄转换、序列化 / 回放与 SDK 非法清理的根治。不得仅去掉严格句柄守卫或透传未知 optical-flow 扩展。
2. Android 8–9 的系统文件保存器和 URI 持久授权已实现；当前只有 Android 15 实机，旧系统仍需另机验收。
3. ENOSPC 已用 `/dev/full` 注入验证原生复制失败；没有填满用户设备。完整回放仅覆盖本报告的两份 Vulkan / Adreno RDC。
4. 后续改捕获层时，重新构建匹配工具，并重算 SO / 符号 / 工具哈希与 Build ID，不能混用工具和其它 RenderDoc API 版本。

## 维护入口

- [APP.md](APP.md)：App、权限、导出与构建。
- [MODULE.md](MODULE.md)：API 3、目标、agent、菜单与配置。
- [VALIDATION_0.5.0.md](VALIDATION_0.5.0.md)：本轮实测矩阵和复现证据。
- [RUNBOOK.md](RUNBOOK.md)：历史排查；其中旧版本的“未验证 / 待办”以本页为准。
- `D:/Projects/renderdoc/docs/HANDLE_GUARD_ANDROID.md`：当前 SO 与历史守卫版审计。

GitHub 操作、依赖安装前设置 HTTP_PROXY / HTTPS_PROXY / ALL_PROXY 为 `http://127.0.0.1:7897`。测试部署无需重启设备。
