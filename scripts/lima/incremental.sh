#!/usr/bin/env bash
set -euo pipefail
/work/build/llvm-native/bin/llvm-tblgen --version
cmake -S /src/renderdic -B /work/build/renderdoc \
  -DBUILD_VERSION_HASH="$(git -c safe.directory=/src/renderdic -C /src/renderdic rev-parse HEAD)"
python3 /src/parasite/scripts/lima/record_build.py begin \
  --source /src/renderdic --build /work/build/renderdoc --ndk /work/android-ndk-r16b
cmake --build /work/build/renderdoc --target renderdoc -j6
cmake --build /work/build/helpers -j4
sha256sum /work/build/renderdoc/lib/libVkLayer_GLES_RenderDoc.so \
  /work/build/helpers/rdoc-trigger /work/build/helpers/rdoc-capture

bash /src/parasite/scripts/lima/export_artifacts.sh
