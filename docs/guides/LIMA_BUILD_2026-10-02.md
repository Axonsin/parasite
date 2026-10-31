# Lima + Rosetta 构建和真机验收（2026-10-02）

> 2026-10-02 历史环境快照。当前构建入口见 [BUILD.md](BUILD.md)；本文的版本、哈希和设备状态只代表当时，不要当作当前值。

状态：全部验收通过。设备保留新版完整符号 SO 和匹配工具；已恢复原来的终末地目标配置、未附加状态与运行中的 agent，两款游戏已停止。

## 可重复编译环境

主机为 Apple Silicon M5，Homebrew Lima 2.2.0。`rdoc-build` 使用 ARM64 Ubuntu 24.04、Apple VZ、8 CPU、12 GiB 内存、80 GiB 稀疏磁盘；Rosetta binfmt 执行 Ubuntu 20.04 `linux/amd64` 容器中的 Linux x86_64 NDK。产物 ABI 为 Android `arm64-v8a`。

源码通过 virtiofs 只读挂载；缓存保存在 VM `/var/lib/rdoc-build/work`，对应容器 `/work`。主机输出在 `local/lima-build/`。Mac 代理 `127.0.0.1:7897` 通过 SSH 反向转发至 VM `127.0.0.1:17897`，没有新增 LAN 代理入口。

Ubuntu 镜像索引固定 `sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214`；本次工具链镜像 manifest 为 `sha256:d8b47c57c3d981ef9b976a3b7596b5d1ffb86cc2ca6e7bb1e805ae3c5acdd304`。Java 8u452、Python 2.7.18 / 3.8.10、CMake 3.25.3、Linux x86_64 NDK r16b（16.1.4479499）、SDK Build Tools 26.0.1、API 23。

LLVM 静态依赖是 4.0.1；NDK 自带编译器是 Android Clang 5.0.300080，两者用途不同。先构建并运行 x86_64 llvm-tblgen，再构建 ARM64 LLVM 静态库及 interceptor 所需生成头。唯一依赖修复是按 interceptor README 排除 LLVM Hello pass，修改限于 VM 内依赖副本，补丁保存在 `local/lima-build/llvm-hello.patch`。

RenderDic 基于 `dba8fba01dd148b6f1386b750a1f9c1f8f3c0e8c`，Parasite 基于 `036e18e099dc01235da7c4954ce1f325d1f6f11d`。构建参数：`BUILD_ANDROID=On`、`ANDROID_ABI=arm64-v8a`、`ANDROID_PLATFORM=android-23`、`ANDROID_STL=c++_static`、`USE_INTERCEPTOR_LIB=On`、`CMAKE_BUILD_TYPE=RelWithDebInfo`、`STRIP_ANDROID_LIBRARY=Off`。工具与 SO 由同一 checkout/NDK 构建。捕获行为源码没有修改。

## 构建检查

- VM Rosetta interpreter、x86_64 ELF、运行中的 Rosetta 编译器进程均已记录。
- SO 和工具 ELF 为 AArch64；层入口、动态依赖、Build ID、DWARF 检查通过。
- 分发 SO 去掉调试节后，所有 allocated/runtime 节与完整 SO 相同，Build ID 相同。
- Linux 句柄守卫 CTest 1/1 通过；生命周期与百万次 benchmark 通过。
- 真机生命周期、benchmark、实际 SO integration 通过，包括 stale/type/owner/batch/pool/reset/teardown、capture end/discard 和 BDA。
- 设备不支持 validation_cache 扩展，相关用例跳过；其他受测扩展支持。
- VM 停止并重启后增量构建通过，SO、rdoc-trigger、rdoc-capture 哈希不变。
- rdoc-trigger 重建后与旧版哈希相同，是源码/工具链下的确定性结果；rdoc-capture 与新 SO 已匹配。

## 设备与测试

设备 `HA29QMVJ`，Lenovo TB322FC，Android 15，ARM64/Adreno 830，root；模块 v0.5.0。部署前旧 SO、工具、配置、权限/SELinux 标签备份并校验。先暂停 agent，上传校验后替换模块文件，再通过模块 arm 投送到停止的目标进程，期间没有重启设备。

两款游戏均使用既有登录态进入实际场景，单次捕获 1 帧。异环自有资源更新要求重启，随后正常进入已登录角色。没有重新安装 Parasite App。

| 游戏 | 新 RDC 字节数 | 绘制数 | 首/中/末事件 | 纹理读回字节数 | PNG |
|---|---:|---:|---|---:|---|
| 终末地 | 496549987 | 462 | 176 / 1293 / 2340 | 9231360 | 1202×1920 RGBA |
| 异环 | 603858765 | 754 | 732 / 2561 / 4594 | 7430400 | 1080×1720 RGBA |

每份 RDC 都与测试前路径清单比对，写入大小/mtime 连续三次稳定后执行 thumbnail 和完整 verify；verify 枚举绘制、执行上述三个事件、读回颜色纹理并保存 PNG。RDC、JPEG、PNG 拉回后与设备 SHA-256 一致，PNG 已目视确认角色、场景与 HUD。图像保持原始交换链方向，电脑显示时旋转 90°。

终末地 RDC SHA-256：`425b63c4ece874da11dc20c48a46777b418f96821163e00194a8309a3b752066`。

异环 RDC SHA-256：`a4495656adb7ca32e8c82669d6fd903b3e1e71f46e17218c6cb703506ef3a7b6`。

5 分钟场景观察只能说明本次场景和时长内的稳定性，不代表长时间或所有场景测试。

## 本机证据与使用

构建脚本和说明：[scripts/lima/README.md](../../scripts/lima/README.md)。本机编译日志、工具链完整包版本、下载校验值、镜像摘要、ELF 检查、原生测试及增量重启日志均在 `local/lima-build/`；设备测试在 `local/lima-build/verification-20261002/`，游戏各有 RDC、thumbnail/verify 日志、PNG、稳定性采样和 crash/tombstone 清单。

旧版设备备份：`/data/adb/parasite/backups/lima-20261002`；Mac 备份：`local/lima-build/verification-20261002/backup/` 与 `backup.tar`。

回滚时先通过模块 disarm 停止游戏并移除投送层，再停止 agent，将备份的 SO、rdoc-trigger、rdoc-capture、config.sh、module.prop 放回原路径，恢复 root:root、SO/config/prop 644、工具 755 和 `u:object_r:adb_data_file:s0`，最后启动 agent。不要在游戏进程仍运行时覆盖投送层。

后续源码开发：`bash scripts/lima/host.sh incremental` 使用现有缓存；需要重新导出、检查与生成符号时执行 `bash scripts/lima/host.sh build`。模块打包用 `bash scripts/lima/host.sh package`，调用仓库原有打包脚本，ZIP 使用 stripped SO，真机保留完整符号 SO。停止 VM 用 `limactl stop rdoc-build`。

## 稳定性与最终交付

- 终末地：观察 300.18 秒，PID 19417 保持不变；崩溃缓冲为空，tombstone 路径/大小/mtime 未变。RSS 3358316–3865028 KiB，PSS 3133700–3618437 KiB。
- 异环：观察 300.17 秒，PID 26252 保持不变；崩溃缓冲为空，tombstone 路径/大小/mtime 未变。RSS 3785660–4559908 KiB，PSS 3611565–4385603 KiB。

最终 agent PID 28937。config.sh 与 module.prop 恢复至备份 SHA-256；保留全部 25 份原有 RDC（路径、大小、mtime 不变）、本次守卫用例和两个游戏的新 RDC。设备层仍是完整符号版，哈希 `55893345bc3f733a4c28cc0b04f0d21923d7aa8903c7d6d064eb23bbb46fb48b`。

仓库交付更新 `tools/libVkLayer_GLES_RenderDoc_patched.so`、`module/bin/rdoc-capture` 及同轮重建的 rdoc-trigger（哈希未变）；`tools/BUILD_INFO.json` 记录来源、Build ID 和版本，`tools/SHA256SUMS.lima.txt` 是仓库根目录下可用的校验清单。完整符号保存在 `local/lima-build/artifacts/`，该目录不进入 Git。原有 Flutter 预览改动保持；没有提交或推送 Git。

模块 ZIP：`local/lima-build/parasite_v0.5.0_lima_20261001-193544.zip`（时间戳为 VM UTC），9470203 字节，SHA-256 `70e680e103ba65de0a85cde2112797844f2c09051b0de82756447b665a5cffc1`。ZIP 结构/CRC 校验通过，内含 SO 与两个工具逐字节哈希匹配仓库交付文件，不含 src。没有重新刷入 ZIP 或重启设备。

JSON 报告：`local/lima-build/verification-20261002/TEST_REPORT.json`。完整交付与测试文件哈希：`local/lima-build/DELIVERY_SHA256SUMS.txt`。
