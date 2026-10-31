# Parasite Android ARM64 原生产物：WSL2 / x86_64 Linux

> 规范文档见 [docs/guides/BUILD.md](../../docs/guides/BUILD.md)；本文件是实现细节。当前流程只构建捕获层，不构建 `module/src` 下的原生工具。

本目录用于 x86_64 Linux 主机（WSL2 即可）。`scripts/lima/` 面向 Apple Silicon：它用 Apple VZ 起 ARM64 Ubuntu 虚拟机，再把 Ubuntu 20.04 `linux/amd64` 容器跑在 Rosetta 上，因为 Linux x86_64 的 NDK 在 ARM 主机上不能直接执行。x86_64 主机上同一个 NDK 可以原生运行，所以这里只需要一个普通的 Linux 用户环境。

两条路径共用 `scripts/lima/downloads.sha256` 里的版本与校验值，产物一致（同一 NDK r16b、CMake 3.25.3、LLVM 4.0.1、API 23）。

## 前提

- WSL2 或任意 x86_64 Linux，具备 `curl`、`unzip`、`xz`、`python3`、`build-essential`、`zlib1g-dev`
- JDK 8（`sdkmanager` 与 RenderDoc 的 Android 配置都要用到）。Debian/Ubuntu 上装 `openjdk-8-jdk-headless`
- 磁盘约 12 GB（下载约 1 GB，LLVM/构建中间产物另占约 10 GB）
- 网络需要能访问 dl.google.com 与 GitHub；受限环境用 `PROXY` 指定本地代理

## 首次建立

```sh
# 可选：本机代理
export PROXY=http://127.0.0.1:7897

bash scripts/wsl/bootstrap.sh
```

下载 NDK r16b、CMake 3.25.3、LLVM 4.0.1 源码与 sdk-tools，按 `downloads.sha256` 校验并解压到 `/work`；再用 `sdkmanager` 安装 `build-tools;26.0.1` 与 `platforms;android-23`（RenderDoc 的配置阶段即使只构建层也要求它们存在）。

## 构建

```sh
RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh all
```

`RDOC_SRC` 指向 renderdic 源码检出。建议放在 Linux 文件系统上（`/src/...`）；直接从 `/mnt/d/...` 构建能跑，但 9p 文件系统会明显拖慢编译。

分阶段执行，失败时不必重跑耗时的前置阶段：

| 阶段 | 内容 | 大致耗时（12 核） |
| :--- | :--- | :--- |
| `tblgen` | 宿主 `llvm-tblgen` | 2–5 分钟 |
| `llvm` | ARM64 LLVM 静态库（interceptor-lib 需要） | 20–40 分钟 |
| `layer` | 捕获层本体 | 10–20 分钟（增量重编单个 TU 约 2 分钟） |

只改了层源码时：

```sh
RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh layer
```

## 打包

```sh
RDOC_SRC=/src/renderdic bash scripts/wsl/package.sh --install
bash scripts/build_module_zip.sh
```

`package.sh` 产出 `$EXPORT/artifacts/` 下的完整与 strip 两个 SO，并生成 `$EXPORT/BUILD_INFO.json`；`--install` 会把 strip 后的层写进 `tools/libVkLayer_GLES_RenderDoc_patched.so`、记录写进 `tools/BUILD_INFO.json`，随后用仓库原有的打包脚本生成模块 zip。

**注意**：`package.sh` 只处理层 SO 和 BUILD_INFO，不构建也不导出 `rdoc-trigger` / `rdoc-capture` / `rdoc-control` / `rdoc-layer`。改了原生工具源码时，按 [BUILD.md](../../docs/guides/BUILD.md) 第 7 节单独构建并复制到 `module/bin/`。

strip 使用 NDK 自带的 `aarch64-linux-android-strip --strip-unneeded`：只去调试节，所有已分配节与 Build ID 保持不变，`stage_build_info.py` 会用 `BUILD_INFO.json` 里的 sha256 校验这一步的结果。

## 环境差异的处理

Lima 流程把宿主编译器固定在 Ubuntu 20.04 容器里；本流程用现代发行版（实测 Ubuntu 26.04 / GCC 15），因此 `host-fixes.sh` 会在配置前做三处只针对构建输入的修正，均不改动出货代码：

1. LLVM 4.0.1 的 CMake 只找无后缀的 `python`，现代发行版没有 → 建立 `python3` 软链
2. `llvm/ADT/STLExtras.h` 使用 `intptr_t` 但没有包含 `<cstdint>`，GCC 15 不再传递包含 → 补上该 `#include`
3. LLVM 的交叉编译流程会另建一个 NATIVE 子工程且不继承我们的 CMake 变量 → 上面的软链让子工程也能找到解释器

另外两处来自项目既有约定：

- CMake ≥ 4 拒绝 `cmake_minimum_required` 低于 3.5 的项目，脚本自动追加 `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`
- interceptor-lib 的 README 要求排除过时的 LLVM Hello 示例插件（否则链接静态库时未定义引用），由 `host-fixes.sh` 注释掉对应的 `add_subdirectory`

## 与层源码的关系

`patches/layer-selfhook-fix.patch` 是 renderdic 中「识别改名部署的自身镜像」修复的完整 diff（对应 renderdic 提交 `6ff05d6b2`），放在这里是为了让 `BUILD_INFO.json` 里记录的补丁 sha256 有据可查。构建直接使用 `RDOC_SRC` 检出的代码，不自动应用该补丁——如果检出里还没有这项修复，先 `git apply` 它。

## 产物去向

| 文件 | 用途 |
| :--- | :--- |
| `$EXPORT/artifacts/libVkLayer_GLES_RenderDoc.so` | 带调试符号的完整 SO，排查问题用 |
| `$EXPORT/artifacts/libVkLayer_GLES_RenderDoc.stripped.so` | 实际部署的层 |
| `$EXPORT/BUILD_INFO.json` | 溯源记录，模块 `about` 会在 App 里展示 |
| `$EXPORT/logs/` | 配置与构建日志 |
