#!/bin/bash
# Build the console APK and stage it next to the other deliverables.
#
# usage: bash scripts/build_app.sh [debug|release]      (default: release)
#
# see docs/guides/BUILD.md for prerequisites, signing and toolchain details.
#
# Release builds use the original keystore and key.properties kept by the maintainer outside git.
# Never generate a replacement key: retaining the release identity permits APK upgrade installs.
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
APP="$REPO/app"
MODE="${1:-release}"

# Check signing before invoking tools or downloading dependencies. Missing files must not silently
# generate a new release identity; restore the originals from the maintainer's private backup instead.
KS="$APP/android/keystore/rdoc-release.jks"
KS_PROPS="$APP/android/key.properties"
if [ "$MODE" = "release" ]; then
  for signing_file in "$KS" "$KS_PROPS"; do
    if [ ! -f "$signing_file" ]; then
      echo "missing original release signing file: $signing_file" >&2
      echo "restore it from the maintainer's private backup; a replacement key cannot upgrade existing installs" >&2
      exit 1
    fi
  done
fi

# the Flutter SDK is not on PATH in a fresh shell; use the one this repo was set up with.
# note: -x is not usable here, flutter.bat is not marked executable for bash
FLUTTER="${FLUTTER:-$REPO/local/toolchain/flutter/bin/flutter.bat}"
if [ ! -f "$FLUTTER" ]; then
  if command -v flutter >/dev/null 2>&1; then
    FLUTTER=flutter
  else
    echo "flutter not found - set FLUTTER=/path/to/flutter/bin/flutter.bat" >&2
    exit 1
  fi
fi

ANDROID_SDK="${ANDROID_HOME:-C:/Users/$USERNAME/AppData/Local/Android/Sdk}"
export ANDROID_HOME="$ANDROID_SDK"
export ANDROID_SDK_ROOT="$ANDROID_SDK"

# ---------------------------------------------------------------- build
cd "$APP"
# pub get on every build: the generated package_config.json records absolute paths, so a moved or
# freshly cloned checkout needs it before the toolchain can resolve anything
"$FLUTTER" pub get >/dev/null
echo "building APK ($MODE)…"
"$FLUTTER" build apk "--$MODE"

SRC="$APP/build/app/outputs/flutter-apk/app-$MODE.apk"
if [ "$MODE" = release ]; then
  OUT="$REPO/local/parasite.apk"
else
  OUT="$REPO/local/parasite-${MODE}.apk"
fi
mkdir -p "$REPO/local"
cp "$SRC" "$OUT"

echo
echo "apk: $OUT"
ls -l "$OUT"
sha256sum "$OUT" 2>/dev/null || true
echo
echo "install:  adb install -r \"$(cygpath -w "$OUT" 2>/dev/null || echo "$OUT")\""
