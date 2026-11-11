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

## 一些特性

- 更简便的独立客户端：提供直观的应用选择器、状态明细展开、捕获时间线管理、细粒度兼容性配置与系统级诊断。
- 针对Unity的vulkan初始化做了专门的适配。以及对于部分应用的特殊的renderdoc适配和兜底。
- 针对Play商店应用的安装修复：可以识别 Play 流式安装incremental-fs的文件夹与 PairIP的校验应用，确认后全量重装并恢复安装来源，进而解除 lib 目录不可写导致的附加失败。
- 内置版本专门针对renderdoc.so做了部分的更改。包括添加inlinehook，代替PLT/GOT Hook，以及面向全局属性调试的支持。

---

##  环境要求

我自己测试的设备是拯救者Y700第三代。

|  | 要求说明 |
| :--- | :--- |
| **需要的设备架构** | `AArch64 (ARM64-v8a)` |
| **Android 版本** | Android 15 |
| **Root 运行环境** | KernelSU/ SukiSU-Ultra |
| **必要系统支持** | 设备需至少具备 `resetprop` 工具支持。这个功能在ksu原生自带，（也许）在较新的Magisk上也可以使用 |
| **PC 回放环境** | 建议 RenderDoc 官方 v1.46+ |

### 建议配合使用的模块：

- SUSFS-FOR—KERNELSU：这是一个进一步伪装环境的系统模块。也许可以抵消掉resetprop带来的变量更改的问题。

---

## 进阶

### 1. 命令行交互 (CLI)
可以不打开 Flutter，通过 root ADB Shell 或设备终端完成目标配置、附加、截帧、产物查询与导出。完整命令见 [CLI 参考](docs/reference/CLI.md)。
```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# 查看当前状态与概览
su -c "sh $SH overview"

# 登记并选择目标（已有目标也可用），然后附加、启动
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"

# 实时目标探测与截帧（1 帧）
su -c "sh $SH trigger 1 auto"

# 同步、查询并导出产物；ID 来自 capture list
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"

# 解除附加
su -c "sh $SH disarm"
```

公共导出文件位于 `/sdcard/Download/RDCParasite`，任务由 `capture export` 返回的 job ID 查询或取消。



---

## 许可

- 捕获层组件基于 [RenderDoc](https://github.com/baldurk/renderdoc)（GPL v3 / MIT 商业豁免许可）进行定制扩展，详细许可声明见 [renderdoc-license.txt](app/assets/renderdoc-license.txt)。
