cmake_minimum_required(VERSION 3.6)
project(rdoc_trigger C)

# Tiny static on-device trigger for the capture layer's target control socket.
# build (WSL, NDK r16b):
#   cmake -S module/src -B /tmp/rdoc-trigger-build \
#     -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake \
#     -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DCMAKE_BUILD_TYPE=Release
#   cmake --build /tmp/rdoc-trigger-build
# then copy the binary to module/bin/rdoc-trigger.
if(ANDROID)
  set(CMAKE_C_FLAGS_RELEASE "-O2 -s")
  add_executable(rdoc-trigger rdoc_trigger.c)
  target_link_options(rdoc-trigger PRIVATE -static)
else()
  message(FATAL_ERROR "rdoc-trigger is built for Android only (use the NDK toolchain file)")
endif()
