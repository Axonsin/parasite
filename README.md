# RDC-Parasite

<p align="center">
  <strong>Parasite是一个帮助解除移动端RenderDoc限制的KernelSU模块。</strong>
</p>


<p align="center">
  <img src="https://img.shields.io/badge/Release-v0.10.0-blue.svg" alt="Release" />
  <img src="https://img.shields.io/badge/Android-8.0+_(API_26+)-brightgreen.svg" alt="Android" />
  <img src="https://img.shields.io/badge/Architecture-ARM64--v8a-orange.svg" alt="Architecture" />
  <img src="https://img.shields.io/badge/Root-KernelSU%20%7C%20APatch%20%7C%20Magisk-red.svg" alt="Root Solution" />
  <img src="https://img.shields.io/badge/RenderDoc-Protocol_9_(v1.44~v1.46+)-blueviolet.svg" alt="RenderDoc Protocol" />
  <img src="https://img.shields.io/badge/License-MIT-lightgrey.svg" alt="License" />
</p>

---

## 项目简介

**Parasite**结合 **KernelSU 模块** 与 **Android Flutter 宿主 App**，通过在模块间通信以及使用su权限调配renderdoc.so，热部署至目标应用 native library ，并能在不连接电脑端的情况下完成截帧。

尤其适合release的裁剪后无插桩包体执行debug操作，便于复现发布包反馈的渲染问题做对比。

---

## 核心特性

- 双端控制体系
  - **Flutter 主客户端**：提供直观的应用选择器、状态明细展开、捕获时间线管理、细粒度兼容性配置与系统级诊断。
- **实时目标控制**
  - C/C++ 实现 RenderDoc Target Control **协议 9** 抽象 Unix Socket 握手。
  - 自动发现目标进程与子进程监听端口，支持会话租约管理、多窗口设备配对轮换与占用安全接管
-  **捕获层多源管理**
  - **Extended（外部官方层）**：扫描并验证系统已安装的 `RenderDocCmd` APK / 原生库，支持一键无缝热切换
-  **增量安装修复**
  - 自动识别 Play 流式安装（incremental-fs）与 PairIP 校验应用，确认后一键全量重装并恢复安装来源，解除 lib 目录不可写导致的武装失败
-  **全生命周期产物管理**
  - 设备端本地解析与生成 RDC 帧捕获的 JPEG 缩略图，直观预览截帧效果。

---



##  环境要求

| 维度 | 要求说明 |
| :--- | :--- |
| **设备架构** | `AArch64 (ARM64-v8a)` |
| **Android 版本** | Android 15 |
| **Root 运行环境** | KernelSU/ SukiSU-Ultra |
| **必要系统支持** | 设备需具备 `resetprop` 工具支持（用于只读属性修改） |
| **PC 回放环境** | RenderDoc 官方 v1.46+ |

---

## ⚙进阶配置与核心机制

### 1. 命令行交互 (CLI)
通过 ADB Shell 或终端执行 `rdoc.sh` 可完全脱离 GUI 执行所有操作：
```sh
# 查看当前状态与概览
sh /data/adb/modules/parasite/bin/rdoc.sh overview

# 目标管理与武装
sh /data/adb/modules/parasite/bin/rdoc.sh select-target com.example.game
sh /data/adb/modules/parasite/bin/rdoc.sh arm
sh /data/adb/modules/parasite/bin/rdoc.sh launch

# 实时目标探测与截帧 (1 帧)
sh /data/adb/modules/parasite/bin/rdoc.sh trigger 1 auto

# 解除武装
sh /data/adb/modules/parasite/bin/rdoc.sh disarm
```

---

## 详细设计文档

- [Flutter App 设计与生命周期规范](docs/APP.md)
- [模块架构、原生工具与特权接口](docs/MODULE.md)
- [API 4 文件规范与协议定义](docs/API_4.md)
- [实时连接、多进程选择与窗口轮换机制](docs/LIVE_TARGET_CONTROL.md)
- [v0.10.0 实时请求、后台收集、日志与构建环境](docs/REALTIME_CONTROL.md)
- [v0.10.0 实机时序、交互与产物保全验收](docs/VALIDATION_0.10.0.md)
- [捕获层多源管理与能力矩阵](docs/LAYER_SOURCES.md)
- [增量安装修复：协议、阶段机与回滚边界](docs/REPAIR_INSTALL.md)
- [v0.12.0 日志迁移至 App 可见目录](docs/REALTIME_CONTROL.md)
- [OpenGL ES 层加载修复机制与实测记录](docs/GLES_LAYERS_FIX_2026-10-04.md)
- [实机验证报告与基线数据](docs/VALIDATION_0.5.0.md)

---

## 许可

- 本项目核心代码基于 [MIT License](LICENSE) 开源。
- 捕获层组件基于 [RenderDoc](https://github.com/baldurk/renderdoc)（GPL v3 / MIT 商业豁免许可）进行定制扩展，详细许可声明见 [renderdoc-license.txt](app/assets/renderdoc-license.txt)。
