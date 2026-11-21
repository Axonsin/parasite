cmake_minimum_required(VERSION 3.13)
project(rdoc_trigger C CXX)

# Tiny static on-device trigger for the capture layer's target control socket.
# build (WSL, NDK r16b):
#   cmake -S module/src -B /tmp/rdoc-trigger-build \
#     -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake \
#     -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 -DCMAKE_BUILD_TYPE=Release
#   cmake --build /tmp/rdoc-trigger-build
# then copy the binary to module/bin/rdoc-trigger.
if(ANDROID)
  add_executable(rdoc-layer rdoc_layer.c)
  target_link_libraries(rdoc-layer PRIVATE z)
  set(CMAKE_C_FLAGS_RELEASE "-O2 -s")
  add_executable(rdoc-control rdoc_control.c)
  target_link_options(rdoc-control PRIVATE -static)
  add_executable(rdoc-trigger rdoc_trigger.c)
  target_link_options(rdoc-trigger PRIVATE -static)
  # Pass-through GLES/Vulkan layer whose constructor dlopens the bundled frida
  # gadget from the target's lib dir; copy the result to tools/frida/.
  add_library(frida-bootstrap SHARED frida_bootstrap.c)
  target_link_libraries(frida-bootstrap PRIVATE dl log)
  set_target_properties(frida-bootstrap PROPERTIES PREFIX "lib" OUTPUT_NAME "VkLayer_ParasiteFrida")
  set(RENDERDOC_SOURCE "" CACHE PATH "Matching RenderDoc source checkout")
  set(RENDERDOC_LIBRARY "" CACHE FILEPATH "Matching Android capture/replay library")
  if(RENDERDOC_SOURCE AND RENDERDOC_LIBRARY)
    add_executable(rdoc-capture rdoc_capture.cpp)
    target_include_directories(rdoc-capture PRIVATE "${RENDERDOC_SOURCE}")
    target_compile_features(rdoc-capture PRIVATE cxx_std_11)
    target_compile_definitions(rdoc-capture PRIVATE RENDERDOC_PLATFORM_ANDROID=1)
    target_link_libraries(rdoc-capture PRIVATE "${RENDERDOC_LIBRARY}" log dl)
    target_link_options(rdoc-capture PRIVATE -Wl,--export-dynamic)
  endif()
else()
  message(FATAL_ERROR "rdoc-trigger is built for Android only (use the NDK toolchain file)")
endif()
