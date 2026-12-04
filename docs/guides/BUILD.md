# Parasite 构建指南

本文覆盖从源码到可安装产物的完整链路：App、模块 ZIP、捕获层 SO 和四个原生工具。日常开发只需看「快速路径」；改了 `module/src` 或捕获层源码时，继续看后面的分节。

> 版本、哈希和工具链以源码为准。本文中的版本号只是写作时的快照，不要当成契约。

## 1. 事实源与版本读取

| 事实 | 来源 |
| :--- | :--- |
| 模块版本 / versionCode | `module/module.prop` 的 `version` / `versionCode` |
| App 版本 / 构建号 | `app/pubspec.yaml` 的 `version: x.y.z+n` |
| 模块 API | `module/bin/rdoc.sh` 的 `API_VERSION` |
| RenderDoc 协议 | `module/src/rdoc_trigger.c`（当前为协议 9） |
| 层构建来源 | `tools/BUILD_INFO.json` |
| 发布规格（供脚本读取） | `scripts/release_spec.py` |

快速查看当前值：

```sh
grep -E '^(version|versionCode)=' module/module.prop
grep -m1 '^version:' app/pubspec.yaml
grep -m1 '^API_VERSION=' module/bin/rdoc.sh
```

发布时必须同时核对四套独立版本：模块、App、API、RenderDoc 协议。它们不会自动同步。

## 2. 快速路径

### 2.1 环境

| 构建对象 | 必需环境 |
| :--- | :--- |
| App | Git Bash、Flutter SDK、Android SDK、NDK `30.0.16248370`、JDK 17+ |
| 模块 ZIP | Bash、Python 3.6+、`zip`（没有时回退 Python `zipfile`） |
| 捕获层 | WSL2 / x86_64 Linux，或 Apple Silicon + Lima；NDK r16b、LLVM 4.0.1、CMake 3.25.3 |
| 原生工具 | 与捕获层相同的 NDK，或按第 7 节单独指定 |

### 2.2 两条命令

```sh
# App → local/parasite.apk
bash scripts/build_app.sh

# 模块 ZIP → local/parasite_<module version>.zip
bash scripts/build_module_zip.sh
```

### 2.3 必须知道的前提

- `scripts/build_module_zip.sh` **只打包，不编译**。它复制 `module/bin/` 和 `tools/` 里已经存在的二进制。
- 改了 `module/src/*.c`、`module/src/*.cpp`，必须先按第 7 节重建原生工具。
- 改了捕获层源码，必须先按第 6 节重建 SO，再打包。
- 打包前确认四个工具和层 SO 来自同一轮构建；`rdoc-capture` 动态链接层 SO，混装会在运行时加载不匹配的库。

## 3. 工具链矩阵

### 3.1 App

| 项 | 当前值 / 规则 | 位置 |
| :--- | :--- | :--- |
| Flutter / Dart | 以 `flutter --version` 为准；Dart 约束 `^3.13.4` | `app/pubspec.yaml` |
| Java / JVM target | 17 | `app/android/app/build.gradle.kts` |
| Gradle | 9.3.1 | `app/android/gradle/wrapper/gradle-wrapper.properties` |
| AGP / Kotlin | 9.1.0 / 2.4.0 | `app/android/settings.gradle.kts` |
| compileSdk / targetSdk | 跟随 Flutter 默认值（当前 36） | `app/android/app/build.gradle.kts` |
| minSdk | 26 | 同上 |
| NDK | `30.0.16248370`（固定） | 同上 |
| applicationId | `com.rdcparasite.console` | 同上 |

NDK 是固定值：Flutter 默认的 NDK 版本在本机不存在时，AGP 会尝试通过 `sdkmanager` 自动安装并失败。App 没有 native 代码，但构建仍要求这个目录存在。

### 3.2 捕获层与原生工具

| 对象 | 工具链 |
| :--- | :--- |
| 捕获层 SO | NDK r16b（`16.1.4479499`）、LLVM 4.0.1、CMake 3.25.3、`android-23`、`arm64-v8a`、`c++_static` |
| `rdoc-layer` / `rdoc-trigger` | NDK r16b、`android-23` |
| `rdoc-capture` | 必须与层 SO 同轮构建，链接同一个 `libVkLayer_GLES_RenderDoc.so` |
| `rdoc-control` | TODO 记录用 NDK 30 / `android-26` 静态重建；实际 ELF note 可能是 API 37，重建后必须核验 |

`rdoc-control` 是当前唯一存在工具链记录不一致的二进制。重建它时显式指定 `ANDROID_PLATFORM`，然后用 `llvm-readelf -n` 核对 `.note.android.ident`；不要直接照抄旧命令。

## 4. 构建 App

### 4.1 命令

```sh
# release（默认）；缺少签名文件会直接失败
bash scripts/build_app.sh
# 或
bash scripts/build_app.sh release

# debug，仅用于调试；不能覆盖 release
bash scripts/build_app.sh debug
```

### 4.2 脚本做了什么

`scripts/build_app.sh`：

1. release 模式先检查 `app/android/keystore/rdoc-release.jks` 和 `app/android/key.properties`；任一缺失就在调用 Flutter 前退出。
2. 按 `FLUTTER` 环境变量 → `local/toolchain/flutter/bin/flutter.bat` → PATH 中的 `flutter` 顺序查找 SDK。
3. 设置 `ANDROID_HOME` / `ANDROID_SDK_ROOT`，默认 `C:/Users/$USERNAME/AppData/Local/Android/Sdk`。
4. 每次执行 `flutter pub get`：生成的 `package_config.json` 记录绝对路径，新 clone 或移动仓库后必须重新生成。
5. 执行 `flutter build apk --release|--debug`，复制到 `local/parasite.apk` 或 `local/parasite-debug.apk`，打印大小、SHA-256 和 `adb install -r` 提示。

常用覆盖：

```sh
export FLUTTER=/path/to/flutter/bin/flutter.bat
export ANDROID_HOME=/path/to/Android/Sdk
bash scripts/build_app.sh
```

### 4.3 签名

- 原签名文件不入库，由维护者私下保管；构建时放到 `app/android/keystore/rdoc-release.jks` 和 `app/android/key.properties`（两者均被 git 忽略）。
- `storeFile=../keystore/rdoc-release.jks` 相对 Android app 目录解析，不要改成绝对路径。
- 直接运行 `flutter build apk --release` 或 `./gradlew assembleRelease` 时，`app/android/app/build.gradle.kts` 也会检查签名；缺少文件时抛 `GradleException`，不会退回 debug 签名。
- 不要重新生成密钥：覆盖安装依赖同一签名身份。
- 签名证书 SHA-256 可用于核对：`4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc`。

### 4.4 产物

| 产物 | 路径 |
| :--- | :--- |
| Flutter release APK | `app/build/app/outputs/flutter-apk/app-release.apk` |
| Flutter debug APK | `app/build/app/outputs/flutter-apk/app-debug.apk` |
| 脚本暂存 release | `local/parasite.apk` |
| 脚本暂存 debug | `local/parasite-debug.apk` |
| 构建来源资产 | APK 内 `assets/parasite_build_info.json` |

APK 是 fat APK，包含 `arm64-v8a`、`armeabi-v7a`、`x86_64` 三套 Flutter 库；模块功能本身只支持 ARM64。

### 4.5 新机器常见问题

- **`gradlew` / `gradle-wrapper.jar` 缺失**：仓库的 `app/android/.gitignore` 忽略了它们，只跟踪 `gradle-wrapper.properties`。用同版本 Flutter 工程或 Android Studio 重新生成，不要手写。
- **`local.properties` 缺失**：`app/android/settings.gradle.kts` 依赖其中的 `flutter.sdk`。正常 `flutter build` 会生成；直接跑 Gradle 时需要自己保证存在。
- **Flutter 不在默认路径**：设置 `FLUTTER` 或加入 PATH。
- **Android SDK 路径不同**：设置 `ANDROID_HOME`，并让 `local.properties` 的 `sdk.dir` 一致。
- **代理**：Gradle 的 `nonProxyHosts` 只包含 `localhost|127.0.0.1`；访问 pub.dev / Maven 需要系统代理。
- **内存**：`app/android/gradle.properties` 使用 `-Xmx8G -XX:MaxMetaspaceSize=4G`，低内存机器需要下调。

### 4.6 多语言（ARB）构建

App 文案在 `app/lib/l10n/`：模板 `app_en.arb`（默认英文），另有 `app_zh.arb`、`app_ja.arb`；生成的 `app_localizations*.dart` 随本次改造一并入库，因此 `flutter test` 不依赖额外的 codegen 步骤。

`flutter pub get`、`flutter build` 和 `flutter run` 都会自动执行 `gen-l10n`，正常构建无需手工生成。只改文案时，同时更新三份 ARB（key 与占位符必须一一对应），然后在 `app/` 下执行：

```sh
flutter gen-l10n
flutter test
```

`flutter test` 本身不会重新生成代码：改了 ARB 却忘记 `gen-l10n` 时，测试仍使用旧的生成文件。

## 5. 打包模块 ZIP

### 5.1 命令

```sh
bash scripts/build_module_zip.sh
# 或指定输出
bash scripts/build_module_zip.sh local/parasite_test.zip
```

默认输出 `local/parasite_<module version>.zip`，版本从 `module/module.prop` 读取。

### 5.2 前置检查

脚本要求存在：

- `tools/libVkLayer_GLES_RenderDoc_patched.so`
- `module/bin/rdoc-trigger`
- `module/bin/rdoc-capture`
- `module/bin/rdoc-control`

注意：脚本的检查列表漏了 `rdoc-layer`，但复制阶段会带上它。打包前请手工确认四个工具都在，否则可能得到一个缺少 `rdoc-layer` 的 ZIP。

### 5.2.1 Frida 载荷（可选，`set frida 1` 使用）

`build_module_zip.sh` 检测到 `tools/frida/` 下两个文件齐全时会把 Frida 载荷一并打进 ZIP，否则打印警告继续打包（设备上 `set frida 1` 后 `arm` 会明确报错）：

- `tools/frida/libfrida_gadget.so` — Florida 17.6.0（反检测补丁版 frida-gadget，arm64）。第三方二进制，**不入 git**，先执行：

  ```sh
  python scripts/fetch_frida_gadget.py   # 下载 + 解压 + sha256 固定校验
  ```

- `tools/frida/libVkLayer_ParasiteFrida.so` — bootstrap 层，**入库**（约 17KB）。源码 `module/src/frida_bootstrap.c`，重编：

  ```sh
  clang --target=aarch64-linux-android23 -shared -fPIC -O2 -s \
    -o tools/frida/libVkLayer_ParasiteFrida.so module/src/frida_bootstrap.c -ldl -llog
  ```

  （CMake 用户：`module/src/CMakeLists.txt` 里有同名 `frida-bootstrap` target，NDK 工具链构建后拷贝即可。）

### 5.3 ZIP 内容

```text
module.prop
customize.sh
service.sh
action.sh
uninstall.sh
bin/*.sh
bin/rdoc-trigger
bin/rdoc-capture
bin/rdoc-control
bin/rdoc-layer
webroot/index.html
tools/libVkLayer_GLES_RenderDoc.so
tools/BUNDLED_SHA256
tools/BUILD_INFO.json        # 存在且与 SO 匹配时
```

不包含 `module/src/` 和 `module.prop.til`。ZIP 根目录必须有 `module.prop`，这是 KernelSU 的要求。

### 5.4 打包时的校验

- 仓库中的 `_patched.so` 在 ZIP 内改名为 `libVkLayer_GLES_RenderDoc.so`，因为 `rdoc.sh` 按这个名字部署。
- `tools/BUNDLED_SHA256` 由实际打包的 SO 计算，用于附加前的层哈希校验和能力判定。
- `scripts/stage_build_info.py` 会用 `BUILD_INFO.json` 中的 `sha256` 核对实际 SO；不匹配时拒绝打包。手工替换 SO 后要么重新生成记录，要么删除/更新 `BUILD_INFO.json`。
- `.sh` / `.prop` / `.html` 会统一转换为 LF。CRLF 脚本在设备上会出现 `\r: not found` 一类错误。

### 5.5 校验

```sh
unzip -l local/parasite_<version>.zip
unzip -p local/parasite_<version>.zip tools/BUNDLED_SHA256
sha256sum local/parasite_<version>.zip
```

## 6. 构建捕获层 SO

捕获层来自 RenderDoc 1.46 的 `renderdic` fork，源码不在本仓库。两条构建链共用 `scripts/lima/downloads.sha256` 中的下载版本与校验值，产物一致。

### 6.1 WSL2 / x86_64 Linux

前提：`curl`、`unzip`、`xz`、`python3`、`build-essential`、`zlib1g-dev`、JDK 8；约 12 GB 磁盘；能访问 `dl.google.com` 和 GitHub。

```sh
export PROXY=http://127.0.0.1:7897   # 可选
bash scripts/wsl/bootstrap.sh

RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh all
# 或分阶段
RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh tblgen
RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh llvm
RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh layer

# 导出并写回 tools/
RDOC_SRC=/src/renderdic bash scripts/wsl/package.sh --install
bash scripts/build_module_zip.sh
```

`bootstrap.sh` 下载 NDK r16b、sdk-tools、CMake 3.25.3、LLVM 4.0.1，安装 `build-tools;26.0.1` 和 `platforms;android-23`。`build.sh layer` 单独执行时要求 LLVM 已安装。

`package.sh` 产出：

- `$EXPORT/artifacts/libVkLayer_GLES_RenderDoc.so`：完整 SO，带调试符号
- `$EXPORT/artifacts/libVkLayer_GLES_RenderDoc.stripped.so`：部署副本
- `$EXPORT/BUILD_INFO.json`：溯源记录
- `--install` 时把 stripped SO 写回 `tools/libVkLayer_GLES_RenderDoc_patched.so`，记录写回 `tools/BUILD_INFO.json`

**重要缺口**：WSL 链只构建层，不构建 `module/src` 下的原生工具。改了工具源码时，必须按第 7 节单独构建并复制到 `module/bin/`。

源码建议放在 Linux 文件系统（如 `/src/renderdic`）。从 `/mnt/d/...` 直接构建能跑，但 9p 文件系统会明显拖慢编译。

### 6.2 Lima / Apple Silicon

前提：macOS Apple Silicon、Homebrew Lima 2.2+、Rosetta、8 CPU / 12 GiB / 80 GiB、主机代理 `127.0.0.1:7897`。

首次建立：

1. 检查 `scripts/lima/rdoc-build.yaml` 的三个主机路径并改成自己的仓库位置：
   - `/Users/axon/Desktop/Projects/renderdic` → `/src/renderdic`
   - `/Users/axon/Desktop/Projects/parasite` → `/src/parasite`
   - `/Users/axon/Desktop/Projects/parasite/local/lima-build` → `/export`
2. 创建 `local/lima-build/`。
3. 启动主机代理 `127.0.0.1:7897`。

```sh
bash scripts/lima/host.sh image       # 首次：构建 Ubuntu 20.04 amd64 工具链镜像
bash scripts/lima/host.sh bootstrap
bash scripts/lima/host.sh build

# 只改 RenderDic / 辅助工具源码时
bash scripts/lima/host.sh incremental

# 生成 ZIP
bash scripts/lima/host.sh package
```

代理由 `host.sh` 通过 SSH 反向转发：VM `127.0.0.1:17897` → Mac `127.0.0.1:7897`。改代理端口时要同时改 `host.sh` 和 `bootstrap.sh` 中的 17897。

产物在 `local/lima-build/`：

- `artifacts/libVkLayer_GLES_RenderDoc.so` / `.so.dbg` / `.stripped.so`
- `artifacts/rdoc-trigger`、`artifacts/rdoc-capture`
- `BUILD_INFO.json`、`ARTIFACT_SHA256SUMS.txt`、`elf-details.txt`、`layer-exports.txt`
- `parasite_<version>_lima_<timestamp>.zip`

**重要缺口**：`export_artifacts.sh` 只导出 `rdoc-trigger` 和 `rdoc-capture`；`package.sh` 也只把这两个覆盖进模块副本。`rdoc-control` 和 `rdoc-layer` 仍来自仓库 `module/bin/` 中已提交的二进制。改了这两个工具的源码时，需要手工复制新二进制到 `module/bin/` 后再打包。

### 6.3 公共 CMake 参数

| 参数 | 值 |
| :--- | :--- |
| `BUILD_ANDROID` | `On` |
| `ANDROID_ABI` | `arm64-v8a` |
| `ANDROID_PLATFORM` | `android-23` |
| `ANDROID_STL` | `c++_static` |
| `USE_INTERCEPTOR_LIB` | `On` |
| `LLVM_DIR` | LLVM ARM64 静态库的 `lib/cmake/llvm` |
| `CMAKE_BUILD_TYPE` | `RelWithDebInfo` |
| `STRIP_ANDROID_LIBRARY` | `Off`（strip 由打包脚本手工执行） |

CMake ≥ 4 需要 `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`；两套脚本都会自动追加。

### 6.4 strip 策略

| 对象 | 策略 |
| :--- | :--- |
| 完整 SO | 不 strip，保留 DWARF，用于 tombstone 符号化 |
| `.so.dbg` | 完整 SO 的逐字节副本 |
| 部署 SO | `aarch64-linux-android-strip --strip-unneeded`，只去调试节，保留 Build ID 和已分配节 |

上机排查崩溃时不要用 stripped 版本，否则 `addr2line` / `llvm-symbolizer` / `ndk-stack` 无法符号化。

## 7. 构建原生工具

源码在 `module/src/`，CMake 目标有四个：

| 目标 | 类型 | 说明 |
| :--- | :--- | :--- |
| `rdoc-layer` | 动态 PIE | 链接 `z`，`-O2 -s` |
| `rdoc-control` | 静态 | 静态链接，内含 trigger/realtime 代码 |
| `rdoc-trigger` | 静态 | target-control socket 客户端 |
| `rdoc-capture` | 动态 | 只有同时设置 `RENDERDOC_SOURCE` 和 `RENDERDOC_LIBRARY` 时才创建 |

### 7.1 构建命令

```sh
NDK=${ANDROID_NDK_HOME:-$HOME/android-ndk-r16b}
RDOC_SRC=/src/renderdic
LAYER=$RDOC_SRC/build-android/lib/libVkLayer_GLES_RenderDoc.so   # 按实际构建目录调整

cmake -S module/src -B build/helpers \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-23 \
  -DANDROID_STL=c++_static \
  -DCMAKE_BUILD_TYPE=Release \
  -DRENDERDOC_SOURCE="$RDOC_SRC" \
  -DRENDERDOC_LIBRARY="$LAYER"

cmake --build build/helpers -j4
cp build/helpers/rdoc-layer build/helpers/rdoc-control \
   build/helpers/rdoc-trigger build/helpers/rdoc-capture module/bin/
```

不使用 Android toolchain 时 CMake 会直接 `FATAL_ERROR`。`RENDERDOC_SOURCE` 和 `RENDERDOC_LIBRARY` 缺一时，`rdoc-capture` 不会生成，而且不会报错提醒。

### 7.2 `rdoc-control` 的工具链

当前 `rdoc-control` 的记录与其他三个工具不一致：TODO 写的是 NDK 30 / `android-26`，实际 ELF note 可能是 API 37。重建时：

1. 用 NDK 30 单独配置一个构建目录，显式指定 `-DANDROID_PLATFORM=android-26`。
2. 只构建 `rdoc-control`。
3. 用 `llvm-readelf -n` 核对 `.note.android.ident` 的 API 值。
4. 复制到 `module/bin/rdoc-control`。

不要因为 `rdoc-control` 是静态工具就套用 r16b 的命令；它在设备上的兼容性来自旧版 NDK 静态产物曾触发 Bionic TLS 对齐问题，后续改用 NDK 30。

### 7.3 `rdoc-capture` 与层 SO 的配对

`rdoc-capture` 动态链接 `libVkLayer_GLES_RenderDoc.so`。层换了但 capture 没重编，运行时会加载不匹配的库。重建层后必须同时重建它，并确认 `llvm-readelf -d` 的 `NEEDED` 仍包含该 SONAME。

## 8. 发版与版本提升

### 8.1 改版本号

1. `module/module.prop`：`version`、`versionCode`（`versionCode` 必须递增，KSU 用它判断升级）。
2. `app/pubspec.yaml`：`version: x.y.z+n`。
3. `module/bin/rdoc.sh`：只有 API 变化时才改 `API_VERSION`。
4. `scripts/validate_log_dir.py`：同步 `module.prop` 和 `pubspec.yaml` 的版本断言，否则静态检查失败。
5. `docs/README.md`：更新当前版本快照。

`scripts/release_spec.py` 会从上述源码读取版本，不需要另外维护。

### 8.2 重新构建与校验

```sh
bash scripts/build_app.sh
bash scripts/build_module_zip.sh
python scripts/validate_log_dir.py
```

### 8.3 发布脚本

| 脚本 | 用途 |
| :--- | :--- |
| `scripts/release_spec.py` | 读取版本与产物名 |
| `scripts/validate_release.py` | 设备验收，默认设备 `HA29QMVJ`，支持 `--device` / `--output` / `--exercise` / `--real-capture` |
| `scripts/deploy_release.py` | 维护者整包部署：停 App/agent、disarm、解压校验、替换模块目录、安装 APK、启动 agent |
| `scripts/rollback_release.py` | 回滚检查/应用；默认只校验 |

`scripts/finalize_release.py` 是 v0.7.0 时代的历史脚本，硬编码旧路径、旧设备和旧文档；不要把它当当前发布入口。`scripts/archive/**` 中的脚本也不随当前 docs 路径维护。

## 9. 产物与校验

| 产物 | 路径 |
| :--- | :--- |
| App APK | `local/parasite.apk` |
| 模块 ZIP | `local/parasite_<version>.zip` |
| 层 SO（仓库） | `tools/libVkLayer_GLES_RenderDoc_patched.so` |
| 层 SO（ZIP 内） | `tools/libVkLayer_GLES_RenderDoc.so` |
| 构建记录 | `tools/BUILD_INFO.json` |
| 原生工具 | `module/bin/rdoc-trigger`、`rdoc-capture`、`rdoc-control`、`rdoc-layer` |

校验：

```sh
sha256sum local/parasite.apk local/parasite_<version>.zip \
  tools/libVkLayer_GLES_RenderDoc_patched.so \
  module/bin/rdoc-trigger module/bin/rdoc-capture \
  module/bin/rdoc-control module/bin/rdoc-layer

unzip -l local/parasite_<version>.zip
unzip -p local/parasite_<version>.zip tools/BUNDLED_SHA256

$NDK/toolchains/llvm/prebuilt/*/bin/llvm-readelf -h -n -d module/bin/rdoc-trigger
```

`tools/SHA256SUMS.lima.txt` 是 v0.5.0 时代的旧清单，当前 SO 的哈希以 `tools/BUILD_INFO.json` 和现场 `sha256sum` 为准。

## 10. 故障排查

| 现象 | 原因 / 处理 |
| :--- | :--- |
| `flutter not found` | 设置 `FLUTTER` 或把 Flutter 加入 PATH |
| release 构建在调用 Flutter 前失败 | 缺少 `rdoc-release.jks` 或 `key.properties`；由维护者从私有备份恢复，其他人只能构建 debug |
| `No version of NDK matched the requested version` | 安装 `30.0.16248370`，或改 `ndkVersion`（不建议） |
| Gradle 找不到 wrapper | 从同版本 Flutter 模板恢复 `gradlew` / `gradle-wrapper.jar` |
| `local.properties` 缺 `flutter.sdk` | 先运行一次 `flutter build` 或 `flutter pub get` |
| 打包报 `BUILD_INFO.json does not match packaged SO` | 重新跑 `package.sh --install`，或更新/删除旧记录 |
| ZIP 里缺 `rdoc-layer` | 打包脚本检查列表漏了它；确认 `module/bin/rdoc-layer` 存在 |
| `rdoc-capture` 运行时找不到层 | 层与 capture 不是同一轮构建；重建 capture |
| 设备上脚本报 `\r: not found` | 文件是 CRLF；重新打包或手工转 LF |
| WSL 构建成功但工具没更新 | WSL 链不构建 `module/src`；按第 7 节单独构建 |
| Lima 打包后 `rdoc-control` / `rdoc-layer` 没变 | Lima 链不导出这两个工具；手工复制到 `module/bin/` |
| `rdoc-control` 在设备上 TLS 对齐崩溃 | 不要用 NDK 23 或错误 API 级别重建；按第 7.2 节用 NDK 30 / `android-26` |
| 代理导致的下载失败 | App 用 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`；WSL 用 `PROXY`；Lima 用 `7897→17897` |

---

相关文档：

- 安装、升级、卸载与回滚：[INSTALL.md](INSTALL.md)
- 接口与行为：[../reference/API_4.md](../reference/API_4.md)、[../reference/MODULE.md](../reference/MODULE.md)
- WSL 细节：[../../scripts/wsl/README.md](../../scripts/wsl/README.md)
- Lima 细节：[../../scripts/lima/README.md](../../scripts/lima/README.md)
