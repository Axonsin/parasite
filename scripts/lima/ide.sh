#!/usr/bin/env bash
set -euo pipefail
cmake -S /src/renderdic -B /work/build/renderdoc -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
mkdir -p /export/clion
cp /work/build/renderdoc/compile_commands.json /export/clion/renderdic.raw.json
cmake -S /src/parasite/module/src -B /work/build/helpers -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
cp /work/build/helpers/compile_commands.json /export/clion/parasite.raw.json
tar -czf /export/clion/headers.tar.gz -C /work \
  android-ndk-r16b/sysroot/usr/include \
  android-ndk-r16b/sources/cxx-stl/llvm-libc++/include \
  android-ndk-r16b/sources/cxx-stl/llvm-libc++abi/include \
  android-ndk-r16b/sources/android/support/include \
  android-ndk-r16b/sources/android/native_app_glue \
  llvm-arm64/include \
  build/renderdoc/renderdoc/CMakeFiles/data.src
