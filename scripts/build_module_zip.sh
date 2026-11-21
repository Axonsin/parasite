#!/bin/bash
# Build a flashable KernelSU / SukiSU module zip from module/ + tools/.
#
# usage: bash scripts/build_module_zip.sh [output.zip]
#   default output: local/parasite_<version>.zip
#
# see docs/guides/BUILD.md. This script packages existing binaries; it does not compile them.
#
# The zip root must contain module.prop (KernelSU requirement), so the staging copy is the contents
# of module/ with the layer .so added under tools/. module/src (the trigger's C source, which needs
# the NDK) is left out - the built binary is already checked in at module/bin/rdoc-trigger.
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
VER="$(grep -a '^version=' "$REPO/module/module.prop" | cut -d= -f2)"
OUT="${1:-$REPO/local/parasite_${VER}.zip}"
mkdir -p "$(dirname "$OUT")"
OUT="$(cd "$(dirname "$OUT")" && pwd -P)/$(basename "$OUT")"
PYTHON=${PYTHON:-python3}
command -v "$PYTHON" >/dev/null 2>&1 || PYTHON=python
command -v "$PYTHON" >/dev/null 2>&1 || { echo 'Python required for packaging' >&2; exit 1; }
"$PYTHON" -c 'import sys; sys.exit(sys.version_info < (3, 6))' || {
  echo 'Python 3.6+ required for packaging' >&2; exit 1;
}

if [ ! -f "$REPO/tools/libVkLayer_GLES_RenderDoc_patched.so" ]; then
  echo "missing layer so: tools/libVkLayer_GLES_RenderDoc_patched.so" >&2
  exit 1
fi

for tool in rdoc-trigger rdoc-capture rdoc-control; do
  [ -f "$REPO/module/bin/$tool" ] || { echo "missing native tool: $tool" >&2; exit 1; }
done

STAGE="$(mktemp -d)"
STAGE="$(cd "$STAGE" && pwd -P)"
# Only clean the newly created temporary directory, including under Git Bash on Windows.
TEMP_ROOT="$(cd "${TMPDIR:-/tmp}" && pwd -P)"
case "$STAGE" in "$TEMP_ROOT"/tmp.*) ;; *) echo "unexpected staging path: $STAGE" >&2; exit 1 ;; esac
trap 'rm -rf -- "$STAGE"' EXIT

for file in module.prop customize.sh service.sh action.sh uninstall.sh; do
  cp "$REPO/module/$file" "$STAGE/$file"
done
mkdir -p "$STAGE/bin" "$STAGE/webroot"
cp "$REPO/module/bin/"*.sh "$REPO/module/bin/rdoc-trigger" "$REPO/module/bin/rdoc-capture" "$REPO/module/bin/rdoc-control" "$REPO/module/bin/rdoc-layer" "$STAGE/bin/"
cp "$REPO/module/webroot/index.html" "$STAGE/webroot/index.html"
mkdir -p "$STAGE/tools"
# deploy name is what rdoc.sh looks for; the repo keeps the "_patched" suffix
cp "$REPO/tools/libVkLayer_GLES_RenderDoc_patched.so" "$STAGE/tools/libVkLayer_GLES_RenderDoc.so"
sha256sum "$STAGE/tools/libVkLayer_GLES_RenderDoc.so" | cut -d' ' -f1 > "$STAGE/tools/BUNDLED_SHA256"
# Bind provenance to the actual selected variant, not its distribution filename.
"$PYTHON" "$REPO/scripts/stage_build_info.py" "$REPO/tools/BUILD_INFO.json" \
  "$STAGE/tools/libVkLayer_GLES_RenderDoc.so" "$STAGE/tools/BUILD_INFO.json"

# Frida payload (optional, enabled on device with: rdoc.sh set frida 1). The gadget is
# third-party and fetched by scripts/fetch_frida_gadget.py; the bootstrap layer is built
# from module/src/frida_bootstrap.c. Staged flat: rdoc.sh reads $MODDIR/tools/<name>.
if [ -f "$REPO/tools/frida/libVkLayer_ParasiteFrida.so" ] && [ -f "$REPO/tools/frida/libfrida_gadget.so" ]; then
  cp "$REPO/tools/frida/libVkLayer_ParasiteFrida.so" "$REPO/tools/frida/libfrida_gadget.so" "$STAGE/tools/"
  sha256sum "$STAGE/tools/libfrida_gadget.so" | cut -d' ' -f1 > "$STAGE/tools/FRIDA_SHA256"
  echo "frida payload staged (bootstrap + gadget)"
else
  echo "frida payload NOT staged; rdoc.sh set frida 1 will fail on device until it is" >&2
fi

# LF everywhere: a CRLF shell script/heredoc fails on device in confusing ways
"$PYTHON" - "$STAGE" <<'PY'
from pathlib import Path
import sys
for path in Path(sys.argv[1]).rglob('*'):
    if path.is_file() and path.suffix in ('.sh', '.prop', '.html'):
        path.write_bytes(path.read_bytes().replace(b'\r\n', b'\n'))
PY

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

if command -v zip >/dev/null 2>&1; then
  ( cd "$STAGE" && zip -qr "$OUT" . )
else
  # fall back to python's zipfile when the shell has no zip
  "$PYTHON" - "$STAGE" "$OUT" <<'PY'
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
"$PYTHON" - "$OUT" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    for i in sorted(z.infolist(), key=lambda x: x.filename):
        print("  %-52s %10d" % (i.filename, i.file_size))
PY
