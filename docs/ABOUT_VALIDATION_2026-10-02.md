# 关于栏目验证（2026-10-02）

已完成底部第五个“关于”页面、设置页信息迁移、Android 信息采集、只读模块接口、按 SHA-256 核验的 SO 构建来源、诊断摘要/完整诊断包及离线许可。App 仍为 0.2.0+2，模块仍为 v0.5.0 / API 3。

## 检查结果

- Flutter analyze：无问题；Flutter test：28/28 通过，其中关于信息与 UI 测试 15 项。
- 新模块/打包测试：5/5 通过；既有 agent 协议测试：4/4 通过；既有 WebUI 控制测试：3/3 通过；shell 语法与 Git diff 检查通过。
- release 与 debug APK 均构建成功。release 签名沿用原证书，SHA-256 为 `4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc`，未更换密钥。
- 实际 Lima 增量构建、ELF 检查、构建记录生成和 ZIP 打包成功。完整 SO、stripped SO 及两个辅助工具的哈希与本次工作前的构建产物一致，没有修改捕获行为源码。
- 已核验 APK 包含实际构建来源与离线许可；模块 ZIP 包含 about 命令、诊断摘要参数，以及与所选 stripped SO 哈希匹配的记录。
- 测试覆盖旧模块、代理失败、本机查询失败、记录缺失/损坏/错误哈希、分发重命名、完整/精简版本选择、投送不一致、刷新去重、替换 SO 后记录失效及丢弃迟到快照。
- UI 测试覆盖第五项懒加载、320×640 小屏、1.8 倍字号、深色模式、复制摘要、完整诊断导出结果及离线许可。摘要不包含 token、序列号、IMEI 或产物列表。

## Android 15 模拟器

原安装为 debug APK，使用同签名覆盖安装保留数据；旧 APK 备份在 `local/about-validation/original-emulator.apk`。已检查第五个导航项、App 已安装版本/构建号、实际图标及 SDK 来源显示；无代理时基本信息先显示，随后模块失败单独回显。没有请求新权限。

隔离测试模块放在 `/data/local/tmp/parasite-about-check`，未安装到 `/data/adb/modules`、未启动 agent、未武装或截帧。直接运行 about 后返回 Android 内核、Enforcing SELinux、SurfaceFlinger GLES 报告及正确的 SO 大小和 SHA-256。原始结果保存在 `local/about-validation/android-about.json`。

界面截图：`local/about-validation/about-top.png`、`about-finished.png`、`about-diagnostics.png`。模拟器中的 debug App 可继续查看关于页面。

## Android 15 实机

后续通过 ADB 在 Lenovo TB322FC（Android 15 / SDK 35）上完成联合部署。使用原 release 签名覆盖安装 `local/parasite.apk`，保留 App 数据。先备份原 APK、模块脚本及配置，再更新 `rdoc.sh`、`rdoc-files.sh`、`rdoc-about.sh` 和 `tools/BUILD_INFO.json`，重启原代理；不替换设备原有完整符号 SO。

- 已检查横屏、竖屏、第五个导航项、模块代理连接、可展开的构建参数和设备/图形信息，页面无阻断错误。实际 App 为 0.2.0+2 / release，模块为 v0.5.0 / API 3。
- 设备完整 SO 为 387131008 字节，SHA-256 为 `55893345bc3f733a4c28cc0b04f0d21923d7aa8903c7d6d064eb23bbb46fb48b`；页面按哈希匹配 RenderDoc 1.46、RenderDic 提交、Build ID、arm64-v8a、含调试符号及对应工具链。未误用 ZIP 中精简 SO 的信息。
- 系统报告 SM8750P / QTI、Adreno 830、Vulkan 1.3.0；SELinux 为 Enforcing。RAM、存储、补丁及内核信息均已显示。
- 已操作刷新和复制摘要；通过 UI 导出 `/sdcard/Download/rdoc_diag_20261002_173455.txt`，核验包含 App 摘要、模块 about/构建记录、配置及日志。App 摘要没有 token、序列号、IMEI 或产物列表。
- 前后完整配置文件逐字节一致；目标、未武装状态、系统捕获属性、SO 哈希和原有 3 个产物均一致，代理继续运行。没有启动目标游戏、武装或触发截帧。
- 本地备份及采集证据保存在 `local/real-device-about/`；设备侧回滚备份位于 `/data/adb/parasite/backups/about-20261002/`。截图包括 `about-top.png`、`about-scroll-5.png`、`about-scroll-12.png`、`about-export.png` 和 `about-final.png`。

本轮没有重新进行游戏截帧测试。旧游戏测试记录仍独立保留，新构建记录不自动声称经过这些测试。

## 构建修复

既有 `app/** text eol=lf` 规则破坏了五个启动 PNG 的 CRLF 文件签名，造成 AAPT 编译失败。已从 Flutter SDK 恢复相同默认图标，并添加 `*.png binary`；每个文件仅恢复丢失的一个字节，像素内容与默认图标保持一致。

## 交付文件

- `local/parasite.apk`：SHA-256 `b4e7c3bbc071f463914b33d8491cfb96d12508146fbf383e68ef7fb75470c6c4`。
- `local/parasite_v0.5.0_about.zip`：SHA-256 `1938c48f0262781c5dde6b00cffe2ba32a78290c9321fc7e1f92c46789a7cc96`。
- App 构建提交 `036e18e099dc01235da7c4954ce1f325d1f6f11d`，dirty=True，UTC 构建时间 `2026-10-02T09:22:32.877016Z`。
- 模块 SO 基础 RenderDoc 版本 `1.46`，RenderDic 提交 `dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c`，dirty=False。
- stripped SO SHA-256 `357aaa7222387fa1d20449734f4fd87a5d8db5a9fc18aaaef6bd1c3950d455ce`。

获取完整 SO 来源信息需要同时更新本轮模块；旧模块仍提供基础状态，并在 App 关于页提示升级。
