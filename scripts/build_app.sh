#!/bin/bash
# Build the console APK and stage it next to the other deliverables.
#
# usage: bash scripts/build_app.sh [debug|release]      (default: release)
#
# Release builds are signed with app/android/keystore/rdoc-release.jks, generated on first use and
# kept in the repo on purpose: this APK is only ever sideloaded, and a stable key is what lets a
# newer build install over an older one (a different key forces an uninstall first).
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
APP="$REPO/app"
MODE="${1:-release}"

# the Flutter SDK is not on PATH in a fresh shell; use the one this repo was set up with.
# note: -x is not usable here, flutter.bat is not marked executable for bash
FLUTTER="${FLUTTER:-D:/flutter/bin/flutter.bat}"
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

# ---------------------------------------------------------------- signing
KS_DIR="$APP/android/keystore"
KS="$KS_DIR/rdoc-release.jks"
KS_PROPS="$APP/android/key.properties"
if [ "$MODE" = "release" ]; then
  if [ ! -f "$KS" ]; then
    echo "generating a release keystore at $KS (valid 30 years, self-signed)"
    mkdir -p "$KS_DIR"
    "$JAVA_HOME/bin/keytool" -genkeypair -v -keystore "$KS" -storetype PKCS12 \
      -alias rdoc -keyalg RSA -keysize 2048 -validity 10950 \
      -storepass ***REMOVED*** -keypass ***REMOVED*** \
      -dname "CN=RD Console, OU=personal, O=none, L=none, S=none, C=CN" 2>&1 | tail -3
    cat > "$KS_PROPS" <<EOF
storeFile=../keystore/rdoc-release.jks
storePassword=***REMOVED***
keyAlias=rdoc
keyPassword=***REMOVED***
EOF
  elif [ ! -f "$KS_PROPS" ]; then
    # keystore tracked, password file not: recreate it so a fresh clone builds a real release
    cat > "$KS_PROPS" <<EOF
storeFile=../keystore/rdoc-release.jks
storePassword=***REMOVED***
keyAlias=rdoc
keyPassword=***REMOVED***
EOF
  fi
fi

# ---------------------------------------------------------------- build
cd "$APP"
# pub get on every build: the generated package_config.json records absolute paths, so a moved or
# freshly cloned checkout needs it before the toolchain can resolve anything
"$FLUTTER" pub get >/dev/null
echo "building APK ($MODE)…"
"$FLUTTER" build apk "--$MODE"

SRC="$APP/build/app/outputs/flutter-apk/app-$MODE.apk"
VER="$(grep -a '^version:' pubspec.yaml | awk '{print $2}' | tr -d '\r')"
OUT="$REPO/local/RDCParasite-${VER}-${MODE}.apk"
mkdir -p "$REPO/local"
cp "$SRC" "$OUT"

echo
echo "apk: $OUT"
ls -l "$OUT"
sha256sum "$OUT" 2>/dev/null || true
echo
echo "install:  adb install -r \"$(cygpath -w "$OUT" 2>/dev/null || echo "$OUT")\""
