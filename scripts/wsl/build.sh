#!/usr/bin/env bash
# Build the Android capture layer (and the LLVM static libraries interceptor-lib needs).
#
# Stages are separate so a failure does not throw away the expensive ones:
#   tblgen : host llvm-tblgen (a few minutes)
#   llvm   : ARM64 LLVM static libraries, the long stage (tens of minutes)
#   layer  : the RenderDoc layer itself
#   all    : the three above in order
#
# usage:
#   RDOC_SRC=/src/renderdic bash scripts/wsl/build.sh all
#   bash scripts/wsl/build.sh layer            # after a source-only change
#
# environment:
#   RDOC_SRC     renderdic checkout to build (default /src/renderdic)
#   WORK         toolchain/download/build root (default /work)
#   EXPORT       log root (default /export)
#   JOBS         parallel build jobs (default nproc)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

WORK="${WORK:-/work}"
EXPORT="${EXPORT:-/export}"
RDOC_SRC="${RDOC_SRC:-/src/renderdic}"
JOBS="${JOBS:-$(nproc)}"

LLVM_SRC="$WORK/llvm-4.0.1.src"
NDK="$WORK/android-ndk-r16b"
TOOLCHAIN="$NDK/build/cmake/android.toolchain.cmake"
BUILD="$WORK/build"
NATIVE="$BUILD/llvm-native"
ARM="$BUILD/llvm-arm64"
INSTALL="$WORK/llvm-arm64"
LOGS="$EXPORT/logs"
RDOC_BUILD="$BUILD/renderdoc"

export ANDROID_NDK_HOME="$NDK"
export ANDROID_HOME="${ANDROID_HOME:-$WORK/android-sdk}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$WORK/android-sdk}"
export PATH="$WORK/cmake-3.25.3-linux-x86_64/bin:$PATH"

mkdir -p "$LOGS" "$INSTALL" "$BUILD"

# LLVM 4.0.1 requires a CMake older than 3.5 compatibility removal; CMake >= 4 rejects it unless
# the policy floor is raised explicitly.
policy_flag=()
case "$(cmake --version | head -1)" in
  *3.*) : ;;
  *) policy_flag=(-DCMAKE_POLICY_VERSION_MINIMUM=3.5) ;;
esac

# LLVM's configure hard-requires a Python interpreter even for library-only builds
py_flag=(-DPYTHON_EXECUTABLE="$(command -v python3)")

require() {
  [ -e "$1" ] || { echo "missing $1 - run scripts/wsl/bootstrap.sh first" >&2; exit 1; }
}
require "$LLVM_SRC"
require "$TOOLCHAIN"
require "$RDOC_SRC/CMakeLists.txt"

report_errors() {
  grep -E "error:|Error [0-9]" "$1" | head -30 || tail -20 "$1"
}

stage_tblgen() {
  echo "=== native llvm-tblgen"
  bash "$HERE/host-fixes.sh"
  cmake -S "$LLVM_SRC" -B "$NATIVE" -DCMAKE_BUILD_TYPE=Release \
    -DLLVM_TARGETS_TO_BUILD=AArch64 -DLLVM_INCLUDE_TESTS=Off -DLLVM_INCLUDE_EXAMPLES=Off \
    -DCMAKE_POSITION_INDEPENDENT_CODE=On "${policy_flag[@]}" "${py_flag[@]}" \
    > "$LOGS/llvm-native-configure.log" 2>&1 || { tail -30 "$LOGS/llvm-native-configure.log"; return 1; }
  cmake --build "$NATIVE" --target llvm-tblgen -j"$JOBS" \
    > "$LOGS/llvm-native-build.log" 2>&1 || { report_errors "$LOGS/llvm-native-build.log"; return 1; }
  echo "built $NATIVE/bin/llvm-tblgen"
}

stage_llvm() {
  echo "=== arm64 llvm static libraries"
  require "$NATIVE/bin/llvm-tblgen"
  cmake -S "$LLVM_SRC" -B "$ARM" -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DANDROID_NATIVE_API_LEVEL=23 \
    -DANDROID_TOOLCHAIN=clang -DANDROID_STL=c++_static \
    -DLLVM_HOST_TRIPLE=aarch64-unknown-linux-android -DLLVM_TARGET_ARCH=AArch64 \
    -DLLVM_TARGETS_TO_BUILD=AArch64 -DCMAKE_INSTALL_PREFIX="$INSTALL" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_POSITION_INDEPENDENT_CODE=On \
    -DLLVM_BUILD_RUNTIME=Off -DLLVM_INCLUDE_TESTS=Off -DLLVM_INCLUDE_EXAMPLES=Off \
    -DLLVM_ENABLE_BACKTRACES=Off -DLLVM_TABLEGEN="$NATIVE/bin/llvm-tblgen" \
    -DLLVM_BUILD_TOOLS=Off -DLLVM_INCLUDE_TOOLS=Off -DLLVM_USE_HOST_TOOLS=Off \
    "${policy_flag[@]}" "${py_flag[@]}" > "$LOGS/llvm-arm64-configure.log" 2>&1 \
    || { tail -30 "$LOGS/llvm-arm64-configure.log"; return 1; }
  cmake --build "$ARM" --target install -j"$JOBS" \
    > "$LOGS/llvm-arm64-build.log" 2>&1 || { report_errors "$LOGS/llvm-arm64-build.log"; return 1; }
  # interceptor-lib includes AArch64 tablegen output directly
  cp -R "$LLVM_SRC/lib/Target/AArch64/MCTargetDesc" "$INSTALL/include/"
  cp "$ARM"/lib/Target/AArch64/AArch64*.inc "$INSTALL/include/MCTargetDesc/"
  echo "installed LLVM to $INSTALL"
}

stage_layer() {
  echo "=== renderdoc layer"
  require "$INSTALL/lib/cmake/llvm/LLVMConfig.cmake"
  # RenderDoc's Android build refuses to configure without JAVA_HOME
  if [ -z "${JAVA_HOME:-}" ]; then
    for candidate in /usr/lib/jvm/java-8-openjdk-amd64 /usr/lib/jvm/java-1.8.0-openjdk-amd64; do
      [ -d "$candidate" ] || continue
      export JAVA_HOME="$candidate"
      break
    done
  fi
  cmake -S "$RDOC_SRC" -B "$RDOC_BUILD" -DBUILD_ANDROID=On \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DANDROID_STL=c++_static \
    -DUSE_INTERCEPTOR_LIB=On -DLLVM_DIR="$INSTALL/lib/cmake/llvm" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo -DSTRIP_ANDROID_LIBRARY=Off \
    -DBUILD_VERSION_HASH="$(git -c safe.directory="$RDOC_SRC" -C "$RDOC_SRC" rev-parse HEAD 2>/dev/null || echo unknown)" \
    "${policy_flag[@]}" > "$LOGS/renderdoc-configure.log" 2>&1 \
    || { tail -40 "$LOGS/renderdoc-configure.log"; return 1; }
  cmake --build "$RDOC_BUILD" --target renderdoc -j"$JOBS" \
    > "$LOGS/renderdoc-build.log" 2>&1 || { report_errors "$LOGS/renderdoc-build.log"; return 1; }
  ls -l "$RDOC_BUILD/lib/libVkLayer_GLES_RenderDoc.so"
}

case "${1:-all}" in
  tblgen) stage_tblgen ;;
  llvm) stage_llvm ;;
  layer) stage_layer ;;
  all) stage_tblgen; stage_llvm; stage_layer ;;
  *) echo "usage: $0 tblgen|llvm|layer|all" >&2; exit 2 ;;
esac
echo "=== ${1:-all} OK"
