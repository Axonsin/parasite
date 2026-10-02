#!/usr/bin/env bash
set -euo pipefail
mkdir -p /work/build /export/logs /export/artifacts
llvm=/work/llvm-4.0.1.src
ndk=/work/android-ndk-r16b
native=/work/build/llvm-native
arm=/work/build/llvm-arm64
install=/work/llvm-arm64
toolchain=$ndk/build/cmake/android.toolchain.cmake
# Upstream interceptor-lib instructions exclude the obsolete Hello plugin.
sed -i 's/^add_subdirectory(Hello)/# Excluded per interceptor-lib README: add_subdirectory(Hello)/' "$llvm/lib/Transforms/CMakeLists.txt"
cp "$llvm/lib/Transforms/CMakeLists.txt" /export/llvm-Transforms-CMakeLists.txt
cmake -S "$llvm" -B "$native" -DCMAKE_BUILD_TYPE=Release \
  -DLLVM_TARGETS_TO_BUILD=AArch64 -DLLVM_INCLUDE_TESTS=Off -DLLVM_INCLUDE_EXAMPLES=Off \
  -DCMAKE_POSITION_INDEPENDENT_CODE=On 2>&1 | tee /export/logs/llvm-native-configure.log
cmake --build "$native" --target llvm-tblgen -j4 2>&1 | tee /export/logs/llvm-native-build.log
cmake -S "$llvm" -B "$arm" -DCMAKE_TOOLCHAIN_FILE="$toolchain" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DANDROID_NATIVE_API_LEVEL=23 \
  -DANDROID_TOOLCHAIN=clang -DANDROID_STL=c++_static \
  -DLLVM_HOST_TRIPLE=aarch64-unknown-linux-android -DLLVM_TARGET_ARCH=AArch64 \
  -DLLVM_TARGETS_TO_BUILD=AArch64 -DCMAKE_INSTALL_PREFIX="$install" \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_POSITION_INDEPENDENT_CODE=On \
  -DLLVM_BUILD_RUNTIME=Off -DLLVM_INCLUDE_TESTS=Off -DLLVM_INCLUDE_EXAMPLES=Off \
  -DLLVM_ENABLE_BACKTRACES=Off -DLLVM_TABLEGEN="$native/bin/llvm-tblgen" \
  -DLLVM_BUILD_TOOLS=Off -DLLVM_INCLUDE_TOOLS=Off -DLLVM_USE_HOST_TOOLS=Off \
  2>&1 | tee /export/logs/llvm-arm64-configure.log
cmake --build "$arm" --target install -j8 2>&1 | tee /export/logs/llvm-arm64-build.log
cp -R "$llvm/lib/Target/AArch64/MCTargetDesc" "$install/include/"
cp "$arm"/lib/Target/AArch64/AArch64*.inc "$install/include/MCTargetDesc/"
cmake -S /src/renderdic -B /work/build/renderdoc -DBUILD_ANDROID=On \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DANDROID_STL=c++_static \
  -DUSE_INTERCEPTOR_LIB=On -DLLVM_DIR="$install/lib/cmake/llvm" \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo -DSTRIP_ANDROID_LIBRARY=Off \
  -DBUILD_VERSION_HASH="$(git -c safe.directory=/src/renderdic -C /src/renderdic rev-parse HEAD)" \
  2>&1 | tee /export/logs/renderdoc-configure.log
python3 /src/parasite/scripts/lima/record_build.py begin \
  --source /src/renderdic --build /work/build/renderdoc --ndk "$ndk"
cmake --build /work/build/renderdoc --target renderdoc -j6 2>&1 | tee /export/logs/renderdoc-build.log
so=/work/build/renderdoc/lib/libVkLayer_GLES_RenderDoc.so
cmake -S /src/parasite/module/src -B /work/build/helpers \
  -DCMAKE_TOOLCHAIN_FILE="$toolchain" -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-23 -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release \
  -DRENDERDOC_SOURCE=/src/renderdic -DRENDERDOC_LIBRARY="$so" \
  2>&1 | tee /export/logs/helpers-configure.log
cmake --build /work/build/helpers -j4 2>&1 | tee /export/logs/helpers-build.log
cmake -S /src/renderdic/renderdoc/driver/vulkan/handle_guard_tests \
  -B /work/build/guard-native -DCMAKE_BUILD_TYPE=Release
cmake --build /work/build/guard-native -j4
ctest --test-dir /work/build/guard-native --output-on-failure | tee /export/logs/guard-native.log
/work/build/guard-native/benchmark | tee /export/logs/guard-benchmark.log
cmake -S /src/renderdic/renderdoc/driver/vulkan/handle_guard_tests \
  -B /work/build/guard-arm64 -DCMAKE_TOOLCHAIN_FILE="$toolchain" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 \
  -DANDROID_STL=c++_static -DCMAKE_BUILD_TYPE=Release
cmake --build /work/build/guard-arm64 -j4
bash /src/parasite/scripts/lima/export_artifacts.sh
