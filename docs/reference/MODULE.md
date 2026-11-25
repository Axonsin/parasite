# Parasite 模块

> 行为与接口参考。版本、命令和默认配置以 `module/module.prop`、`module/bin/rdoc.sh` 为准；构建见 [BUILD.md](../guides/BUILD.md)，安装、升级与卸载见 [INSTALL.md](../guides/INSTALL.md)。

模块提供 root agent、捕获层部署、截帧、文件工具、WebUI 和 action 菜单。未附加时不投送层、不设置捕获属性；`service.sh` 仅在配置 `agent=1` 时启动代理。

## 安装与目录

### 按目标的高级兼容设置

App「设置」按当前目标保存兼容设置，修改前需要解除附加，重新附加并启动生效。「RenderDoc → 目标应用兼容」保存 `hook_policy=auto|legacy` 与 `deployment_name=parasite|original|khronos|random`，默认 `auto` / `parasite`；「Frida → Frida 兼容」保存下面三项 Frida 设置，模块版本不报告某项时不显示对应控件。CLI 对应 `rdoc.sh compat-set`。

`frida_preload=<库文件名>`：每次 arm 将该目标配置写入 `parasite-frida.conf`，bootstrap 先加载目标原生 lib 目录中的这个库，再加载 Frida gadget。它用于目标库构造函数依赖单一 `linker64` 映射的兼容场景（例如 `com.manjuu.promilia` 的 `libmsaoaidauth.so`）；空值不预加载，失败时仅跳过 gadget，不影响 RenderDoc。

后两项由 bootstrap 在 gadget 加载后启动的监视线程执行，与预加载一起存于 `compat/PACKAGE` 并写入 `parasite-frida.conf`：

- `frida_rename=1`（默认）：把带 `frida`、`gmain`、`gdbus`、`gum-js`、`pool-ggbond` 等名字的线程改名为 `Binder:<pid>_<n>`。部分安全 SDK（如 `libmsaoaidsec.so`）在启动约 4 秒后读取各线程的 `comm`，出现这些名字即退出进程。
- `frida_unhook=<秒>`（默认 `0`）：在 gadget 加载后的这段时间内，把 `libc.so`、`linker64` 中被改写成可写的代码页按磁盘文件还原并恢复 `r-x`。Frida 启动时会在这两个文件里留内联 hook，登录后做代码完整性检查的目标（如 `com.manjuu.promilia`）需要开启，建议 `20`。窗口期内写入这些文件的其它 hook 同样会被清除，脚本里 `Interceptor` 写入的也不例外。

任一设置生效时，bootstrap 以 `RTLD_NODELETE` 把自己留在进程内：Vulkan loader 枚举完调试层即 `dlclose`，监视线程不能留在被卸载的层里。
传统方式跳过新增的短入口处理，仍使用原 interceptor 与 PLT/dlsym 回退，不等于禁用捕获。
文件名策略只影响默认层；自定义 SO 保留原名。模块 tools 中的默认 SO 名称始终不变。

CLI：`rdoc.sh compat-set PACKAGE hook_policy auto` 或
`rdoc.sh compat-set PACKAGE deployment_name parasite`；Frida 三项分别为
`rdoc.sh compat-set PACKAGE frida_preload libmsaoaidauth.so`、`frida_rename 1`、`frida_unhook 20`。配置存于
`/data/adb/parasite/compat/PACKAGE`，不会作为 shell 脚本执行；更新模块保留配置。
附加时生成应用 lib 目录中的 `parasite-compat.conf`，层在启动注册 hooks 时读取。

API 接口增加 `capabilities.compatibility` 与 `status.compatibility`，旧客户端继续兼容。
状态区分所选策略、实际投送文件和当前 PID 的运行日志。`runtime_hook` 为 `short`、`inline`、
`fallback` 或 `unknown`；`engine_capture=observed` 仅表示当前引擎注入和层初始化日志已出现——
Vulkan 侧依据 `VKINJECT` 引擎记录加 Vulkan 层初始化，GLES 侧依据 `Initialising Android GLES layer`
加 OpenGLES capturer 注册（GLES 经 EGL 加载器装载，不产生 VKINJECT 记录）——不代替 RDC 回放验收。
`graphics_api` 标注证据来源（`vulkan` / `gles` / `unknown`）。没有记录时显示尚未确认，不能据配置推断成功。

`bash scripts/build_module_zip.sh` 生成 `local/parasite_<module version>.zip`，在 KSU / SukiSU 管理器安装。配置位于模块外的 `/data/adb/parasite/config.sh`，更新保留已有配置。

安装、升级、热更新和卸载见 [INSTALL.md](../guides/INSTALL.md)。热更新默认不备份；只有用户需要回滚保险时，先说明并征得同意再备份。

| 路径 | 用途 |
| --- | --- |
| `bin/rdoc.sh` | 状态、互斥、配置、目标、附加、启动、触发和命令分发 |
| `bin/rdoc-agent.sh` | App 私有文件请求通道；优先进入 init 挂载命名空间 |
| `bin/rdoc-about.sh` | 只读模块、环境和 SO 构建来源信息 |
| `tools/BUILD_INFO.json` | 可选的、按 SO SHA-256 核验的构建记录 |
| `bin/rdoc-files.sh` | 层安全导入、诊断、来源明确的产物操作、异步复制任务 |
| `bin/rdoc-trigger` | ARM64 target-control 抽象 socket 触发工具 |
| `bin/rdoc-capture` | ARM64 ELF 校验 / JPEG 缩略图 / 分块复制 / 完整回放工具 |
| `src/` | 原生工具源码；打包时不包含源码 |
| `webroot/index.html` | 无外部依赖的 WebUI，封装管理器的 exec 回调接口 |
| `tools/libVkLayer_GLES_RenderDoc.so` | 与工具匹配的当前层 |
| `/data/adb/parasite/export-jobs/<id>/` | root 复制任务状态、日志、取消标记 |

## 控制与配置

WebUI 首页仅显示模块版本、当前目标、附加状态、目标进程及 root 代理状态，主入口为“打开 Parasite 应用”。“备用与维护”二级页面提供目标选择、附加、即时解除（会结束目标进程）、启动、固定 1 帧截取，以及代理启停和开机配置。诊断详情展开后才读取完整状态及最近 120 行日志。目标登记记录保留；WebUI 不再管理 RDC、移除目标或编辑高级启动配置。日常操作统一使用 Flutter 应用。

首页及基础刷新使用只读 `rdoc.sh overview`（`capabilities.overview=true`），直接经过管理器执行，不依赖 root 代理。返回 `module.version`、`active_target`、`armed`、单个 `target`（`package/installed/deployed/pid`）、`agent`（`enabled/running/pid`）和 `app.installed`。`armed` 沿用模块整体附加语义；当前目标部署情况单列在 `target.deployed`。此接口不计算 SO 哈希、不枚举 RDC、不解析捕获日志或图形报告；`status` 与 `control` 原接口保持兼容。WebUI 与脚本须配套升级。

WebUI 首次进入、手动刷新及操作完成时查询概览，不进行周期轮询。失败保留并标记上次状态，禁用依赖有效状态的操作，但代理维护入口仍可使用；超时不重发写操作。应用未安装时展示配套 APK 安装说明。打开应用仅启动 `com.rdcparasite.console/.MainActivity`，不会自动附加或启动代理。

action 菜单保持不变：音量＋切换，音量－确认，30 秒无操作退出；可启动代理、停止代理、附加、解除。

模块卡片（KSU 管理器读取的 `module.prop` description）由 `rdoc.sh card` 刷新，固定两行：

```text
status: ✅ success running · ⚪ Not attached
target: com.Sunborn.SnqxExilium
```

`rdoc.sh health` 输出同一套自检结果：agent 运行、API/版本、层可用、active_target 已安装。详细状态和限制见 [CLI.md](CLI.md) 的「模块健康」。

底层保留“登记列表＋当前目标”以访问历史 RDC；App 控制页仅显示当前应用，通过“选择目标”切换。默认附加、启动、截帧与界面删除针对当前目标。解除默认清理全部配置目标。附加期间禁止更换列表 / 当前目标 / 层文件。旧配置缺少 active_target 时选第一项，读取时不重写原配置。

| 配置 | 默认 | 含义 |
| --- | --- | --- |
| `targets` | `com.hottagames.yh.laohu` | 空格分隔目标列表 |
| `active_target` | 第一项目标 | 当前控制目标 |
| `settings_gate` | `1` | 附加时写入 gpu_debug_* settings，并设置 `debug.gles.layers` 属性供 EGL 加载器装载 GLES 层 |
| `force_debuggable` | `1` | 附加时打开 ro.force.debuggable |
| `trigger_mode` | `auto` | auto（socket 优先）/ prop / socket |
| `trigger_wait` | `90` | 写入等待上限，1–600 秒 |
| `overlay` | `unset` | 1 / 0 / unset，层内文字开关 |
| `launch_activity` | 空 | status 中返回当前应用的覆盖值，`set` 写当前应用独立配置 |
| `agent` | `1` | 开机启动代理；当前运行状态另由 agent start/stop 控制 |
| `frida` | `0` | `1` 时 arm 额外部署 Frida 载荷;每次附加掷随机文件名（libVkLayer_P\<hex\>.so / librs\<hex\>.so），disarm 一并移除。详见 [CLI.md](CLI.md) 的「Frida payload」 |
| `frida_port_roll` | `1` | 每次附加在 27000-27999 随机选 gadget 监听端口；`0` 固定 27042。实时端口见 status/overview 的 `frida.port` |
| `frida_source` | `bundled` | gadget 来源；当前仅 bundled（Florida 17.6.0），extended/official 为预留（TODO）。附加状态以上三个键均拒绝修改 |
| `layer_log_keep` | `7` | 层会话日志保留天数，0–365；`0` = 不清理。清理在解除附加与开机时执行，每个游戏目录始终保留最新一份 |

`prop` 使用层的 `debug.rdoc.capturenow`；`socket` 连接抽象 Unix socket `@renderdoc_<port>`（协议 9）。流协议 chunk 64 字节对齐，握手与触发必须分开写入；详见 `src/rdoc_trigger.c`。auto 优先 socket（与悬浮窗实时路径同口径），socket 未产出且层支持属性时才回退；属性模式主要供 adb 手动截帧调试。游戏必须持续出帧。

## 常用命令

以下为常用入口；完整命令、参数和返回字段以 [CLI.md](CLI.md) 和 [API_4.md](API_4.md) 的「操作命令」为准。命令在设备以 root 运行，前缀为 `sh /data/adb/modules/parasite/bin/rdoc.sh`。App 使用参数数组，不拼接文件名或 Activity 的 shell 字符串。

```sh
status
overview
about
control arm
control disarm
control state
arm
launch
trigger 1 auto
disarm
target-add com.example.game
select-target com.example.game
launch-info com.example.game
launch-set com.example.game 'com.example.game/.MainActivity'
agent start
agent stop
agent status
diagnostics
```

`launch-info [PACKAGE]` 只读返回 `package`、`default_activity`、`override_activity`、`effective_activity`、`warning`；解析失败时默认入口为空。查询和实际启动共用系统 LAUNCHER 解析，无法解析时启动保留 monkey 回退。`launch-set PACKAGE ACTIVITY [EXTRA_ARGUMENTS] [0|1]` 接受完整组件、完整类名或相对类名，完整组件的包名必须匹配目标；空字符串恢复自动。额外参数输入使用单行 `am start` 语法（例如 `--es mode "test value" --ez debug true`），支持引号、空值和反斜杠转义；按参数数组传递，不执行命令替换或通配符展开，禁止覆盖目标组件、包名和用户。省略第三个参数保留已保存参数，传空字符串清空。无法解析默认入口且存在参数时提示选择明确 Activity，避免 monkey 回退丢失参数。配置保存在 `/data/adb/parasite/launch/PACKAGE`，第一行组件、第二行额外参数、第三行启用状态（0/1），纯文本、不作为 shell 执行，使用操作锁和原子替换。

App 的启动 Activity 编辑器位于控制卡片中，空值灰字展示真实默认组件，下方“使用额外启动参数”开关默认关闭，开启后才展示参数框；开关、参数与 Activity 共用保存并按应用恢复，关闭保留参数但启动不传递；未记录启用状态的旧配置也默认关闭；“恢复自动入口”只重置 Activity，保留额外参数；存在草稿时，切换或启动前需保存、放弃或取消。输入框右侧的选择图标通过 Android PackageManager 扫描该应用声明的全部 Activity（含别名和内部入口）；灰黑渐变遮罩上的窗口支持搜索、标记默认入口和禁用已停用项。选择仅填写草稿，不会启动应用或自动保存。

产物身份以持久化 `capture_id` 为主；`status` 同时保留 `name` / `size` / `mtime` / `package` / `origin` / `path`。`config` 返回完整设置、`active_target`、`collect`；`agent` 返回实际进程状态。名称允许空格 / 引号，拒绝路径分隔符、遍历路径和非 RDC。完整规则见 [API_4.md](API_4.md)。

产物归集：默认 `collect=1` 会把完成的 RDC 从目标应用自己的 RenderDoc 目录移动到控制端媒体目录，使用同分区重命名，冲突时保留较新副本；游戏目录始终兜底枚举，移动失败的产物不会丢失。归集、索引、删除、缩略图与导出的完整规则见 [API_4.md](API_4.md)。层日志按 `layer_log_keep` 清理，每个目录始终保留最新一份。

status 新增 `capabilities.fast_control=true`。`control arm|disarm` 与原命令执行相同操作、共用互斥锁，并在同一响应返回 `{"code":退出码,"output":"命令输出","state":{"armed":布尔值,"targets":[实际目标状态],"props":实际属性}}`；即使操作失败，也以响应中的实际状态更新界面。`control state` 只读轻量状态。控制响应不计算 SO 哈希、枚举产物或扫描 logcat，App / WebUI 合并这些实时字段并保留原完整快照；未声明能力的旧模块使用原命令。

App 的附加 / 解除按钮高亮当前实际状态；WebUI 在首页使用带文字的状态点，并在备用控制中禁用已经匹配当前状态的按钮。操作期间禁用重复点击并显示处理中提示。WebUI 在调用管理器 exec 前先完成绘制，避免原生桥接阻塞页面时看不到等待提示；完成后读取轻量概览，旧刷新响应不能回退新状态。

缩略图输出和 App 导出暂存仅允许 App captures 目录内已存在的普通文件，规范化路径校验拒绝越界 / 符号链接，保持 App 文件属主和标签。

export-start 立即返回 job ID，长期复制不占用 agent。App 提供持久 UUID；同一 ID 重复请求只返回已有任务，避免恢复时重复复制。export-status 返回 state、bytes、total；完成时附 SHA-256。worker 分块复制、响应取消、校验源 / 副本哈希及源大小 / 时间未变。原 RDC 保留，导出不使用 ePacket_CopyCapture，也不把原产物标记为已取回。App 完成 MediaStore 发布、校验和分享。

CLI 另有 `capture export ID`，自动创建 job 并导出到 `/sdcard/Download/RDCParasite`，提交返回 `job` 与 `output`。公共模式使用独占临时文件，拒绝符号链接和覆盖，完成哈希校验后设置普通可读权限并触发媒体扫描（具体 owner/mode 由 Android/FUSE 映射）；`export-status` 终态附 `path` / `sha256`，取消和失败仅清理本次临时文件。它不改变 App 的 export-start 协议。

设置、附加、解除和产物命令共用目录锁，加载配置前取得锁；死进程锁可回收。agent 启停另用 agent-control.lock，防止并发重复启动，也能在长截帧命令期间停止代理。复制期间拒绝删除产物。诊断复用层日志筛选，含配置、版本、SO 哈希和 agent 日志。

请求通道见 [APP.md](APP.md)：token、UUID、原子提交、队列与兼容旧响应。agent 发布响应前匹配 App 属主 / 600 权限 / SELinux 标签，不依赖管理器的 umask。

## 原生工具构建与回放

构建命令、工具链矩阵和工具与层 SO 的配对要求见 [BUILD.md](../guides/BUILD.md) 第 7 节。设备回放示例：

```sh
LD_LIBRARY_PATH=/data/adb/modules/parasite/tools \
  /data/adb/modules/parasite/bin/rdoc-capture verify /path/capture.rdc /data/local/tmp/replay.png
```

完整验证包含 OpenFile → OpenCapture → 枚举绘制动作 → 首 / 中 / 末绘制事件 → 末尾颜色输出纹理读回 → PNG。当前 Adreno 830 已通过历史和本轮新 RDC，具体事件与证据见 [VALIDATION_0.5.0.md](../reports/VALIDATION_0.5.0.md)。PC NVIDIA 缺 QCOM 扩展，不作为本轮回放环境。

当前层哈希、Build ID 和构建环境以 `tools/BUILD_INFO.json` 与实际 `sha256sum` 为准，不在本文固定。已补全 Unity 的全局 Vulkan 入口查询注入，实机验证见 [终末地修复报告](../games/endfield/TARGET_ENDFIELD_2026-09-30.md)。帧生成仍禁用，严格句柄守卫和 optical-flow TODO 保留。

维护状态、备份规则和剩余旧系统验证见 [TODO.md](../TODO.md)。删除前先备份并校验，不能用删除代替本轮交付收尾。

## 关于接口与构建记录

`status.capabilities.about=true` 表示支持只读 `about` 命令；API 保持 4，原有字段与控制流程兼容。`about` 返回 schema 1：`status` 是本次完整状态；`module_details` 包含名称、versionCode、作者、配置目录；`environment` 包含内核、SELinux 和有来源标注的 GLES 系统报告。构建记录以 `build_info_base64` 返回，避免多行 JSON 破坏 shell 的外层响应，`build_record_state` 为 present / missing / unreadable / invalid_size。读取大小限制为 256 KiB，记录从不作为 shell 配置执行。

`diagnostics --app-summary-base64 <摘要>` 可附加 App 的信息快照；参数采用单行 Base64，兼容代理的一行一个参数协议，模块只解码为文本，不执行内容。摘要参数限制约 64 KiB；旧模块继续使用无参数 diagnostics。

打包脚本使用 Python 3.6+，若 `tools/BUILD_INFO.json` 存在则核验实际打包 SO 的 SHA-256，拒绝过期记录；不存在时保留旧构建的打包兼容性。分发重命名不影响校验，`deployment` 记录源 artifact 与分发文件的对应关系。SO 导入保留原记录，但 App 根据新文件的实际哈希重新判断，不沿用旧版本信息。

Lima 构建在编译前记录 RenderDic 实际提交、源码修改状态、版本宏、源状态摘要和 CMake/NDK 输入，编译后检查源码未变化，再为导出的完整、stripped SO 和辅助工具记录哈希及 ELF Build ID。增量构建重新配置 Git 构建标识，并同样导出、检查、生成记录；打包使用导出目录内与这些二进制对应的记录。没有修改 RenderDic 捕获逻辑。

## 捕获层来源

`layer scan|status|select` 管理来源选择；来源切换需先解除附加。详情见 [LAYER_SOURCES.md](LAYER_SOURCES.md)。
