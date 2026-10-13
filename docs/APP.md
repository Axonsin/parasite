> 当前 App 0.4.0+4 / 模块 v0.8.0 / API 4 的文件接口见 [API_4.md](API_4.md)，悬浮窗持续连接和实例选择见 [LIVE_TARGET_CONTROL.md](LIVE_TARGET_CONTROL.md)。以下保留旧版本说明。

# Parasite App 0.2.0+2

Flutter 主界面配合 Kotlin 悬浮窗、权限桥接与前台导出服务。模块 API 3 提供完整功能；API 2 保留基础控制，新功能提示升级。

App、模块 WebUI 和通知统一显示 Parasite，APK 文件名为 `parasite.apk`。Android 包 ID 保持 `com.rdcparasite.console`，覆盖安装继续保留数据和现有模块请求通道。

“设置 → 外观”支持浅色、深色、跟随系统，以及可选背景图片。壁纸默认关闭，选图后自动启用；控制、产物、设置和关于页共用固定壁纸，卡片保留半透明主题底色，弹窗、图片预览和原生悬浮窗保持原样。壁纸显示强度为 0–100%（默认 60%，越高越明显），背景模糊度为 0–20（默认 0）；拖动即时预览，松手保存，重启后保留。关闭壁纸保留图片和参数；恢复默认背景会清除图片、关闭壁纸并重置参数，不改变主题模式。系统选图支持 JPEG、PNG、WebP，图片保存到应用私有目录；取消或导入失败保留原背景，文件缺失时回退主题背景。

## 使用

1. 从 KSU / SukiSU 模块 WebUI 首页打开 Parasite 应用；代理未运行时，进入 WebUI 的“备用与维护”启动 root agent，或使用 action 菜单，然后在 App 刷新状态。
2. 在“控制”页添加 / 选择目标；界面每次只控制当前目标。附加期间先解除再切换。“状态明细”默认折叠，点击展开可查看层文件、系统属性与目标运行信息；刷新和切换页面保留展开状态。
3. 附加并启动游戏，等游戏持续出帧后截帧。悬浮窗小球可拖动，面板标题可拖动；面板按钮支持刷新、附加、解除、启动、截帧、收起和隐藏。
4. “产物”页把全部产物与导出记录合并为一条时间线，按时间倒序显示、不按当前目标筛选（含已从配置移除的目标的产物）；缩略图失败时显示占位图。导出到 `Download/RDCParasite`，任务显示进度、取消 / 失败重试、完成后的系统分享入口。原始 RDC 不删除，同名导出不覆盖。“全部删除”清理所有已配置目标与产物所属包的产物。归集目录属于本应用，App 卸载时会被系统一并删除。
5. “设置”页使用始终展开的分组卡片，依次为“截帧捕获 / 目标应用兼容 / 捕获层管理 / 附加行为 / 后台与通知 / 应用信息”。多选项统一使用标记当前值的弹出菜单；两种状态的配置使用开关。附加行为开关控制下一次附加时是否设置调试属性或写入 GPU 调试设置；开机代理开关影响后续开机，不会停止当前代理。等待时间使用独立保存按钮，刷新或切换页面保留未保存草稿。兼容设置显示当前目标、待生效提示和只读运行信息，附加期间禁止修改；旧模块根据能力隐藏不支持的选项。捕获层支持扫描并导入 arm64 SO。通知设置与关于使用统一跳转行。
6. “关于”页集中显示 App、模块、RenderDic/SO 版本与来源、SO 构建环境、手机环境和系统图形报告，提供复制诊断摘要、诊断导出、足迹提示、项目链接与离线开源许可。

SO 导入先暂存，校验 ELF64、小端、AArch64、共享库和 RenderDoc 层入口，再备份原文件并替换；附加期间禁止导入。诊断文件在 `/sdcard/Download/rdoc_diag_*.txt`，入口位于“关于”。

附加 / 解除按钮按模块确认的实际状态高亮：已附加时高亮“附加”，未附加时高亮“解除”。点击立即显示“正在附加 / 解除”，处理期间禁用重复操作；失败时保留实际状态并显示错误，不提前显示成功。

目标选择器每次打开都重新读取启动应用列表，按应用名称或包名筛选，包名不区分大小写。不会在进程中永久沿用首次读取的列表；读取失败时显示错误，避免继续展示过期缓存。现有 launcher `<queries>` 声明足够，本机已读取 45 个应用，无需 QUERY_ALL_PACKAGES 权限。


## 关于与信息来源

底部导航依次为“控制 / 产物 / 设置”。“日志与输出”位于控制页最下方，默认折叠，展开后上方显示最近操作结果，下方显示持续的层日志；不再单独显示命令输出卡片。首次展开自动读取层日志，保留开始 / 停止、自动滚动功能及 2000 行上限。“清空输出”和“清空日志”分别清除对应内容。收起、滚动离开或切换页面会保留操作结果、日志和读取状态。“关于”入口位于设置列表最末尾，模块无法连接时也可打开。点击后进入全屏二级页，顶部提供返回与刷新，返回后保留设置滚动位置。关于页第一次进入时采集，后续通过顶部刷新或下拉刷新更新；页面标明采集时间，刷新期间保留上次快照。SO 导入或模块版本变化后的状态刷新会使旧快照失效，下一次进入重新采集。

Android `environmentInfo` 桥接从已安装包和系统 API 读取真实 App 版本、构建号、图标、设备、内存、存储和权限，不依赖 root agent。App 来源记录由 Gradle 在构建时写入原生 assets，直接 Flutter / Gradle 构建均包含提交、源码修改状态、UTC 构建时间和可用的 Flutter/Dart SDK 版本。

新模块声明 `capabilities.about=true`，只读 `about` 命令返回同一次采集的 status、模块补充信息、SELinux、SurfaceFlinger 图形报告和构建记录。旧模块仅查询 status，并提示升级。代理不可用时保留本机信息；没有查询结果的字段显示未知。GPU/OpenGL 与 Vulkan 分别标明系统报告来源，不进行原生图形探测。悬浮窗系统授权与窗口实际运行状态分别显示。

SO 版本与构建环境来自 `tools/BUILD_INFO.json`，仅在其中某个 artifact 的 SHA-256 与模块内实际 SO 一致时显示；不按文件名猜测，也不将当前源码仓库版本当成历史 SO 版本。缺失、损坏、不匹配的记录不会显示其中的提交、Build ID 或工具链。模块内 SO 与各个已投送 SO 另行对比，完整符号版与 stripped 版分别按各自哈希匹配。

复制摘要使用明确字段列表，不复制设备序列号、IMEI、代理 token、产物列表或完整应用列表。完整诊断包在支持 about 的模块中包含同一 App/设备摘要，另含原有配置、代理/层日志，以及模块 about 信息。项目链接仅点击时打开系统浏览器，许可文本可离线查看。

## 权限与导出

- 系统悬浮窗授权从 App 跳转到系统设置。此 ROM 的 `Settings.canDrawOverlays()` 可能仍返回 false；以窗口是否实际添加成功和错误回显为准。
- Android 13+ 第一次截帧、启动悬浮窗或导出时请求通知权限。拒绝后提示设置入口，不反复弹窗，不阻止原操作。分别查询全局通知、悬浮窗、导出和截帧完成渠道。
- App 和悬浮窗截帧成功后，每个 RDC 发送一条“截帧 {应用名称} 已完成”通知，正文为完整 RDC 文件名，复用产物页缩略图缓存。独立“截帧完成”渠道允许顶部提醒，实际行为遵循系统设置；图片失败时退化为文字，后续更新图片不再次提醒。点击通知进入产物页并定位、高亮对应文件，已删除时提示。通知和后台索引、缩略图处理不延长截帧忙碌状态；进程退出后不新增保活服务。
- 悬浮窗使用 `specialUse` 前台服务；用户启动的导出使用 `dataSync` 前台服务。任务状态保存在 App 私有目录，服务重建可恢复未完成任务。
- root agent 分块读取源 RDC 到 App 已创建的私有文件；双方校验大小和 SHA-256，App 再通过 MediaStore 发布并读回校验。失败 / 取消清理暂存文件和未完成下载记录。
- Android 8–9 使用系统文件保存器和持久 URI 授权，尚待旧系统实机验收。App 不申请存储权限。
- 分享采用 `ACTION_SEND`、content URI、ClipData 和临时读授权；本轮只验证打开分享面板，没有发送给第三方。

## 请求通道

此设备应用命名空间看不到 su，特权操作统一经过模块 agent，不能在 App 内直接 exec su。App 的状态、日志、悬浮窗和文件命令共用公平队列。

私有目录为 `/data/user/0/com.rdcparasite.console/files`。每个新 App 进程更新 token，避免导出恢复时接收旧进程的响应。API 3 请求依次为 token、`@request=<UUID>`、命令、每行一个参数；响应为 token、相同 ID、退出码、输出。原子 rename 提交，拒绝迟到 / 串包响应。超时报告“可能仍在执行”，不自动重发截帧或删除。首次 status 使用兼容 API 2 的旧格式；旧响应超时后更换 token，避免误接迟到结果。

从管理器启动的 agent 优先进入 init 挂载命名空间，并使用标准 `/data/user/0` 路径，避免管理器中 `/data/data` 缺失。

App 刷新只请求一次完整 status，不再为检测 agent 先重复查询一次。支持 `capabilities.fast_control` 的模块在附加 / 解除响应内直接返回实际控制状态，保留已有产物和设置快照，避免操作后等待完整统计。旧模块回退为原命令加一次新 status；超时不会自动重发操作。刷新使用版本校验，操作前的迟到快照不能覆盖已确认的新状态。

## 构建与验证

PowerShell：

```powershell
$env:HTTP_PROXY='http://127.0.0.1:7897'
$env:HTTPS_PROXY=$env:HTTP_PROXY
$env:ALL_PROXY=$env:HTTP_PROXY
cd D:\Projects\rdc_parasite\app
D:\flutter\bin\flutter.bat analyze
D:\flutter\bin\flutter.bat test
D:\flutter\bin\flutter.bat build apk --release
adb -s HA29QMVJ install -r build/app/outputs/flutter-apk/app-release.apk
```

保留仓库现有 release keystore，以同签名覆盖安装保留数据；不要用 debug 签名覆盖 release。本机 NDK 版本和 Gradle nonProxyHosts 已在工程中配置。

原签名文件已纳入 `Axonsin/parasite` 私有仓库：`app/android/keystore/rdoc-release.jks` 和
`app/android/key.properties`。配置中的 `storeFile=../keystore/rdoc-release.jks` 相对 Android app
目录解析，不依赖旧机器绝对路径；新机器更新 / clone 后保留两份文件即可沿用原签名。
签名证书 SHA-256 为 `4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc`。
此前 Android 的忽略规则导致这两份文件未提交，与脚本注释不符；现已为这两个确切路径增加例外，
其它签名文件继续忽略。构建脚本缺文件时直接失败，不再自动生成密钥或配置；直接 Flutter / Gradle
release 构建也不再退回 debug 签名。原密钥未重新生成，APK 包 ID 不变。

2026-10-02 修复验证：release APK 构建成功，apksigner 验证其证书 SHA-256 与上面的原指纹一致；
分别缺少密钥 / 配置的脚本测试均在调用构建工具前失败且未生成替代文件；直接 Gradle
`assembleRelease --dry-run --offline --no-configuration-cache` 在缺少配置时拒绝执行。
Git 暂存的密钥字节和原文件一致，签名配置仅按仓库规则规范为 LF，所有测试后原配置已恢复。

本轮验证见 [VALIDATION_0.5.0.md](VALIDATION_0.5.0.md)，后续工作见 [TODO.md](TODO.md)。悬浮窗按钮已通过实测，旧版本仅凭 agent 缺少 trigger 的“触摸穿透”判断已撤回。

## 捕获层来源

v0.9.0 / App 0.5.0+5 新增 `capabilities.layer_sources` 及专用 `layer scan|status|select|migrate`。来源切换需先解除附加；通用 SO 导入停用。详情见 [LAYER_SOURCES.md](LAYER_SOURCES.md)。
