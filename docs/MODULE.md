# Parasite 模块 v0.5.0（API 3）

模块提供 root agent、捕获层部署、截帧、文件工具、WebUI 和 action 菜单。App 0.2.0+2 配合 API 3；原 API 2 命令与 JSON 字段继续兼容。未武装时不投送层、不设置捕获属性；`service.sh` 仅在配置 `agent=1` 时启动代理。

## 安装与目录

### 按目标的高级兼容设置

Flutter「设置 → 高级兼容设置」按当前目标保存 `hook_policy=auto|legacy` 与
`deployment_name=parasite|original`，默认 `auto` / `parasite`。修改前需要解除武装，重新武装并启动生效。
传统方式跳过新增的短入口处理，仍使用原 interceptor 与 PLT/dlsym 回退，不等于禁用捕获。
文件名策略只影响默认层；自定义 SO 保留原名。模块 tools 中的默认 SO 名称始终不变。

CLI：`rdoc.sh compat-set PACKAGE hook_policy auto` 或
`rdoc.sh compat-set PACKAGE deployment_name parasite`。配置存于
`/data/adb/parasite/compat/PACKAGE`，不会作为 shell 脚本执行；更新模块保留配置。
武装时生成应用 lib 目录中的 `parasite-compat.conf`，层在启动注册 hooks 时读取。

API 3 增加 `capabilities.compatibility` 与 `status.compatibility`，旧客户端继续兼容。
状态区分所选策略、实际投送文件和当前 PID 的运行日志。`runtime_hook` 为 `short`、`inline`、
`fallback` 或 `unknown`；`engine_capture=observed` 仅表示当前 Unity 引擎注入和层初始化日志已出现，
不代替 RDC 回放验收。没有记录时显示尚未确认，不能据配置推断成功。

`bash scripts/build_module_zip.sh` 生成 `local/parasite_v0.5.0.zip`，在 KSU / SukiSU 管理器安装。配置位于模块外的 `/data/adb/parasite/config.sh`，更新保留已有配置。

常规模块安装先放入 `modules_update`，重启后生效。本轮已备份旧模块并直接更新运行目录、重启 agent，未重启设备。后续测试更新也应先备份、停止 agent、复制文件、校验权限 / 哈希，再启动，避免执行中替换脚本。

| 路径 | 用途 |
| --- | --- |
| `bin/rdoc.sh` | 状态、互斥、配置、目标、武装、启动、触发和命令分发 |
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

WebUI 添加 / 移除 / 选择目标，显示当前目标、层状态和产物；提供 agent 启停、开机开关、武装 / 解除 / 启动 / 截帧。action 菜单：音量＋切换，音量－确认，30 秒无操作退出；可启动代理、停止代理、武装、解除。

多目标是“列表＋当前目标”；默认武装、启动、截帧与界面删除针对当前目标。解除默认清理全部配置目标。武装期间禁止更换列表 / 当前目标 / 层文件。旧配置缺少 active_target 时选第一项，读取时不重写原配置。

| 配置 | 默认 | 含义 |
| --- | --- | --- |
| `targets` | `com.hottagames.yh.laohu` | 空格分隔目标列表 |
| `active_target` | 第一项目标 | 当前控制目标 |
| `settings_gate` | `1` | 武装时写入 gpu_debug_* settings |
| `force_debuggable` | `1` | 武装时打开 ro.force.debuggable |
| `so_file` | `libVkLayer_GLES_RenderDoc.so` | 模块 tools 下的投送层 |
| `trigger_mode` | `auto` | auto / prop / socket |
| `trigger_wait` | `90` | 写入等待上限，1–600 秒 |
| `overlay` | `unset` | 1 / 0 / unset，层内文字开关 |
| `launch_activity` | 空 | 完整 component、相对 Activity；空时自动解析 |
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

产物身份为包名＋来源 `media|data`＋文件名。status 保留 name / size / mtime，新增 package / origin / path；config 返回完整设置、active_target；agent 返回实际进程状态。名称允许空格 / 引号，拒绝路径分隔符、遍历路径和非 RDC。

status 新增 `capabilities.fast_control=true`。`control arm|disarm` 与原命令执行相同操作、共用互斥锁，并在同一响应返回 `{"code":退出码,"output":"命令输出","state":{"armed":布尔值,"targets":[实际目标状态],"props":实际属性}}`；即使操作失败，也以响应中的实际状态更新界面。`control state` 只读轻量状态。控制响应不计算 SO 哈希、枚举产物或扫描 logcat，App / WebUI 合并这些实时字段并保留原完整快照；未声明能力的旧模块使用原命令。

WebUI 与 App 的武装 / 解除按钮高亮当前实际状态，操作期间禁用重复点击并显示处理中提示。WebUI 在调用管理器 exec 前先完成一帧绘制，避免原生桥接阻塞页面时看不到等待提示；旧刷新响应不能回退新状态。

缩略图输出和导出暂存仅允许 App captures 目录内已存在的普通文件，规范化路径校验拒绝越界 / 符号链接，保持 App 文件属主和标签。

export-start 立即返回 job ID，长期复制不占用 agent。App 提供持久 UUID；同一 ID 重复请求只返回已有任务，避免恢复时重复复制。export-status 返回 state、bytes、total；完成时附 SHA-256。worker 分块复制、响应取消、校验源 / 副本哈希及源大小 / 时间未变。原 RDC 保留，导出不使用 ePacket_CopyCapture，也不把原产物标记为已取回。App 完成 MediaStore 发布、校验和分享。

设置、武装、解除、导入和产物命令共用目录锁，加载配置前取得锁；死进程锁可回收。agent 启停另用 agent-control.lock，防止并发重复启动，也能在长截帧命令期间停止代理。复制期间拒绝删除产物。安全导入验证 ELF64 / LE / AArch64 / ET_DYN 和层入口，暂存成功后备份原 SO，再替换；失败保持原 SO 和哈希。诊断复用层日志筛选，含配置、版本、SO 哈希和 agent 日志。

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
