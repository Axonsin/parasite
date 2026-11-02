#!/system/bin/sh
MODDIR=$1; DATADIR=$2
SCRIPT=${RDOC_SCRIPT:-$MODDIR/bin/rdoc.sh}
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-logs.sh"
exec 8>"$DATADIR/maintenance.lock" || exit 1
lock_fd 8 || exit 0
_run=''; _run_start=''; _index_dirty=0
# How many repair-install package-database backups to keep. See prune_backups.
BACKUP_KEEP=3
cleanup() { [ -z "$_run" ] || { stop_process_tree "$_run" "$_run_start"; wait "$_run" 2>/dev/null; }; }
trap cleanup EXIT
trap 'exit 130' INT TERM
run() {
  RDOC_BACKGROUND_MAINTENANCE=1 sh "$SCRIPT" "$@" 8>&- > "$DATADIR/maintenance-output" 2>&1 &
  _run=$!; _run_start=$(process_start "$_run"); wait "$_run"; _rc=$?; _run=''
  while IFS= read -r _line; do [ -z "$_line" ] || daily_log collect "$_line"; done < "$DATADIR/maintenance-output"
  case "$1:$2" in collect:*)
    [ "$_rc" = 0 ] && _index_dirty=1 ;;
  esac
  return "$_rc"
}
publish_index() {
  [ "$_index_dirty" = 1 ] || return 0
  sh "$SCRIPT" capture list > "$DATADIR/captures-cache.tmp" 8>&- &
  _run=$!; _run_start=$(process_start "$_run"); wait "$_run"; _cache_rc=$?; _run=''
  if [ "$_cache_rc" = 0 ]; then
    mv "$DATADIR/captures-cache.tmp" "$DATADIR/captures-cache.json" || return 1
    _index_dirty=0
  fi
  return "$_cache_rc"
}
# Keeps only the module's own package-database backups.
#
# $DATADIR/backups is shared: repair-install writes packages.xml.bak-<timestamp>
# there (docs/reference/REPAIR_INSTALL.md), and development snapshots — layer copies,
# migration captures — also land in the same directory. This script did not
# create those, so it must not delete them; the glob below is deliberately
# narrow for that reason. Names are machine-generated (no spaces), so word
# splitting the mtime-ordered listing is safe.
prune_backups() {
  [ -d "$DATADIR/backups" ] || return 0
  _pb_kept=0
  for _pb_file in $(ls -1t "$DATADIR/backups"/packages.xml.bak-* 2>/dev/null); do
    _pb_kept=$((_pb_kept + 1))
    [ "$_pb_kept" -le "$BACKUP_KEEP" ] || rm -f "$_pb_file"
  done
  return 0
}
mkdir -p "$DATADIR/capture-events"
_sweep_at=0; _status_at=0; _prune_at=0; _card_at=0
while :; do
  [ ! -f "$DATADIR/stopping" ] || exit 0
  for _event in "$DATADIR/capture-events"/*.event; do
    [ -f "$_event" ] || continue
    { IFS= read -r _pkg; IFS= read -r _path; } < "$_event"
    run collect completed "$_pkg" "$_path" && rm -f "$_event"
  done
  # Batch completed notifications before rebuilding the JSON cache once.
  publish_index
  _now=$(date +%s)
  if [ -f "$DATADIR/sync-request" ] || [ "$((_now-_sweep_at))" -ge 30 ]; then
    _sync_id=$(cat "$DATADIR/sync-request" 2>/dev/null)
    if [ -z "$_sync_id" ] && [ "$_sweep_at" = 0 ] && grep -Eq '"state":"(queued|running)"' "$DATADIR/sync-state.json" 2>/dev/null; then
      _sync_id=$(sed -n 's/.*"request_id":"\([a-zA-Z0-9-]*\)".*/\1/p' "$DATADIR/sync-state.json")
    fi
    [ -n "$_sync_id" ] || _sync_id=periodic-$_now
    rm -f "$DATADIR/sync-request"
    printf '{"state":"running","request_id":"%s","updated_at":%s}\n' "$_sync_id" "$_now" > "$DATADIR/sync-state.tmp"
    mv "$DATADIR/sync-state.tmp" "$DATADIR/sync-state.json"
    # collect quick already performs catalog_sync, including journal recovery.
    # TODO(KERNEL-SCX-FORK-LEAK): avoid duplicate full scans while the device kernel
    # retains scx_pre_fork allocations. Remove the TODO after kernel verification;
    # retain this single-pass scheduling (it is an unconditional efficiency fix).
    run collect quick; _sync_rc=$?
    if [ "$_sync_rc" = 0 ]; then publish_index; _sync_rc=$?; fi
    printf '{"state":"%s","request_id":"%s","updated_at":%s,"code":%s}\n' "$([ "$_sync_rc" = 0 ] && echo done || echo error)" "$_sync_id" "$(date +%s)" "$_sync_rc" > "$DATADIR/sync-state.tmp"
    mkdir -p "$DATADIR/sync-results"
    cp "$DATADIR/sync-state.tmp" "$DATADIR/sync-results/$_sync_id.tmp" && mv "$DATADIR/sync-results/$_sync_id.tmp" "$DATADIR/sync-results/$_sync_id.json"
    mv "$DATADIR/sync-state.tmp" "$DATADIR/sync-state.json"
    run capture cleanup
    _sweep_at=$(date +%s)
  fi
  # Full diagnostic/status is refreshed here, never on the realtime control path.
  if [ "$((_now-_status_at))" -ge 30 ] || [ -f "$DATADIR/status-dirty" ]; then
    rm -f "$DATADIR/status-dirty"
    sh "$SCRIPT" status > "$DATADIR/status-cache.tmp" 8>&- &
    _run=$!; _run_start=$(process_start "$_run"); wait "$_run"; _rc=$?; _run=''
    [ "$_rc" != 0 ] || mv "$DATADIR/status-cache.tmp" "$DATADIR/status-cache.json"
    _status_at=$(date +%s)
  fi
  # Refresh the module card only when the health/attach text changes. This catches
  # disable/layer/target changes while the agent is still alive.
  if [ "$((_now-_card_at))" -ge 30 ]; then
    sh "$SCRIPT" card >/dev/null 2>&1 8>&-
    _card_at=$(date +%s)
  fi
  # Reclaim repair-install package-database backups. They are written only during
  # a repair, so this runs rarely and cheaply; the throttle keeps the 1s loop from
  # stat-ing the directory every pass.
  if [ "$((_now-_prune_at))" -ge 300 ]; then
    prune_backups
    _prune_at=$(date +%s)
  fi
  sleep 1
done
