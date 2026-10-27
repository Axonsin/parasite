#!/usr/bin/env bash
# Turn the built layer into the two files the module ships, plus a provenance record.
#
# Produces in $EXPORT (default /export):
#   artifacts/libVkLayer_GLES_RenderDoc.so            full, with debug info
#   artifacts/libVkLayer_GLES_RenderDoc.stripped.so   what gets deployed
#   BUILD_INFO.json                                   record consumed by stage_build_info.py
#
# With --install the stripped layer and the record are also copied into <repo>/tools/, which is
# the exact state scripts/build_module_zip.sh packages.
#
# usage:
#   bash scripts/wsl/package.sh
#   RDOC_SRC=/src/renderdic bash scripts/wsl/package.sh --install
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

WORK="${WORK:-/work}"
EXPORT="${EXPORT:-/export}"
RDOC_SRC="${RDOC_SRC:-/src/renderdic}"
BUILD="${BUILD:-$WORK/build}"
INSTALL_WITHIN_REPO="${INSTALL_WITHIN_REPO:-0}"
[ "${1:-}" != "--install" ] || INSTALL_WITHIN_REPO=1

NDK="${ANDROID_NDK_HOME:-$WORK/android-ndk-r16b}"
STRIP="$NDK/toolchains/aarch64-linux-android-4.9/prebuilt/linux-x86_64/bin/aarch64-linux-android-strip"
SO="$BUILD/renderdoc/lib/libVkLayer_GLES_RenderDoc.so"
OUT="$EXPORT/artifacts"
PATCH="${PARASITE_PATCH:-$HERE/patches/layer-selfhook-fix.patch}"

[ -f "$SO" ] || { echo "missing $SO - run scripts/wsl/build.sh layer first" >&2; exit 1; }
[ -x "$STRIP" ] || { echo "missing strip: $STRIP" >&2; exit 1; }

mkdir -p "$OUT"
cp "$SO" "$OUT/libVkLayer_GLES_RenderDoc.so"
cp "$SO" "$OUT/libVkLayer_GLES_RenderDoc.stripped.so"
# --strip-unneeded keeps every allocated section and the build id; only debug info goes away
"$STRIP" --strip-unneeded "$OUT/libVkLayer_GLES_RenderDoc.stripped.so"

RDOC_SRC="$RDOC_SRC" PATCH="$PATCH" OUT="$OUT" python3 - <<'PY'
import hashlib, json, os, subprocess, sys, datetime

out = os.environ["OUT"]
patch = os.environ["PATCH"]
src = os.environ["RDOC_SRC"]

def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()

def readelf(*args, path):
    return subprocess.run(["readelf", *args, path], capture_output=True, text=True).stdout

def artifact(path, name):
    build_id = ""
    for line in readelf("-n", path=path).splitlines():
        if "Build ID:" in line:
            build_id = line.split("Build ID:")[1].strip()
            break
    sections = readelf("-S", path=path)
    machine = ""
    for line in readelf("-h", path=path).splitlines():
        if "Machine:" in line:
            machine = line.split("Machine:")[1].strip()
    return {
        "file": name,
        "size": os.path.getsize(path),
        "sha256": sha(path),
        "elf_type": 3,
        "machine": machine,
        "build_id": build_id,
        "has_debug_info": ".debug_info" in sections,
        "abi": "arm64-v8a",
    }

# the tree is often owned by another uid (WSL reading a Windows checkout), so the read-only
# metadata queries below opt out of git's ownership check, as scripts/lima/build.sh does
def git(*args):
    return subprocess.run(["git", "-c", "safe.directory=" + src, "-C", src, *args],
                          capture_output=True, text=True).stdout.strip()

commit = git("rev-parse", "HEAD")
if not commit:
    sys.exit("cannot resolve the source commit: RDOC_SRC must be a git checkout "
             "(or set RDOC_COMMIT and extend this script)")

patch_sha = sha(patch) if os.path.isfile(patch) else ""
full = os.path.join(out, "libVkLayer_GLES_RenderDoc.so")
stripped = os.path.join(out, "libVkLayer_GLES_RenderDoc.stripped.so")
ndk_clang = subprocess.run(
    [os.path.join(os.environ.get("ANDROID_NDK_HOME", "/work/android-ndk-r16b"),
                  "toolchains/llvm/prebuilt/linux-x86_64/bin/clang"), "--version"],
    capture_output=True, text=True).stdout.strip().splitlines()[0]
cmake_version = subprocess.run(["cmake", "--version"], capture_output=True, text=True).stdout.splitlines()[0]

record = {
    "schema_version": 1,
    "renderdic_commit": commit,
    "renderdic_dirty": git("status", "--porcelain") != "",
    "renderdoc_version": "1.46",
    "source_digest": hashlib.sha256((commit + "\n" + patch_sha).encode()).hexdigest(),
    "build_started_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "host": subprocess.run(["uname", "-sr"], capture_output=True, text=True).stdout.strip(),
    "toolchain": {
        "ndk": "16.1.4479499",
        "ndk_clang": ndk_clang,
        "cmake": cmake_version,
        "android_api": "android-23",
        "llvm_static_dependency": "4.0.1",
    },
    "cmake_flags": {
        "BUILD_ANDROID": "On",
        "ANDROID_ABI": "arm64-v8a",
        "ANDROID_PLATFORM": "android-23",
        "ANDROID_STL": "c++_static",
        "USE_INTERCEPTOR_LIB": "On",
        "CMAKE_BUILD_TYPE": "RelWithDebInfo",
        "STRIP_ANDROID_LIBRARY": "Off",
    },
    "container": {
        "platform": subprocess.run(["uname", "-m"], capture_output=True, text=True).stdout.strip(),
        "os": open("/etc/os-release").read().strip(),
    },
    "build_time": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "artifacts": [artifact(full, "libVkLayer_GLES_RenderDoc.so"),
                  artifact(stripped, "libVkLayer_GLES_RenderDoc.stripped.so")],
}
if patch_sha:
    record["parasite_patch"] = {"file": os.path.basename(patch), "sha256": patch_sha}
record["deployment"] = {
    "file": "libVkLayer_GLES_RenderDoc.so",
    "source_artifact": "libVkLayer_GLES_RenderDoc.stripped.so",
    "sha256": record["artifacts"][1]["sha256"],
}

with open(os.path.join(os.path.dirname(out), "BUILD_INFO.json"), "w", encoding="utf-8") as f:
    json.dump(record, f, ensure_ascii=False, indent=2)
    f.write("\n")

print("full     :", record["artifacts"][0]["size"], record["artifacts"][0]["sha256"])
print("stripped :", record["artifacts"][1]["size"], record["artifacts"][1]["sha256"])
print("build_id :", record["artifacts"][1]["build_id"])
PY

ls -lh "$OUT" "$EXPORT/BUILD_INFO.json"

if [ "$INSTALL_WITHIN_REPO" = 1 ]; then
  cp "$OUT/libVkLayer_GLES_RenderDoc.stripped.so" "$REPO/tools/libVkLayer_GLES_RenderDoc_patched.so"
  cp "$EXPORT/BUILD_INFO.json" "$REPO/tools/BUILD_INFO.json"
  echo
  echo "installed into $REPO/tools"
  echo "  next: bash scripts/build_module_zip.sh"
fi
