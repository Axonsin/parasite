#!/usr/bin/env bash
# Fetch the toolchain inputs for building the Android capture layer on an x86_64 Linux host.
#
# scripts/lima/ is the Apple Silicon path: it runs the Linux x86_64 NDK inside an amd64 container
# under Rosetta. On an x86_64 host the same NDK runs natively, so this variant only needs a plain
# Linux userland (WSL2 is enough). Versions and checksums are shared with the Lima flow through
# scripts/lima/downloads.sha256, so the two paths cannot drift.
#
# usage:
#   bash scripts/wsl/bootstrap.sh
#   PROXY=http://127.0.0.1:7897 bash scripts/wsl/bootstrap.sh   # behind a local proxy
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
WORK="${WORK:-/work}"
EXPORT="${EXPORT:-/export}"
SUMS="$REPO/scripts/lima/downloads.sha256"

if [ -n "${PROXY:-}" ]; then
  export http_proxy="$PROXY" https_proxy="$PROXY" all_proxy="$PROXY"
  export HTTP_PROXY="$PROXY" HTTPS_PROXY="$PROXY" ALL_PROXY="$PROXY"
  echo "proxy: $PROXY"
fi

[ -f "$SUMS" ] || { echo "missing $SUMS" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }
command -v unzip >/dev/null 2>&1 || { echo "unzip is required" >&2; exit 1; }

mkdir -p "$WORK/downloads" "$EXPORT/logs" "$EXPORT/artifacts"
cd "$WORK/downloads"

fetch() {
  local name=$1 url=$2
  [ -s "$name" ] && return 0
  local attempt
  for attempt in 1 2 3 4 5; do
    if curl --fail --location --retry 3 --retry-delay 3 "$url" -o "$name.partial"; then
      mv "$name.partial" "$name"
      return 0
    fi
    sleep 3
  done
  echo "download failed: $url" >&2
  return 1
}

echo "=== downloads"
fetch android-ndk-r16b-linux-x86_64.zip https://dl.google.com/android/repository/android-ndk-r16b-linux-x86_64.zip
fetch sdk-tools-linux-3859397.zip https://dl.google.com/android/repository/sdk-tools-linux-3859397.zip
fetch cmake-3.25.3-linux-x86_64.tar.gz https://github.com/Kitware/CMake/releases/download/v3.25.3/cmake-3.25.3-linux-x86_64.tar.gz
fetch llvm-4.0.1.src.tar.xz https://releases.llvm.org/4.0.1/llvm-4.0.1.src.tar.xz

# the checksum list covers the four inputs above; it is the same file the Lima flow verifies
(cd "$WORK/downloads" && sha256sum -c "$SUMS")

echo "=== extract"
[ -d "$WORK/android-ndk-r16b" ] || unzip -q android-ndk-r16b-linux-x86_64.zip -d "$WORK"
[ -d "$WORK/cmake-3.25.3-linux-x86_64" ] || tar -xf cmake-3.25.3-linux-x86_64.tar.gz -C "$WORK"
[ -d "$WORK/llvm-4.0.1.src" ] || tar -xf llvm-4.0.1.src.tar.xz -C "$WORK"

echo "=== android sdk"
# RenderDoc's configure refuses to start without ANDROID_HOME/build-tools, even when only the
# layer target is built. sdk-tools 26 needs Java 8 to run.
SDK="$WORK/android-sdk"
export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"
export ANDROID_NDK_HOME="$WORK/android-ndk-r16b"
export PATH="$WORK/cmake-3.25.3-linux-x86_64/bin:$PATH"
mkdir -p "$SDK" /root/.android
[ -d "$SDK/tools" ] || unzip -q sdk-tools-linux-3859397.zip -d "$SDK"
touch /root/.android/repositories.cfg

if [ -z "${JAVA_HOME:-}" ]; then
  for candidate in /usr/lib/jvm/java-8-openjdk-amd64 /usr/lib/jvm/java-1.8.0-openjdk-amd64; do
    [ -d "$candidate" ] || continue
    JAVA_HOME="$candidate"
    break
  done
  export JAVA_HOME="${JAVA_HOME:-}"
fi
if [ ! -x "$JAVA_HOME/bin/java" ]; then
  echo "warning: no Java 8 found; sdkmanager may fail. Set JAVA_HOME to a JDK 8 install." >&2
fi

if [ ! -d "$SDK/build-tools/26.0.1" ] || [ ! -d "$SDK/platforms/android-23" ]; then
  SM="$SDK/tools/bin/sdkmanager"
  PROXY_ARGS=""
  if [ -n "${PROXY:-}" ]; then
    host_port=${PROXY#*://}
    PROXY_ARGS="--proxy=http --proxy_host=${host_port%%:*} --proxy_port=${host_port##*:}"
  fi
  # shellcheck disable=SC2086
  yes | "$SM" $PROXY_ARGS --licenses > "$EXPORT/logs/sdk-licenses.log" 2>&1 || true
  # shellcheck disable=SC2086
  "$SM" $PROXY_ARGS 'build-tools;26.0.1' 'platforms;android-23' > "$EXPORT/logs/sdk-install.log" 2>&1 || {
    tail -20 "$EXPORT/logs/sdk-install.log" >&2
    exit 1
  }
fi

echo
echo "bootstrap done"
echo "  work   : $WORK"
echo "  export : $EXPORT"
echo "  next   : RDOC_SRC=<renderdic checkout> bash scripts/wsl/build.sh all"
