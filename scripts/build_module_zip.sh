#!/bin/bash
# Build a flashable KernelSU / SukiSU module zip from module/ + tools/.
#
# usage: bash scripts/build_module_zip.sh [output.zip]
#   default output: local/KSU_renderdochider_<version>.zip
#
# The zip root must contain module.prop (KernelSU requirement), so the staging copy is the contents
# of module/ with the layer .so added under tools/. module/src (the trigger's C source, which needs
# the NDK) is left out - the built binary is already checked in at module/bin/rdoc-trigger.
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
VER="$(grep -a '^version=' "$REPO/module/module.prop" | cut -d= -f2)"
OUT="${1:-$REPO/local/KSU_renderdochider_${VER}.zip}"

if [ ! -f "$REPO/tools/libVkLayer_GLES_RenderDoc_patched.so" ]; then
  echo "missing layer so: tools/libVkLayer_GLES_RenderDoc_patched.so" >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -r "$REPO/module/." "$STAGE/"
rm -rf "$STAGE/src"
mkdir -p "$STAGE/tools"
# deploy name is what rdoc.sh looks for; the repo keeps the "_patched" suffix
cp "$REPO/tools/libVkLayer_GLES_RenderDoc_patched.so" "$STAGE/tools/libVkLayer_GLES_RenderDoc.so"

# LF everywhere: a CRLF shell script/heredoc fails on device in confusing ways
find "$STAGE" -type f \( -name '*.sh' -o -name '*.prop' -o -name '*.html' \) -exec sed -i 's/\r$//' {} +

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

if command -v zip >/dev/null 2>&1; then
  ( cd "$STAGE" && zip -qr "$OUT" . )
else
  # fall back to python's zipfile when the shell has no zip
  python - "$STAGE" "$OUT" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(stage):
        for f in files:
            full = os.path.join(root, f)
            z.write(full, os.path.relpath(full, stage))
PY
fi

echo "module zip: $OUT"
ls -l "$OUT"
echo
echo "contents:"
python - "$OUT" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for i in sorted(z.infolist(), key=lambda x: x.filename):
        print("  %-52s %10d" % (i.filename, i.file_size))
PY
