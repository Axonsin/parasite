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

实体手机当前未连接，因此未执行实体机上的 App / 模块联合升级或真机验收；本轮没有重新进行游戏截帧测试。旧游戏测试记录仍独立保留，新构建记录不自动声称经过这些测试。

## 构建修复

既有 `app/** text eol=lf` 规则破坏了五个启动 PNG 的 CRLF 文件签名，造成 AAPT 编译失败。已从 Flutter SDK 恢复相同默认图标，并添加 `*.png binary`；每个文件仅恢复丢失的一个字节，像素内容与默认图标保持一致。

## 交付文件

- `local/parasite.apk`：SHA-256 `b4e7c3bbc071f463914b33d8491cfb96d12508146fbf383e68ef7fb75470c6c4`。
- `local/parasite_v0.5.0_about.zip`：SHA-256 `1938c48f0262781c5dde6b00cffe2ba32a78290c9321fc7e1f92c46789a7cc96`。
- App 构建提交 `036e18e099dc01235da7c4954ce1f325d1f6f11d`，dirty=True，UTC 构建时间 `2026-10-02T09:22:32.877016Z`。
- 模块 SO 基础 RenderDoc 版本 `1.46`，RenderDic 提交 `dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c`，dirty=False。
- stripped SO SHA-256 `357aaa7222387fa1d20449734f4fd87a5d8db5a9fc18aaaef6bd1c3950d455ce`。

获取完整 SO 来源信息需要同时更新本轮模块；旧模块仍提供基础状态，并在 App 关于页提示升级。
