#!/bin/bash
# One full NTE capture round: deploy layer -> launch game -> enter -> trigger capture -> pull -> verdict.
#
# usage: bash round.sh [so_path]
#   so_path defaults to ../tools/libVkLayer_GLES_RenderDoc_patched.so (may be a unix or windows path).
#
# Env knobs:
#   PKG / ACTIVITY      target package and launch activity
#   TAP_X / TAP_Y       coordinate of the "enter game" button (defaults: 3040x1904 landscape)
#   START_WAIT/ENTER_WAIT  seconds to wait after launch / after the tap (default 60 / 45)
#   PULL=0              skip pulling the capture file off the device
#   LOG                 logcat dump path (default ../local/verify_run.log)
#
# Always finish a round with cleanup_nte.ps1 (device props + layer .so removed).
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LOCAL="$REPO/local"
mkdir -p "$LOCAL"
LOG="${LOG:-$LOCAL/verify_run.log}"
export MSYS_NO_PATHCONV=1

PKG="${PKG:-com.hottagames.yh.laohu}"
ACTIVITY="${ACTIVITY:-com.epicgames.ue.LaunchActivity}"
TAP_X="${TAP_X:-1519}"   # "进入游戏" button, screen 3040x1904 landscape
TAP_Y="${TAP_Y:-1566}"
START_WAIT="${START_WAIT:-60}"
ENTER_WAIT="${ENTER_WAIT:-45}"
PULL="${PULL:-1}"

# anything handed to powershell.exe / python.exe / adb.exe needs a windows path
win() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else echo "$1"; fi; }

SO="${1:-$HERE/../tools/libVkLayer_GLES_RenderDoc_patched.so}"
if [ ! -f "$SO" ]; then echo "MISSING layer so: $SO"; exit 1; fi

echo "== 0. layer so =="
ls -la "$SO"

echo "== 1. force-stop game =="
adb shell "am force-stop $PKG" 2>&1 | head -2

echo "== 2. deploy (setup_nte.ps1) =="
powershell.exe -NoProfile -ExecutionPolicy Bypass \
  -File "$(win "$HERE/setup_nte.ps1")" -SoPath "$(win "$SO")" 2>&1 | tail -8

echo "== 3. clear logcat + start recorder =="
adb logcat -c
rm -f "$LOG"
adb logcat -v threadtime > "$LOG" &
LOGPID=$!
echo "   logcat pid=$LOGPID -> $LOG"

echo "== 4. start game (wait ${START_WAIT}s) =="
adb shell "am start -n $PKG/$ACTIVITY" 2>&1 | head -2
sleep "$START_WAIT"

echo "== 5. tap enter-game (wait ${ENTER_WAIT}s) =="
adb shell input tap "$TAP_X" "$TAP_Y"
sleep "$ENTER_WAIT"

echo "== 6. pid + target control ident =="
adb shell "su -c 'pidof $PKG'"
IDENT=$(grep -a -m1 "Listening for target control on" "$LOG" | grep -oE "[0-9]+$" | tail -1)
echo "   ident=${IDENT:-38920}"
echo "${IDENT:-38920}" > "$LOCAL/last_ident.txt"

echo "== 7. trigger capture =="
OUT=$(python "$(win "$HERE/capture_nte.py")" "${IDENT:-38920}" 2>&1)
echo "$OUT" | tail -14
DEVPATH=$(echo "$OUT" | grep -oE "^DEVPATH=.*" | cut -d= -f2-)

echo "== 8. survival check =="
adb shell "su -c 'pidof $PKG'" || echo "   PROCESS GONE"

kill $LOGPID 2>/dev/null

LOCALRDC=""
if [ "$PULL" = "1" ] && [ -n "$DEVPATH" ]; then
  echo "== 9. pull capture =="
  adb pull "$DEVPATH" "$(win "$LOCAL")" 2>&1 | tail -2
  LOCALRDC="$LOCAL/$(basename "$DEVPATH")"
fi

echo "== 10. verdict (logcat) =="
bash "$HERE/vkcheck.sh" "$LOG"

if [ -n "$LOCALRDC" ]; then
  echo
  echo "== 11. verdict (capture file) =="
  python "$(win "$HERE/verify_rdc.py")" "$(win "$LOCALRDC")" 2>&1 | tail -15
fi

echo
echo "== 12. renderdoc internal log on device =="
adb shell "su -c 'ls -t /sdcard/Android/media/$PKG/files/RenderDoc/ | head -3'"
echo
echo "done. restore the device now:"
echo "  powershell -File \"$(win "$HERE/cleanup_nte.ps1")\""
