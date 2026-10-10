#!/system/bin/sh
# Supervise the realtime broker independently of blocking legacy/diagnostic requests.
MODDIR=$1; DATADIR=$2; APPDIR=$3
. "$MODDIR/bin/rdoc-locks.sh"
exec 8>"$DATADIR/realtime-supervisor.lock" || exit 1
lock_fd 8 || exit 0
_child=''; _birth=''
cleanup() { [ -z "$_child" ] || { stop_process_tree "$_child" "$_birth"; wait "$_child" 2>/dev/null; }; }
trap cleanup EXIT
trap 'exit 130' INT TERM
while [ ! -f "$DATADIR/stopping" ]; do
  "$MODDIR/bin/rdoc-control" --serve "$DATADIR" "$MODDIR" "$APPDIR" 8>&- &
  _child=$!; _birth=$(process_start "$_child")
  wait "$_child"; _child=''
  [ ! -f "$DATADIR/stopping" ] || break
  sleep 0.2
done
