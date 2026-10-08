# Parasite

Parasite 的全称为 RDC Parasite，是通过 KernelSU 模块配合 Android App，在手机上部署 RenderDoc 捕获层、截帧、查看缩略图和导出 RDC 的工具。

界面和安装后的应用名使用 **Parasite**，APK 文件名为 `parasite.apk`；模块 WebUI 标题不附加 emoji。

- [App 使用与构建](docs/APP.md)
- [模块接口与原生工具](docs/MODULE.md)
- [实时连接、进程选择与窗口轮换（v0.8.0）](docs/LIVE_TARGET_CONTROL.md)
- [P0–P4 验证报告](docs/VALIDATION_0.5.0.md)
- [交接与后续事项](docs/TODO.md)

安装升级保留配置和 App 数据；特权操作通过 root agent。现有 Android 包 ID 和已导出文件目录用于兼容已有安装，名称调整不影响捕获功能。

捕获层来源支持 bundled／extended，参见 [来源切换与能力矩阵](docs/LAYER_SOURCES.md)。
