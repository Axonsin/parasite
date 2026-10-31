# Parasite 安装与部署指南

本文覆盖真机安装、升级、安装修复、卸载和回滚。构建产物见 [BUILD.md](BUILD.md)；日常操作（选目标、附加、截帧、解除）见 [../reference/MODULE.md](../reference/MODULE.md) 和 [../reference/APP.md](../reference/APP.md)。

## 1. 快速路径

前提：ARM64 设备、Android 8.0+、KernelSU / SukiSU root、已安装 `resetprop`。

```sh
# 1. 刷模块（任选其一）
#    KernelSU / SukiSU 管理器：模块 → 从存储安装 → 选择 parasite_<version>.zip → 重启
adb push local/parasite_<version>.zip /data/local/tmp/
adb shell su -c 'ksud module install /data/local/tmp/parasite_<version>.zip'
adb reboot

# 2. 安装 App
adb install -r local/parasite.apk

# 3. 检查
adb shell su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh status'
```

`status` 至少应满足：`api` 为当前 API、`module.version` 与 ZIP 一致、`agent.running=true`、`layer_selection.available=true`。

## 2. 设备与版本前提

### 2.1 设备

| 项目 | 要求 |
| :--- | :--- |
| 架构 | `arm64-v8a`，模块和工具只有 ARM64 版本 |
| Android | 最低 API 26（Android 8.0）；真机实测 Android 15 |
| Root | KernelSU / SukiSU 已实测；APatch / Magisk 未做真机验收 |
| `resetprop` | 默认附加流程需要；KSU 自带，Magisk 需确认在 PATH |
| 目标应用 | 必须 64 位安装，存在 `lib/arm64` |
| 文件系统 | 目标不能是 Play 流式安装的 `incremental-fs`；否则走安装修复 |
| PC 回放 | RenderDoc 官方 1.46+ |

APatch 的 WebUI 桥接存在，但 `resetprop` 探测没有 APatch 专用目录；APatch 用户必须保证 `resetprop` 在 PATH。Magisk 没有 KSU WebUI，日常使用 App + `rdoc.sh` CLI。

### 2.2 版本配对

| 组件 | 写作时快照 | 权威来源 |
| :--- | :--- | :--- |
| 模块 | `v0.13.0` / versionCode 14 | `module/module.prop` |
| App | `0.7.1+8` | `app/pubspec.yaml` |
| API | 4 | `module/bin/rdoc.sh` 的 `API_VERSION` |
| RenderDoc 协议 | 9 | `module/src/rdoc_trigger.c` |

App 只允许当前 API 的操作；旧模块只能读取状态确认版本。升级时 App 与模块应一起更新。

查看设备实际值：

```sh
adb shell su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh status'
adb shell dumpsys package com.rdcparasite.console | grep -E 'versionName|versionCode|minSdk'
```

## 3. 安装 root 模块

### 3.1 推荐：KernelSU / SukiSU 管理器

1. 管理器 → 模块 → 从存储安装 → 选择 `parasite_<version>.zip`。
2. 安装完成后重启设备。
3. 重启后 `service.sh` 读取 `/data/adb/parasite/config.sh`；默认 `agent=1`，会启动 root agent，并执行一次过期层日志清理。

### 3.2 CLI：`ksud module install`

```sh
adb push local/parasite_<version>.zip /data/local/tmp/
adb shell su -c 'ksud module install /data/local/tmp/parasite_<version>.zip'
adb reboot
```

### 3.3 `modules_update` 的语义

KSU 常规模块安装会先把文件放到 `/data/adb/modules_update/parasite`，重启后生效。也可以在停 agent 后手动移到 `/data/adb/modules/parasite` 来避免重启，但这只适合**已有配置的更新**。

**首次安装必须走管理器或 `ksud` 安装器**：`module/customize.sh` 负责设置执行位并创建 `/data/adb/parasite/config.sh`。只手工解压到 `modules_update` 不会执行 `customize.sh`，`service.sh` 读不到 `agent=1`，开机不会启动 agent。

### 3.4 安装器做了什么

`module/customize.sh`：

- 设置模块目录与关键脚本/工具的执行位。
- 仅在 `/data/adb/parasite/config.sh` 不存在时创建默认配置。
- 默认值包括：`settings_gate=1`、`force_debuggable=1`、`layer_source=bundled`、`trigger_wait=90`、`trigger_mode=auto`、`agent=1`、`collect=1`、`layer_log_keep=7`。
- 配置在模块目录之外，升级模块不会重置。

`module/service.sh` 开机时：

- 执行一次 `rdoc.sh layer-logs`，清理超过保留期的层日志。
- 仅当 `agent=1` 时启动 root agent，不等待 App 目录或存储就绪。

### 3.5 安装后的目录

```text
/data/adb/modules/parasite/
  module.prop
  customize.sh
  service.sh
  action.sh
  uninstall.sh
  bin/
    rdoc.sh
    rdoc-agent.sh
    rdoc-deploy.sh
    rdoc-repair.sh
    rdoc-repair-worker.sh
    rdoc-target.sh
    rdoc-layer.sh
    rdoc-files.sh
    rdoc-catalog.sh
    rdoc-locks.sh
    rdoc-platform.sh
    rdoc-logs.sh
    rdoc-launch.sh
    rdoc-compat.sh
    rdoc-about.sh
    rdoc-control
    rdoc-capture
    rdoc-trigger
    rdoc-layer
  webroot/index.html
  tools/
    libVkLayer_GLES_RenderDoc.so
    BUNDLED_SHA256
    BUILD_INFO.json
```

运行数据在 `/data/adb/parasite/`，包括 `config.sh`、`agent.pid`、`layers/`、`compat/`、`launch/`、`repair-jobs/`、`export-jobs/`、`backups/` 和日志回退目录。

## 4. 安装 App

```sh
adb install -r local/parasite.apk
```

| 项 | 值 |
| :--- | :--- |
| 包名 | `com.rdcparasite.console` |
| 入口 | `com.rdcparasite.console/.MainActivity` |
| minSdk | 26 |
| 签名 | 原 release keystore；证书 SHA-256 `4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc` |

- 必须使用原签名覆盖安装才能保留数据。签名不一致会报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`；不要用 debug APK 覆盖 release。
- 如果必须卸载重装，先备份 App 私有数据与 `/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc`，卸载会删除这些内容。
- App 不申请存储权限，通过 MediaStore / FileProvider 导出和分享。
- App 不直接调用 `su`：本 ROM 的 susfs `try_umount` 会把 KSU 的 su 从 App 命名空间摘掉，所有特权操作都走 App 私有目录中的 token 请求通道。

App 声明的权限：

- `SYSTEM_ALERT_WINDOW`：悬浮窗。
- `FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`：悬浮窗前台服务。
- `FOREGROUND_SERVICE_DATA_SYNC`：导出前台服务。
- `POST_NOTIFICATIONS`：Android 13+ 截帧/导出通知。

## 5. 安装后验证

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh
adb shell su -c "sh $SH status"
adb shell su -c "sh $SH agent status"
adb shell dumpsys package com.rdcparasite.console | grep -E 'versionName|versionCode|minSdk'
```

检查项：

| 检查 | 期望 |
| :--- | :--- |
| `status.api` | 与 App 支持的 API 一致（当前 4） |
| `status.module.version` | 与模块 ZIP / `module.prop` 一致 |
| `status.agent.running` | `true`，且系统中只有一个 agent 进程 |
| `status.layer_selection.available` | `true` |
| `status.layer.sha256` | 与 `tools/BUILD_INFO.json` 的 `deployment.sha256` 一致 |
| App `versionName` / `versionCode` | 与 `app/pubspec.yaml` 一致 |
| App 签名 | 原 release 证书 |
| `about.build_record_state` | `present`（有构建记录时） |

如果 App 显示读不到模块状态，先确认模块已安装、agent 已运行、`status` 返回当前 API；必要时执行 `rdoc.sh agent start`。完整命令索引见 [../reference/CLI.md](../reference/CLI.md)。

## 6. 升级与热更新

### 6.1 整包升级

推荐路径：用管理器刷新的模块 ZIP，重启。安装器会重新设置执行位并保留 `/data/adb/parasite/config.sh`。

### 6.2 热更新（不重启）

适用于已有配置的模块更新。**默认不备份**：只有用户需要回滚保险时，先说明并征得同意再备份。备份建议放 `/data/local/tmp/parasite-module-backup-<时间戳>`，不要放 `/data/adb/parasite` 下（卸载脚本会删除整个目录）。

步骤：

1. 停止 agent 和它管理的 worker：

   ```sh
   adb shell su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh agent stop'
   ```

2. 把变更文件推送到 `/data/local/tmp/`，再用 root 复制进模块目录。至少覆盖本次变更的：
   - `module.prop`
   - `bin/*.sh`（`rdoc.sh` 会 source 同目录的多个脚本，不能只替换一个）
   - `bin/rdoc-trigger`、`bin/rdoc-capture`、`bin/rdoc-control`、`bin/rdoc-layer`
   - `webroot/index.html`
   - 如有变化：`tools/libVkLayer_GLES_RenderDoc.so`、`tools/BUNDLED_SHA256`、`tools/BUILD_INFO.json`

   `customize.sh` 是安装阶段文件，不需要放进运行目录。

3. 恢复权限并校验哈希：

   ```sh
   adb shell su -c 'chmod 755 /data/adb/modules/parasite/*.sh /data/adb/modules/parasite/bin/*'
   adb shell su -c 'chmod 644 /data/adb/modules/parasite/module.prop /data/adb/modules/parasite/webroot/index.html'
   adb shell su -c 'sha256sum /data/adb/modules/parasite/bin/rdoc.sh'
   ```

   逐个与推送前文件或 ZIP 内哈希比对。

4. 启动 agent 并验证：

   ```sh
   adb shell su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh agent start'
   adb shell su -c 'sh /data/adb/modules/parasite/bin/rdoc.sh status'
   ```

5. 如果替换了层 SO，必须重新附加（arm）；旧的目标 lib 目录不会自动更新。

### 6.3 维护者整包部署

`python scripts/deploy_release.py` 是维护者用的自动部署路径：

- 要求 `local/parasite_<version>.zip` 存在，且 `app/build/.../app-release.apk` 是本次构建。
- 停止 App、写 `stopping` 标记、停 agent、disarm、中止未完成导出任务。
- 解压 ZIP 到暂存目录，逐文件校验 SHA-256，检查没有 `src/`、`..` 或绝对路径。
- 推送并校验远端文件，安装匹配 APK。
- 把旧 `/data/adb/modules/parasite` 移到 `/data/local/tmp/parasite-old-runtime`，新目录移入，启动 agent，校验 API 与模块版本。
- 不执行 `customize.sh`，因此不能当首次安装路径。

## 7. 安装修复（Play 增量 / PairIP）

需要修复的情况：

- `status.targets[].install.fs` 为 `incremental-fs`。
- 附加失败并输出 `install_incremental`。

入口：

```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh
adb shell su -c "sh $SH repair start com.example.game"
adb shell su -c "sh $SH repair status"
adb shell su -c "sh $SH repair cancel <JOB>"
adb shell su -c "sh $SH repair cleanup"
```

注意：

- 修复完成后**不会自动附加**，需要手动重新附加。
- PairIP 应用重装后必须把安装来源恢复为 `com.android.vending`，否则会卡在 `LicenseActivity`。
- 修复会停框架、重写 `packages.xml` 的目标包来源字段；进入 spoofing 阶段后不可取消。
- 状态机、错误码、空间预检和 packages.xml 细节见 [../reference/REPAIR_INSTALL.md](../reference/REPAIR_INSTALL.md)。

## 8. 卸载与回滚

### 8.1 卸载模块

优先用 KSU / SukiSU 管理器卸载。`module/uninstall.sh` 会：

1. 写 `stopping` 标记，停止 agent。
2. 如果有 repair worker 存活，拒绝卸载。
3. 取消并等待 export worker / copy helper。
4. 获取操作锁。
5. 对所有目标 force-stop，删除部署层、`parasite-compat.conf`、`parasite-layer.conf`。
6. 恢复 `ro.force.debuggable=0`，清理 gpu_debug settings 和 debug 属性。
7. 删除 `/data/adb/parasite`。
8. 保留已归集的 RDC 和已发布导出。

注意：`/data/adb/parasite` 下的 `backups/`、`layers/`、`repair-jobs/` 会被一起删除。不要把唯一回滚备份放在这里。

### 8.2 卸载 App

卸载 App 会由 Android 删除其 media 目录，包括归集产物。卸载前先备份：

```sh
adb pull /sdcard/Android/media/com.rdcparasite.console/files/RenderDoc
adb pull /sdcard/Download/RDCParasite
```

### 8.3 回滚模块

- 重新刷旧版模块 ZIP，重启。
- 或恢复之前保存的模块树到 `/data/adb/modules/parasite`，再 `agent start` 并检查 `status`。
- `deploy_release.py` 会把被替换的旧树放在 `/data/local/tmp/parasite-old-runtime`；`clean_device.py` 默认保留每个 recovery family 的最新一份。
- 如果更新或卸载中断，可能残留 `/data/adb/parasite/stopping`。确认没有 worker 后，执行 `disarm`，删除 `stopping`，再重试。

### 8.4 回滚 App

- 必须使用原签名，且 versionCode 不低于当前安装版本；Android 会拒绝降级安装。
- 不要照搬旧文档中的 `baseline-code3.apk`：当前 App 已是 code 8，那个基线只适用于当时的 App。
- 正确做法：准备同签名、versionCode ≥ 当前值的基线 APK。必要时按发布记录中的方法调整 versionCode 后用原签名重签。
- `scripts/rollback_release.py` 默认只校验；`--apply` 才会恢复基线。它默认工作目录是旧版本的 `local/repair-v0.7.0`，使用前按当前版本调整或显式传入 bundle。

### 8.5 repair 的 packages.xml 回滚

repair worker 在 spoofing 阶段会备份到 `/data/adb/parasite/backups/packages.xml.bak-<时间戳>`。失败时只定向还原目标包的四个来源字段，不整库覆盖，避免丢掉窗口内其他安装变更。备份只保留最近 3 份。

## 9. 目录与备份

| 路径 | 内容 | 备注 |
| :--- | :--- | :--- |
| `/data/adb/modules/parasite` | 模块运行目录 | 卸载时删除 |
| `/data/adb/parasite` | 配置、状态、日志、备份、repair/export 任务 | 卸载时删除，重要备份不要放这里 |
| `/data/user/0/com.rdcparasite.console/files` | App 私有请求/响应、token、导出暂存 | 卸载 App 时删除 |
| `/sdcard/Android/media/<目标包名>/files/RenderDoc` | 层原始产物 | 归集失败时的兜底 |
| `/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc` | 归集目录 | App 卸载时可能被系统删除 |
| `/sdcard/Android/media/com.rdcparasite.console/files/logs` | 模块日常日志 | 存储不可用时回退到模块数据目录 |
| `/sdcard/Download/RDCParasite` | App 导出 | 卸载 App 不会删除，但仍建议备份 |

## 10. 故障排查

| 现象 | 先检查 | 处理 |
| :--- | :--- | :--- |
| App 读不到模块状态 | 模块是否安装、agent 是否运行、`status` 是否返回当前 API | 安装/升级模块；`rdoc.sh agent start` |
| 提示需要同步升级 App 和模块 | `status.api` | 同时升级 App 与模块 |
| `not installed` / `no arm64 lib dir` | 包名、是否 64 位安装 | 安装 64 位版本；32 位应用不支持 |
| `install_incremental` | `status.targets[].install.fs` | 走 `repair start PKG` |
| `libdir_unwritable` | root、目录权限、SELinux | 确认 root 生效；必要时 repair |
| `deployed but unlabelled` | `ls -laZ <libdir>/<layer>` | `chcon` 失败；重新 arm 并检查 SELinux |
| 层没有加载 | `ro.force.debuggable`、gpu_debug settings、`debug.gles.layers` | 确认 `resetprop` 可用；确认 arm 输出 |
| GLES 游戏无 overlay / 无截帧 | `debug.gles.layers` 是否为空 | 设置 `debug.gles.layers=<部署名>`；只设 settings 不够 |
| 有 Vulkan 捕获但无 overlay | `overlay` 配置、层能力 | `rdoc.sh overlay on`；外部未知层可能不支持 |
| socket 无捕获 | `target list`、目标是否出帧、端口 38920–38927 | 多进程时先选唯一进程；可用 `trigger 1 prop` 回退 |
| trigger 报目标未运行 | `pidof <pkg>` | 先 `launch`，等游戏持续出帧 |
| agent 起不来 | `/data/adb/parasite/stopping`、agent 日志 | 确认无 worker 后删除 `stopping`，再 `agent start` |
| 热更新后行为异常 | 是否只替换了部分脚本、CRLF、权限 | 重新推全部 sourced 脚本；`chmod 755`；校验哈希 |
| repair 失败 | `repair status` 的 `error` | 按错误码处理；空间不足清空间，缺 `abx2xml` 中止 |
| 卸载失败提示 recovery state retained | repair/export worker、目标进程 | 停 worker、force-stop 目标、`disarm` 后重试 |
| App 安装报 `UPDATE_INCOMPATIBLE` | APK 签名 | 使用原 release 签名；不能覆盖时备份后卸载重装 |
| 捕获产物消失 | 是否卸载了 App、`collect` 配置 | App 卸载会删除归集目录；游戏目录仍有兜底 |

---

相关文档：

- 构建：[BUILD.md](BUILD.md)
- 模块接口与配置：[../reference/MODULE.md](../reference/MODULE.md)
- App 使用与权限：[../reference/APP.md](../reference/APP.md)
- 安装修复机制：[../reference/REPAIR_INSTALL.md](../reference/REPAIR_INSTALL.md)
- 实时控制与回滚：[../reference/LIVE_TARGET_CONTROL.md](../reference/LIVE_TARGET_CONTROL.md)
