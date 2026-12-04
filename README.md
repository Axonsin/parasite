# RDC-Parasite

**English** · [中文](README.zh-CN.md) · [日本語](README.ja.md)

<p align="center">
  <img src="app/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="Parasite" width="128" />
  <br />
  <strong>Parasite is a KernelSU module that helps lift RenderDoc's restrictions on mobile devices.</strong>
</p>


<p align="center">
  <img src="https://img.shields.io/badge/Release-v0.15.4-blue.svg" alt="Release" />
  <img src="https://img.shields.io/badge/Android-8.0+_(API_26+)-brightgreen.svg" alt="Android" />
  <img src="https://img.shields.io/badge/Architecture-ARM64--v8a-orange.svg" alt="Architecture" />
  <img src="https://img.shields.io/badge/Root-KernelSU%20%7C%20APatch%20%7C%20Magisk-red.svg" alt="Root Solution" />
  <img src="https://img.shields.io/badge/RenderDoc-Protocol_9_(v1.44~v1.46+)-blueviolet.svg" alt="RenderDoc Protocol" />
  <img src="https://img.shields.io/badge/License-AGPL--3.0-blue.svg" alt="License" />
</p>

---

# Introduction

**Parasite** combines a **KernelSU module** with an optional **Flutter host app**. By communicating between the modules and using `su` privileges to prepare the device environment, it deploys `renderdoc.so` on a compatible physical device and captures frames from a chosen app package without connecting to a PC.

It is especially well suited to debugging stripped, non-instrumented release builds, making it easier to reproduce rendering issues reported against a released package for comparison.

Frame capture uses a modified build of RenderDoc v1.46 by default.

---

## Features

- A simpler standalone client: an intuitive app picker, expandable status details, capture timeline management, fine-grained compatibility settings, and system-level diagnostics.
- Dedicated adaptations for some Unity games whose Vulkan initialization cannot find a pointer, plus special RenderDoc adaptations and fallbacks for certain apps.
- Install repair for Play Store apps: handles the incremental-fs folders of Play's streaming install and PairIP-validated apps; after confirmation the app is fully reinstalled and its install source restored, resolving capture failures caused by a non-writable lib directory.
- The bundled build makes targeted changes to renderdoc.so, including adding an inline hook in place of the PLT/GOT hook, and support for global-property debugging.

---

# Requirements

The device I tested on is a Legion Y700 (3rd generation).

|  | Requirement |
| :--- | :--- |
| **Recommended device architecture** | `AArch64 (ARM64-v8a)` |
| **Android version (as tested)** | Android 15 |
| **Root environment** | KernelSU / SukiSU-Ultra |
| **Required support** | The device must support at least the `resetprop` and `su` tools. This is built into KernelSU natively and may (perhaps) also work on newer Magisk versions |
| **PC replay environment** | Official RenderDoc v1.46+ is recommended |

### Recommended companion modules:

- [SUSFS-FOR—KERNELSU](https://github.com/sidex15/susfs4ksu-module): a system module that further disguises the environment. It may cancel out the variable changes introduced by resetprop, and it can also be used to work around root detection in several games.

---

## Advanced

### 1. Command-line interface (CLI)
You can configure the target, arm it, capture frames, and query or export captures from a root ADB shell or the device terminal without opening Flutter. See the [CLI reference](docs/reference/CLI.md) for the full command set.
```sh
SH=/data/adb/modules/parasite/bin/rdoc.sh

# Show the current status and overview
su -c "sh $SH overview"

# Register and select the target (an existing target works too), then arm and launch
su -c "sh $SH target use com.example.game"
su -c "sh $SH arm"
su -c "sh $SH launch"

# Live target probing and capture (1 frame)
su -c "sh $SH trigger 1 auto"

# Sync, query, and export captures; IDs come from capture list
su -c "sh $SH capture sync"
su -c "sh $SH capture list"
su -c "sh $SH capture export CAPTURE_ID"
su -c "sh $SH capture export-status JOB_ID"

# Disarm
su -c "sh $SH disarm"
```

Shared exports live in `/sdcard/Download/RDCParasite`; use the job ID returned by `capture export` to query or cancel a task.



# Version history

**v1.0.0**: After weeks of KSU stability testing, the module has been released.

---

# Other

## Language

The Parasite app is available in English, 中文, and 日本語. Open **Settings → Language** in the app to choose English / 中文 / 日本語 / Follow system; the default is English. This documentation is available in English (default), Chinese, and Japanese.

## Future plans

Add stable Magisk support. (Magisk still works for now, but it has not gone through more stability testing yet.)

## Original artwork

The icon was created by AI; the original artwork is by @Laoyb.

## Legal Disclaimer

```
This project is intended for educational and personal use only. It is not intended for any commercial purposes or distribution.
```

This statement only describes the project's purpose and adds no restriction on the rights granted by the [AGPL-3.0](LICENSE) below.

## License

- **Parasite itself** (including the KernelSU module, the app, and the repository source) is released under the [GNU Affero General Public License v3.0 (AGPL-3.0)](https://www.gnu.org/licenses/agpl-3.0.html); the full license text is in [LICENSE](LICENSE) at the repository root.
- **Upstream components and the bundled RenderDoc** are licensed under **MIT**. This project's capture layer is based on [RenderDoc](https://github.com/baldurk/renderdoc) with custom extensions, following the upstream MIT license; the original license notice and third-party acknowledgements are in [app/assets/renderdoc-license.txt](app/assets/renderdoc-license.txt).
