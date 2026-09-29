# RDC Parasite（Flutter APK）—— 使用与实现

模块的 WebUI 只能做基本操作，细分设置和悬浮窗在这个 APK 里。它是 **Flutter 写的主界面 + 自写的
Kotlin 浮窗/前台服务/执行通道**（没有用第三方浮窗插件）。

## 为什么这个 App 不调 su

这台设备上 **应用进程根本看不到 `su`**：内核 KSU 的 `su` 是以 mount 形式提供的，而 susfs 的
`try_umount`（内核里 `CONFIG_KSU_SUSFS_TRY_UMOUNT` 开着）会把这类 mount 从应用命名空间里摘掉，
所以从应用 uid 执行 `/system/bin/su` 直接是 `ENOENT`（实测；`run-as` 与 App 自身都一样）。
其余隐藏特性（`CONFIG_KSU_SUSFS_SUS_PATH` 等）也开着，所以这不是"权限没给"，而是路径不可见。

与其让用户为这个工具放宽隐藏策略，模块自己提供了执行通道：

```
App 私有目录（/data/data/com.rdcparasite.console/files）
  parasite_token   App 生成一次的随机串，每个请求必须回显
  parasite_req     App 写：第 1 行 token，第 2 行命令，之后每行一个参数
  parasite_res     Agent 写：第 1 行 token，第 2 行退出码，之后是输出
```

模块里的 **root 侧 Agent**（`module/bin/rdoc-agent.sh`，由 `service.sh` 开机启动，或
`rdoc.sh agent start` 手动启动）每 0.3 秒看一次 `parasite_req`，把请求翻译成 `rdoc.sh <args>` 或
`sh -c <script>` 执行，然后把结果写回 `parasite_res`。请求在执行前先被 unlink，所以一条请求只会执行
一次；响应走临时文件 + rename，App 不会读到半个回复。

这个通道的好处：App 不需要任何权限、不弹 su 授权、不留 su 痕迹；坏处：有一个 root 循环进程
（可用 `rdoc.sh agent stop` 关掉，或配置 `agent=0` 让它开机不启动）。

## 构建与安装

```sh
bash scripts/build_app.sh            # release（首次会自动生成签名 keystore）
bash scripts/build_app.sh debug      # debug 版，便于看 logcat
adb install -r local/RDCParasite-<version>-release.apk
```

前置条件（本机已配好）：Flutter SDK（`D:\flutter`，脚本用 `FLUTTER=` 覆盖）、
`ANDROID_HOME`、JDK 21。两个与本机环境有关的坑已经写进工程里：

- `app/android/gradle.properties` 里给仓库域名配了 `nonProxyHosts`：本机全局
  `~/.gradle/gradle.properties` 把所有流量都指向本地代理，而 `flutter_tools` 自带的 Gradle 插件
  在走代理时会**静默**解析失败（`could not resolve plugin artifact
  org.gradle.kotlin.kotlin-dsl:...:6.4.2`，日志里没有任何网络错误）。
- `app/android/app/build.gradle.kts` 把 `ndkVersion` 钉到了本机实际安装的 NDK：Flutter 默认的
  NDK 版本这里没有，AGP 会尝试用 sdkmanager 自动安装并失败。App 没有 native 代码，任意已装
  NDK 都能满足构建。

## 权限

| 权限 | 用途 | 备注 |
| --- | --- | --- |
| `SYSTEM_ALERT_WINDOW` | 悬浮窗 | 只能在系统设置里授权；它同时是 Android 12+ 允许后台启动前台服务的条件 |
| `FOREGROUND_SERVICE` + `_SPECIAL_USE` | 悬浮窗存活 | `specialUse` 类型 + subtype 说明（Android 14+ 要求） |
| `POST_NOTIFICATIONS` | 前台服务通知 | 通知里带"关闭悬浮窗"动作 |
| `<queries>` LAUNCHER | 目标应用列表 | 用 intent 查询替代 `QUERY_ALL_PACKAGES` |

**不需要**存储权限：产物列表/删除、导出诊断包、导入层 `.so` 全部由 Agent 以 root 完成。

## 已知问题（下次要修的）

1. **悬浮窗面板的按钮点不到**：小球（收起态）能收到触摸并展开面板，但面板里的按钮在这台设备上
   收不到点击（触摸落到了下面的游戏）。已经按常见原因把窗口 flags 从
   `NOT_FOCUSABLE|LAYOUT_NO_LIMITS` 改成 `NOT_FOCUSABLE|NOT_TOUCH_MODAL`，仍未解决。
   下一步方向：给面板窗口去掉 `NOT_FOCUSABLE`（代价是会抢输入焦点），或换 `TYPE_PHONE`
   / 用 `SurfaceControl`；也可以改成"面板只读、操作走通知里的动作"。
2. `Settings.canDrawOverlays()` 在这台 ROM 上**不准**：appops 已经 allow 时它仍返回 false。
   所以授权状态只作提示，真正的判据是悬浮窗有没有真的加进窗口（服务失败会把原因回传给 App）。
3. 悬浮窗按钮点不到期间，**操作仍然可用**：App 界面里点「截帧」一样能截（实测 05:04 两次成功），
   只是那时 App 在前台、游戏在后台继续出帧。

## 实测记录（2026-09-30，HA29QMVJ / Android 15 / Adreno 830）

| 步骤 | 结果 |
| --- | --- |
| 安装 + 首次启动 | 状态卡读到模块：已武装、目标 `com.hottagames.yh.laohu`、模块 v0.3.0、API 2、产物 19 |
| App 内「武装」 | `ro.force.debuggable=1`、`gpu_debug_app` 正确、层文件进入游戏 lib 目录（adb 复核） |
| App 内「启动应用」 | 游戏起来，pid 与 App 显示一致 |
| App 内「截帧」 | 产出 `frame8473.rdc`、`frame11860.rdc`（05:04），游戏存活 |
| 悬浮窗 | 小球正常显示在游戏之上；面板内容（状态/按钮/最近产物/日志尾部）正确 |
| 悬浮窗按钮 | **未通过**（见已知问题 1） |
| 反作弊观察 | 全局悬浮窗（小球）存在期间游戏持续出帧、进程存活；层内 overlay 文字照旧 |

## 与模块的接口

App 只做两件事：读 `rdoc.sh status` 的 JSON，和调用 `rdoc.sh` 的命令（`arm`/`disarm`/`launch`/
`trigger N [mode]`/`overlay on|off|unset`/`log N`/`delete`/`set k v`/`agent start|stop|status`）。
`status` 里的 `api` 字段用来做版本校验（当前 2），不匹配时 App 会提示重新刷模块。
