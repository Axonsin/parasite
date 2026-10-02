#!/usr/bin/env bash
set -euo pipefail
mkdir -p /work/downloads /export/logs
cd /work/downloads
fetch() {
  local name=$1 url=$2
  if [ ! -s "$name" ]; then
    local success=0
    for attempt in 1 2 3 4 5; do
      if curl --fail --location --retry 3 --retry-delay 3 "$url" -o "$name.partial"; then
        success=1; break
      fi
      sleep 3
    done
    [ "$success" = 1 ] || return 1
    mv "$name.partial" "$name"
  fi
}
fetch android-ndk-r16b-linux-x86_64.zip https://dl.google.com/android/repository/android-ndk-r16b-linux-x86_64.zip
fetch sdk-tools-linux-3859397.zip https://dl.google.com/android/repository/sdk-tools-linux-3859397.zip
fetch cmake-3.25.3-linux-x86_64.tar.gz https://github.com/Kitware/CMake/releases/download/v3.25.3/cmake-3.25.3-linux-x86_64.tar.gz
fetch cmake-3.25.3-SHA-256.txt https://github.com/Kitware/CMake/releases/download/v3.25.3/cmake-3.25.3-SHA-256.txt
fetch llvm-4.0.1.src.tar.xz https://releases.llvm.org/4.0.1/llvm-4.0.1.src.tar.xz
grep ' cmake-3.25.3-linux-x86_64.tar.gz$' cmake-3.25.3-SHA-256.txt | sha256sum -c -
sha256sum -c /src/parasite/scripts/lima/downloads.sha256
sha256sum *.zip *.tar.* > /export/DOWNLOAD_SHA256SUMS.txt
[ -d /work/android-ndk-r16b ] || unzip -q android-ndk-r16b-linux-x86_64.zip -d /work
[ -d /work/cmake-3.25.3-linux-x86_64 ] || tar -xf cmake-3.25.3-linux-x86_64.tar.gz -C /work
[ -d /work/llvm-4.0.1.src ] || tar -xf llvm-4.0.1.src.tar.xz -C /work
mkdir -p /work/android-sdk
[ -d /work/android-sdk/tools ] || unzip -q sdk-tools-linux-3859397.zip -d /work/android-sdk
mkdir -p /root/.android
touch /root/.android/repositories.cfg
set +o pipefail
yes | sdkmanager --proxy=http --proxy_host=127.0.0.1 --proxy_port=17897 --licenses > /export/logs/sdk-licenses.log 2>&1
set -o pipefail
sdkmanager --proxy=http --proxy_host=127.0.0.1 --proxy_port=17897 'build-tools;26.0.1' 'platforms;android-23' > /export/logs/sdk-install.log 2>&1
{
  cat /etc/os-release
  dpkg-query -W
  cmake --version
  java -version 2>&1
  python --version 2>&1
  cat /work/android-ndk-r16b/source.properties
  cat /work/android-sdk/tools/source.properties
  cat /work/android-sdk/build-tools/26.0.1/source.properties
  cat /work/android-sdk/platforms/android-23/source.properties
  file /bin/bash /work/android-ndk-r16b/toolchains/llvm/prebuilt/linux-x86_64/bin/clang
  /work/android-ndk-r16b/toolchains/llvm/prebuilt/linux-x86_64/bin/clang --version
} > /export/toolchain-versions.txt
