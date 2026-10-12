> 当前 v0.8.0 / API 4 的文件身份、锁与删除接口见 [API_4.md](API_4.md)，持续连接和实例选择见 [LIVE_TARGET_CONTROL.md](LIVE_TARGET_CONTROL.md)。以下保留旧版本说明。

# Parasite 模块 v0.5.0（API 3）

模块提供 root agent、捕获层部署、截帧、文件工具、WebUI 和 action 菜单。App 0.2.0+2 配合 API 3；原 API 2 命令与 JSON 字段继续兼容。未附加时不投送层、不设置捕获属性；`service.sh` 仅在配置 `agent=1` 时启动代理。

## 安装与目录

### 按目标的高级兼容设置

Flutter「设置 → 高级兼容设置」按当前目标保存 `hook_policy=auto|legacy` 与
`deployment_name=parasite|original`，默认 `auto` / `parasite`。修改前需要解除附加，重新附加并启动生效。
传统方式跳过新增的短入口处理，仍使用原 interceptor 与 PLT/dlsym 回退，不等于禁用捕获。
文件名策略只影响默认层；自定义 SO 保留原名。模块 tools 中的默认 SO 名称始终不变。

CLI：`rdoc.sh compat-set PACKAGE hook_policy auto` 或
`rdoc.sh compat-set PACKAGE deployment_name parasite`。配置存于
`/data/adb/parasite/compat/PACKAGE`，不会作为 shell 脚本执行；更新模块保留配置。
附加时生成应用 lib 目录中的 `parasite-compat.conf`，层在启动注册 hooks 时读取。

API 3 增加 `capabilities.compatibility` 与 `status.compatibility`，旧客户端继续兼容。
状态区分所选策略、实际投送文件和当前 PID 的运行日志。`runtime_hook` 为 `short`、`inline`、
`fallback` 或 `unknown`；`engine_capture=observed` 仅表示当前引擎注入和层初始化日志已出现——
Vulkan 侧依据 `VKINJECT` 引擎记录加 Vulkan 层初始化，GLES 侧依据 `Initialising Android GLES layer`
加 OpenGLES capturer 注册（GLES 经 EGL 加载器装载，不产生 VKINJECT 记录）——不代替 RDC 回放验收。
`graphics_api` 标注证据来源（`vulkan` / `gles` / `unknown`）。没有记录时显示尚未确认，不能据配置推断成功。

`bash scripts/build_module_zip.sh` 生成 `local/parasite_v0.5.0.zip`，在 KSU / SukiSU 管理器安装。配置位于模块外的 `/data/adb/parasite/config.sh`，更新保留已有配置。

常规模块安装先放入 `modules_update`，重启后生效。本轮已备份旧模块并直接更新运行目录、重启 agent，未重启设备。后续测试更新也应先备份、停止 agent、复制文件、校验权限 / 哈希，再启动，避免执行中替换脚本。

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

首页及基础刷新使用只读 `rdoc.sh overview`（API 3，`capabilities.overview=true`），直接经过管理器执行，不依赖 root 代理。返回 `module.version`、`active_target`、`armed`、单个 `target`（`package/installed/deployed/pid`）、`agent`（`enabled/running/pid`）和 `app.installed`。`armed` 沿用模块整体附加语义；当前目标部署情况单列在 `target.deployed`。此接口不计算 SO 哈希、不枚举 RDC、不解析捕获日志或图形报告；`status` 与 `control` 原接口保持兼容。WebUI 与脚本须配套升级。

WebUI 首次进入、手动刷新及操作完成时查询概览，不进行周期轮询。失败保留并标记上次状态，禁用依赖有效状态的操作，但代理维护入口仍可使用；超时不重发写操作。应用未安装时展示配套 APK 安装说明。打开应用仅启动 `com.rdcparasite.console/.MainActivity`，不会自动附加或启动代理。

action 菜单保持不变：音量＋切换，音量－确认，30 秒无操作退出；可启动代理、停止代理、附加、解除。

底层保留“登记列表＋当前目标”以访问历史 RDC；App 控制页仅显示当前应用，通过“选择目标”切换。默认附加、启动、截帧与界面删除针对当前目标。解除默认清理全部配置目标。附加期间禁止更换列表 / 当前目标 / 层文件。旧配置缺少 active_target 时选第一项，读取时不重写原配置。

| 配置 | 默认 | 含义 |
| --- | --- | --- |
| `targets` | `com.hottagames.yh.laohu` | 空格分隔目标列表 |
| `active_target` | 第一项目标 | 当前控制目标 |
| `settings_gate` | `1` | 附加时写入 gpu_debug_* settings，并设置 `debug.gles.layers` 属性供 EGL 加载器装载 GLES 层 |
| `force_debuggable` | `1` | 附加时打开 ro.force.debuggable |
| `so_file` | `libVkLayer_GLES_RenderDoc.so` | 模块 tools 下的投送层 |
| `trigger_mode` | `auto` | auto / prop / socket |
| `trigger_wait` | `90` | 写入等待上限，1–600 秒 |
| `overlay` | `unset` | 1 / 0 / unset，层内文字开关 |
| `launch_activity` | 空 | 旧配置迁移来源；status 中返回当前应用的覆盖值，`set` 写当前应用独立配置 |
| `agent` | `1` | 开机启动代理；当前运行状态另由 agent start/stop 控制 |

`prop` 使用层的 `debug.rdoc.capturenow`；`socket` 连接抽象 Unix socket `@renderdoc_<port>`（协议 9）。流协议 chunk 64 字节对齐，握手与触发必须分开写入；详见 `src/rdoc_trigger.c`。auto 优先支持属性触发的层，失败再走 socket。游戏必须持续出帧。

## API 3

以下命令在设备以 root 运行，前缀为 `sh /data/adb/modules/parasite/bin/rdoc.sh`。App 使用参数数组，不拼接文件名或 Activity 的 shell 字符串。

```sh
status
about
control arm
control disarm
control state
arm
launch
trigger 1 auto
disarm
set launch_activity ''
launch-info com.example.game
launch-set com.example.game 'com.example.game/.MainActivity'
launch-set com.example.game ''
launch-migrate
target-add com.example.game
select-target com.example.game
target-remove com.example.game
agent start
agent stop
agent status
capture delete PACKAGE media NAME.rdc
capture delete-all PACKAGE
capture thumbnail PACKAGE media NAME.rdc APP_PRIVATE_EXISTING_JPG
capture export-start PACKAGE media NAME.rdc APP_PRIVATE_EXISTING_PART UUID
capture export-status UUID
capture export-cancel UUID
import-layer /sdcard/Download/libVkLayer_new.so
diagnostics
```

`capabilities.launch_profiles=true` 表示支持按应用保存启动入口。`launch-info [PACKAGE]` 只读返回 `package`、`default_activity`、`override_activity`、`effective_activity`、`warning`；解析失败时默认入口为空。查询和实际启动共用系统 LAUNCHER 解析，无法解析时启动保留 monkey 回退。`launch-set PACKAGE ACTIVITY [EXTRA_ARGUMENTS] [0|1]` 接受完整组件、完整类名或相对类名，完整组件的包名必须匹配目标；空字符串恢复自动。额外参数输入使用单行 `am start` 语法（例如 `--es mode "test value" --ez debug true`），支持引号、空值和反斜杠转义；按参数数组传递，不执行命令替换或通配符展开，禁止覆盖目标组件、包名和用户。省略第三个参数保留已保存参数，传空字符串清空。无法解析默认入口且存在参数时提示选择明确 Activity，避免 monkey 回退丢失参数。配置保存在 `/data/adb/parasite/launch/PACKAGE`，第一行组件、第二行额外参数、第三行启用状态（0/1），纯文本、不作为 shell 执行，使用操作锁和原子替换。

安装或首次有锁操作会执行一次迁移，将旧全局入口绑定到切换前的当前目标；原值保存在 `.legacy-activity`，原目标在 `.legacy-target`。不匹配的旧入口不生效，通过 `warning` 提示重新确认，保存该应用的新配置后清除提示。`.migrated` 防止清空配置后旧值复活。只读查询不触发磁盘迁移。旧 `set launch_activity` 命令仍可用，但只作用于当前应用；修改 config.sh 的旧全局字段不再覆盖已迁移的配置。

App 的启动 Activity 编辑器位于控制卡片中，空值灰字展示真实默认组件，下方“使用额外启动参数”开关默认关闭，开启后才展示参数框；开关、参数与 Activity 共用保存并按应用恢复，关闭保留参数但启动不传递；未记录启用状态的旧配置也默认关闭；“恢复自动入口”只重置 Activity，保留额外参数；存在草稿时，切换或启动前需保存、放弃或取消。未声明该能力的模块显示升级提示并禁用编辑。输入框右侧的选择图标通过 Android PackageManager 扫描该应用声明的全部 Activity（含别名和内部入口）；灰黑渐变遮罩上的窗口支持搜索、标记默认入口和禁用已停用项。选择仅填写草稿，不会启动应用或自动保存。

产物身份为包名＋来源 `media|data`＋文件名。status 保留 name / size / mtime，新增 package / origin / path；config 返回完整设置、active_target、collect；agent 返回实际进程状态。名称允许空格 / 引号，拒绝路径分隔符、遍历路径和非 RDC。

产物归集：模块默认（`collect=1`）把抓帧完成的 RDC 从目标应用自己的 RenderDoc 目录移动到控制端自己的 `/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc`，让所有游戏的产物集中在一处。移动是 `/data/media/0` 内的同分区重命名，瞬时完成，大小不变；冲突时保留较新副本。quick 模式（status 与 agent 每 15 秒）只移动超过一分钟的文件，因此不会与 trigger 的"新产物出现"判定竞争；full 模式（trigger 成功后、`rdoc.sh collect`）额外等待文件大小稳定。归集后的产物 package 从文件名前缀（RenderDoc 命名 `<包名>_<日期>_<时间>_frame<N>.rdc`）解析回目标包名，origin 仍报 `media`，协议字段不变。`capture delete / thumbnail / export-start` 的路径解析按"归集目录 → 目标 media → 目标 data"顺序命中，导出重试继续可用；delete-all 同步清理归集目录中该包名的产物。包名校验只做字符合法性，不要求在目标列表内——控制端时间线会列出后续从配置移除的目标的产物，其删除 / 缩略图 / 导出必须仍然可用。游戏目录始终保持兜底枚举，移动失败的产物不会丢失；`set collect 0` 可整体停用归集。归集目录属于控制端应用，App 卸载时被系统一并删除；层日志 `RenderDoc_app_*.log` 仍留在各游戏目录。

status 新增 `capabilities.fast_control=true`。`control arm|disarm` 与原命令执行相同操作、共用互斥锁，并在同一响应返回 `{"code":退出码,"output":"命令输出","state":{"armed":布尔值,"targets":[实际目标状态],"props":实际属性}}`；即使操作失败，也以响应中的实际状态更新界面。`control state` 只读轻量状态。控制响应不计算 SO 哈希、枚举产物或扫描 logcat，App / WebUI 合并这些实时字段并保留原完整快照；未声明能力的旧模块使用原命令。

App 的附加 / 解除按钮高亮当前实际状态；WebUI 在首页使用带文字的状态点，并在备用控制中禁用已经匹配当前状态的按钮。操作期间禁用重复点击并显示处理中提示。WebUI 在调用管理器 exec 前先完成绘制，避免原生桥接阻塞页面时看不到等待提示；完成后读取轻量概览，旧刷新响应不能回退新状态。

缩略图输出和导出暂存仅允许 App captures 目录内已存在的普通文件，规范化路径校验拒绝越界 / 符号链接，保持 App 文件属主和标签。

export-start 立即返回 job ID，长期复制不占用 agent。App 提供持久 UUID；同一 ID 重复请求只返回已有任务，避免恢复时重复复制。export-status 返回 state、bytes、total；完成时附 SHA-256。worker 分块复制、响应取消、校验源 / 副本哈希及源大小 / 时间未变。原 RDC 保留，导出不使用 ePacket_CopyCapture，也不把原产物标记为已取回。App 完成 MediaStore 发布、校验和分享。

设置、附加、解除、导入和产物命令共用目录锁，加载配置前取得锁；死进程锁可回收。agent 启停另用 agent-control.lock，防止并发重复启动，也能在长截帧命令期间停止代理。复制期间拒绝删除产物。安全导入验证 ELF64 / LE / AArch64 / ET_DYN 和层入口，暂存成功后备份原 SO，再替换；失败保持原 SO 和哈希。诊断复用层日志筛选，含配置、版本、SO 哈希和 agent 日志。

请求通道见 [APP.md](APP.md)：token、UUID、原子提交、队列与兼容旧响应。agent 发布响应前匹配 App 属主 / 600 权限 / SELinux 标签，不依赖管理器的 umask。

## 原生工具构建与回放

使用当前 RenderDoc 源码和同版本 SO。本机已验证的 WSL 工具链是 NDK r16b clang / libc++_static / arm64-v8a / android-23：

```sh
cmake -S /mnt/d/Projects/rdc_parasite/module/src -B /home/danny/rdoc-helper-libcxx \
  -DCMAKE_TOOLCHAIN_FILE=/home/danny/android-ndk-r16b/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DANDROID_STL=c++_static \
  -DCMAKE_BUILD_TYPE=Release -DRENDERDOC_SOURCE=/mnt/d/Projects/renderdoc \
  -DRENDERDOC_LIBRARY=/home/danny/build-android-arm64/lib/libVkLayer_GLES_RenderDoc.so
cmake --build /home/danny/rdoc-helper-libcxx -j4
```

设备示例：

```sh
LD_LIBRARY_PATH=/data/adb/modules/parasite/tools \
  /data/adb/modules/parasite/bin/rdoc-capture verify /path/capture.rdc /data/local/tmp/replay.png
```

完整验证包含 OpenFile → OpenCapture → 枚举绘制动作 → 首 / 中 / 末绘制事件 → 末尾颜色输出纹理读回 → PNG。当前 Adreno 830 已通过历史和本轮新 RDC，具体事件与证据见 [VALIDATION_0.5.0.md](VALIDATION_0.5.0.md)。PC NVIDIA 缺 QCOM 扩展，不作为本轮回放环境。

当前层 SHA-256 为 `46d9d76c5c5ececb09590d9a98ad6b3c5a1f1c364fae4f2be6001fa9dcbe1fce`，Build ID 为 `7f4f95c64e39398c63bb1a1aa46d54a377f291f1`。已补全 Unity 的全局 Vulkan 入口查询注入，实机验证见 [终末地修复报告](TARGET_ENDFIELD_2026-09-30.md)。历史 guard-only 705a14ed 版本另见 RenderDoc 的 HANDLE_GUARD_ANDROID.md。帧生成仍禁用，严格句柄守卫和 optical-flow TODO 保留。

维护状态、备份规则和剩余旧系统验证见 [TODO.md](TODO.md)。删除前先备份并校验，不能用删除代替本轮交付收尾。

## 关于接口与构建记录

`status.capabilities.about=true` 表示支持只读 `about` 命令；API 仍为 3，原有字段与控制流程兼容。`about` 返回 schema 1：`status` 是本次完整状态；`module_details` 包含名称、versionCode、作者、配置目录；`environment` 包含内核、SELinux 和有来源标注的 GLES 系统报告。构建记录以 `build_info_base64` 返回，避免多行 JSON 破坏 shell 的外层响应，`build_record_state` 为 present / missing / unreadable / invalid_size。读取大小限制为 256 KiB，记录从不作为 shell 配置执行。

`diagnostics --app-summary-base64 <摘要>` 可附加 App 的信息快照；参数采用单行 Base64，兼容代理的一行一个参数协议，模块只解码为文本，不执行内容。摘要参数限制约 64 KiB；旧模块继续使用无参数 diagnostics。

打包脚本使用 Python 3.6+，若 `tools/BUILD_INFO.json` 存在则核验实际打包 SO 的 SHA-256，拒绝过期记录；不存在时保留旧构建的打包兼容性。分发重命名不影响校验，`deployment` 记录源 artifact 与分发文件的对应关系。SO 导入保留原记录，但 App 根据新文件的实际哈希重新判断，不沿用旧版本信息。

Lima 构建在编译前记录 RenderDic 实际提交、源码修改状态、版本宏、源状态摘要和 CMake/NDK 输入，编译后检查源码未变化，再为导出的完整、stripped SO 和辅助工具记录哈希及 ELF Build ID。增量构建重新配置 Git 构建标识，并同样导出、检查、生成记录；打包使用导出目录内与这些二进制对应的记录。没有修改 RenderDic 捕获逻辑。

## 捕获层来源

v0.9.0 / App 0.5.0+5 新增 `capabilities.layer_sources` 及专用 `layer scan|status|select|migrate`。来源切换需先解除附加；通用 SO 导入停用。详情见 [LAYER_SOURCES.md](LAYER_SOURCES.md)。
