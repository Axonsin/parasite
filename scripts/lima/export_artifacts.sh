#!/usr/bin/env bash
set -euo pipefail
ndk=/work/android-ndk-r16b
so=/work/build/renderdoc/lib/libVkLayer_GLES_RenderDoc.so
mkdir -p /export/artifacts
cp "$so" /export/artifacts/libVkLayer_GLES_RenderDoc.so
cp "$so" /export/artifacts/libVkLayer_GLES_RenderDoc.so.dbg
cp "$so" /export/artifacts/libVkLayer_GLES_RenderDoc.stripped.so
"$ndk/toolchains/aarch64-linux-android-4.9/prebuilt/linux-x86_64/bin/aarch64-linux-android-strip" \
  --strip-unneeded /export/artifacts/libVkLayer_GLES_RenderDoc.stripped.so
cp /work/build/helpers/rdoc-{trigger,capture} /export/artifacts/
for check in lifecycle benchmark integration; do
  [ ! -f "/work/build/guard-arm64/$check" ] || cp "/work/build/guard-arm64/$check" /export/artifacts/
done
cd /export/artifacts
sha256sum * > ../ARTIFACT_SHA256SUMS.txt
file * > ../elf-file.txt
for binary in libVkLayer_GLES_RenderDoc.so rdoc-trigger rdoc-capture; do
  readelf -h -n -d "$binary"
done > ../elf-details.txt
readelf -Ws libVkLayer_GLES_RenderDoc.so | grep -E 'vk(GetInstanceProcAddr|GetDeviceProcAddr|NegotiateLoaderLayerInterfaceVersion)|VK_LAYER_RENDERDOC_Capture(GetInstanceProcAddr|GetDeviceProcAddr)' > ../layer-exports.txt

python3 /src/parasite/scripts/lima/inspect_artifacts.py /export/artifacts > /export/artifact-inspection.json
python3 /src/parasite/scripts/lima/record_build.py finish \
  --build /work/build/renderdoc --artifacts /export/artifacts --output /export/BUILD_INFO.json
