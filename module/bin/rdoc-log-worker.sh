#!/system/bin/sh
MODDIR=$1; DATADIR=$2
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-logs.sh"
exec 8>"$DATADIR/logcat.lock" || exit 1
lock_fd 8 || exit 0
_logcat=''; _writer=''; _egl=''
cleanup() {
  [ -z "$_logcat" ] || kill "$_logcat" 2>/dev/null
  [ -z "$_egl" ] || kill "$_egl" 2>/dev/null
  [ -z "$_writer" ] || kill "$_writer" 2>/dev/null
  wait 2>/dev/null
  rm -f "$DATADIR/runtime-log.fifo"
}
trap cleanup EXIT
trap 'exit 130' TERM INT
rm -f "$DATADIR/runtime-log.fifo"
mkfifo -m 600 "$DATADIR/runtime-log.fifo" || exit 1
"$MODDIR/bin/rdoc-control" --log-stream "$DATADIR" < "$DATADIR/runtime-log.fifo" &
_writer=$!
# Begin at the newest entry, then stream. Never re-scan the full logcat ring.
logcat -v threadtime -T 1 > "$DATADIR/runtime-log.fifo" 2>/dev/null &
_logcat=$!
# Loader-side layer discovery (libEGL "Debug layer list / GLES layer found / Failed to load
# layer") is the other half of frida triage: the in-process ParasiteFrida line says the
# bootstrap ran, these lines say whether the loader even tried. The C filter only keeps
# Parasite/RenderDoc substrings, so this sidecar collects the layer-related libEGL lines.
logcat -v threadtime -T 1 -s libEGL:I 2>/dev/null | while IFS= read -r _egl_line; do
  case "$_egl_line" in *layer*|*Layer*) daily_log runtime "$_egl_line" ;; esac
done &
_egl=$!
wait "$_writer"
