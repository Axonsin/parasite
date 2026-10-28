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

**Parasite** 结合 **KernelSU 模块** 与 **Flutter 宿主 App**，通过在模块间通信以及使用su权限准备设备环境，调配renderdoc.so，并能在不连接电脑端的情况下完成截帧。

尤其适合release的裁剪后无插桩包体执行debug操作，便于复现发布包反馈的渲染问题做对比。

---

## 一些亮点特性

- 更简便的独立客户端：提供直观的应用选择器、状态明细展开、捕获时间线管理、细粒度兼容性配置与系统级诊断。
- 针对Unity的vulkan初始化做了专门的适配。以及对于部分应用的特殊的renderdoc适配和兜底。
- 针对Play商店应用的安装修复：可以识别 Play 流式安装incremental-fs的文件夹与 PairIP的校验应用，确认后全量重装并恢复安装来源，进而解除 lib 目录不可写导致的附加失败。
- 内置版本专门针对renderdoc.so做了部分的更改。包括添加inlinehook，代替PLT/GOT Hook，以及面向全局属性调试的支持。

---

## 

##  环境要求

测试的设备是拯救者Y700第三代。

|  | 要求说明 |
| :--- | :--- |
| **建议的设备架构** | `AArch64 (ARM64-v8a)` |
| **Android 版本** | Android 15 |
| **Root 运行环境** | KernelSU/ SukiSU-Ultra |
| **必要系统支持** | 设备需至少具备 `resetprop` 工具支持。这个功能在ksu原生自带，在较新的Magisk上也可以使用/ |
| **PC 回放环境** | RenderDoc 官方 v1.46+ |

建议配合使用的模块：

- SUSFS-FOR—KERNELSU：这是一个进一步伪装环境的系统模块。也许可以抵消掉resetprop带来的变量更改的问题。

---

## 进阶

### 1. 命令行交互 (CLI)
除了使用app回放，还可以通过 ADB Shell 或终端执行 `rdoc.sh` 可完全脱离 GUI 执行所有操作。
```sh
# 查看当前状态与概览
sh /data/adb/modules/parasite/bin/rdoc.sh overview

# 目标管理与附加
sh /data/adb/modules/parasite/bin/rdoc.sh select-target com.example.game
sh /data/adb/modules/parasite/bin/rdoc.sh arm
sh /data/adb/modules/parasite/bin/rdoc.sh launch

# 实时目标探测与截帧 (1 帧)
sh /data/adb/modules/parasite/bin/rdoc.sh trigger 1 auto

# 解除附加
sh /data/adb/modules/parasite/bin/rdoc.sh disarm
```



---

## 许可

- 本项目核心代码基于 [MIT License](LICENSE) 开源。
- 捕获层组件基于 [RenderDoc](https://github.com/baldurk/renderdoc)（GPL v3 / MIT 商业豁免许可）进行定制扩展，详细许可声明见 [renderdoc-license.txt](app/assets/renderdoc-license.txt)。
