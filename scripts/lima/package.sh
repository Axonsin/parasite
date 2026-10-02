#!/usr/bin/env bash
set -euo pipefail
package=$(mktemp -d /work/module-package.XXXXXX)
trap 'rm -rf -- "$package"' EXIT
mkdir -p "$package/scripts" "$package/tools"
cp -R /src/parasite/module "$package/module"
cp /src/parasite/scripts/{build_module_zip.sh,stage_build_info.py} "$package/scripts/"
# The record was generated with these exported binaries, not the repository copy.
[ ! -f /export/BUILD_INFO.json ] || cp /export/BUILD_INFO.json "$package/tools/"
cp /export/artifacts/rdoc-trigger /export/artifacts/rdoc-capture "$package/module/bin/"
cp /export/artifacts/libVkLayer_GLES_RenderDoc.stripped.so "$package/tools/libVkLayer_GLES_RenderDoc_patched.so"
version=$(grep '^version=' "$package/module/module.prop" | cut -d= -f2)
output=/export/parasite_${version}_lima_$(date +%Y%m%d-%H%M%S).zip
bash "$package/scripts/build_module_zip.sh" "$output"
sha256sum "$output" | tee /export/MODULE_ZIP_SHA256SUMS.txt
printf '%s\n' "$output" > /export/module-zip-path.txt
