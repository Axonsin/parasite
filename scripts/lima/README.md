# Parasite Android ARM64 原生产物：Lima + Rosetta

> 规范文档见 [docs/guides/BUILD.md](../../docs/guides/BUILD.md)；本文件是实现细节。当前导出链只导出 `rdoc-trigger` / `rdoc-capture`，不导出 `rdoc-control` / `rdoc-layer`。

本目录用于 Apple Silicon 主机。ARM64 Ubuntu 24.04 虚拟机使用 Apple VZ、Rosetta binfmt，运行 Ubuntu 20.04 `linux/amd64` 容器；NDK 的 Linux x86_64 编译器生成 Android ARM64 产物。

x86_64 主机（WSL2 或普通 Linux）不需要这套虚拟机：同一个 Linux NDK 可以原生运行，见 `scripts/wsl/README.md`，两者共用本目录的 `downloads.sha256`。

## 首次建立

1. 安装 Homebrew Lima，确保 macOS Rosetta 已安装。
2. 检查 `rdoc-build.yaml` 的三个主机路径；迁移机器时修改它们。创建 `local/lima-build/`。
3. 启动主机现有代理 `127.0.0.1:7897`。
4. `bash scripts/lima/host.sh image`
5. `bash scripts/lima/host.sh bootstrap`
6. `bash scripts/lima/host.sh build`

实例：8 CPU、12 GiB 内存、80 GiB 稀疏磁盘。虚拟机没有新增局域网代理监听；SSH 将 VM 的 `127.0.0.1:17897` 反向转发至 Mac 的 `127.0.0.1:7897`。BuildKit 通过本地 Unix socket 提供服务，foreign-platform 构建所需 entitlement 仅配置在此专用 VM。

源码在 `/src/renderdic`、`/src/parasite` 只读挂载。下载、LLVM 安装与构建缓存位于 VM 的 `/var/lib/rdoc-build/work`，容器内映射为 `/work`；输出写到主机 `local/lima-build/`。后续开发只需重新执行 `host.sh build`，可复用 CMake/Make 缓存。重启后该脚本会重新建立代理转发。停止虚拟机：`limactl stop rdoc-build`。

只改 RenderDic/辅助工具源码时，可执行 `bash scripts/lima/host.sh incremental`，直接复用既有 LLVM。该命令同时重新导出产物并生成构建来源记录；完整守卫测试使用 `host.sh build`。

## CLion 本机索引与 Lima 编译

运行 `bash scripts/lima/clion.sh`，从两个实际 Android CMake 构建导出编译数据库，并同步 NDK r16b、LLVM 和生成头文件。输出保存在忽略的 `local/lima-build/clion/`，无需额外下载 macOS NDK。

在 CLion 中将 `local/lima-build/clion/renderdic/compile_commands.json` **作为项目打开**，再用“更改项目根”将源码根目录设为同级 `renderdic` 仓库。Parasite 原生工具的数据库为 `local/lima-build/clion/parasite/compile_commands.json`，对应源码根为本仓库。数据库采用本机 Xcode Clang 进行代码分析，保留实际的 Android ARM64 目标、API 23、NDK 系统头、宏和 include 路径；实际编译继续使用 Lima 中的 Linux x86_64 NDK r16b。

此机器的 CLion 已配置“工具 → Lima Android”：

- **Build Android ARM64 (Lima)**：运行 `host.sh incremental`，编译捕获层及两个匹配工具，导出产物与构建来源记录；不部署到设备。
- **Refresh Android Index (Lima)**：运行 `clion.sh`。新增源文件、调整 CMake 或更新依赖后执行，并在 CLion 中重新加载编译数据库。

CLion 顶部没有本机运行配置是正常的：Android SO 需要由目标设备的应用加载。当前数据库包含 310 个 RenderDic 编译单元及另一个数据库中的 2 个 Parasite 工具编译单元。Vulkan 源文件已验证没有“文件不属于项目目标”提示和解析错误；`NULL`/`nullptr`、未使用变量等检查建议仍保留。

`kernel_driver/driver.c` 是另一个 Windows WDK 项目的源文件，包含 `ntddk.h`，不参与 Android CMake 构建；它在本 Android 配置中仍不能获得 Windows 内核类型解析。开发该驱动应在 Windows WDK 环境打开其 `.vcxproj`，不应为消除提示而给 Android 项目添加假的 Windows 宏或类型。

## 固定工具链

- Ubuntu 20.04 镜像索引固定为 `sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214`，平台 `linux/amd64`。
- Java 8、Python 2/3：Ubuntu apt 包，精确版本保存在 `toolchain-versions.txt`。
- CMake 3.25.3（核对官方 SHA-256）、LLVM 4.0.1、Linux x86_64 NDK r16b。
- Android SDK tools 3859397、Build Tools 26.0.1、Android API 23。
- 下载哈希：`DOWNLOAD_SHA256SUMS.txt`；编译日志：`logs/`。

首次执行前应核对 `/proc/sys/fs/binfmt_misc/rosetta` 的 interpreter 为 `/mnt/lima-rosetta/rosetta`，在容器中确认 `/bin/bash` ELF e_machine 为 `3e 00`，运行时 VM 进程可见 Rosetta 执行路径。

LLVM 仅在 VM 的依赖源码副本中按 interceptor-lib README 排除 Hello pass；任何后续兼容修复都必须记录，不能修改捕获行为。先编译 x86_64 llvm-tblgen，再交叉编译 AArch64 静态库及 interceptor 所需的生成头。

## 输出及验证

`artifacts/libVkLayer_GLES_RenderDoc.so` 保留全部调试符号，用于本轮真机测试；`.so.dbg` 是其完整备份。`.stripped.so` 为分发副本，Build ID 应与前两者一致。`rdoc-trigger`、`rdoc-capture` 由同一 NDK、同一 RenderDic checkout 和新 SO 构建。

**注意**：`export_artifacts.sh` 和 `package.sh` 只导出/覆盖 `rdoc-trigger` 和 `rdoc-capture`。`rdoc-control` 和 `rdoc-layer` 仍来自仓库 `module/bin/` 中已提交的二进制；改了它们的源码时，需要手工复制新二进制到 `module/bin/` 后再打包。

构建脚本运行原有 Linux 句柄守卫 CTest 和 benchmark，并生成 ARM64 lifecycle、benchmark、integration，供真机验证。`ARTIFACT_SHA256SUMS.txt`、`elf-details.txt`、`layer-exports.txt` 保存产物检查证据。

本脚本只负责构建，不自动替换设备文件或提交 Git。部署必须先备份并记录设备状态，再按测试报告中的受控步骤进行。完整验收必须包括新 RDC 的设备端完整回放和 PNG，不能以编译成功或 OpenFile 成功代替。

两款游戏验收后，执行 `bash scripts/lima/host.sh package`，通过仓库现有打包脚本在 VM 临时副本中生成带时间戳的模块 ZIP，采用 stripped SO 和本轮匹配工具；SHA-256 与路径写入导出目录。打包不安装模块、不重启设备。

本次构建来源、真机完整回放和状态恢复证据见 [2026-10-02 验收报告](../../docs/guides/LIMA_BUILD_2026-10-02.md)；当前交付文件哈希以 `tools/BUILD_INFO.json` 为准，`tools/SHA256SUMS.lima.txt` 是 v0.5.0 历史清单。

## 自动构建来源记录

`build` 与 `incremental` 都在编译前保存输入快照，完成后通过 `export_artifacts.sh` 导出 SO / 工具、验证 ELF 并生成 `local/lima-build/BUILD_INFO.json`。记录包含实际源码版本与提交、dirty 标记、工具链、CMake 参数、各产物 SHA-256、Build ID 与调试节状态；如果编译期间源码改变，拒绝生成误导性记录。增量构建会更新 `BUILD_VERSION_HASH`，避免新提交沿用旧标识。

`package` 使用同一导出目录内的记录，并验证 stripped SO 的实际哈希后写入模块 ZIP 的 `tools/BUILD_INFO.json`。App 在“关于”页再次校验设备上的 SO。旧有人工测试报告仍独立保留；新构建记录不会自动声称通过旧版游戏测试。
