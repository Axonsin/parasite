#!/system/bin/sh
# Device-local daily logs. An injectable date command is used only by the regression harness.
log_date() { if [ -n "$RDOC_LOG_DATE_COMMAND" ]; then "$RDOC_LOG_DATE_COMMAND" "$1"; else date "$1"; fi; }
daily_log() {
  _dl_kind=$1; shift
  mkdir -p "$DATADIR/logs" || return 1
  _dl_stamp=$(log_date '+%Y-%m-%d %H:%M:%S')
  printf '[%s] %s\n' "$_dl_stamp" "$*" >> "$DATADIR/logs/$_dl_kind-${_dl_stamp%% *}.log"
}
archive_old_logs() {
  mkdir -p "$DATADIR/logs" || return 1
  # Run once under the agent lifetime lock. Original contents/dates are never reconstructed.
  [ ! -f "$DATADIR/logs/legacy-migrated" ] || return 0
  _al_day=$(log_date +%Y-%m-%d)
  for _al_name in agent.log agent.log.1 collect.log; do
    [ ! -f "$DATADIR/$_al_name" ] || mv "$DATADIR/$_al_name" "$DATADIR/logs/legacy-$_al_name-migrated-$_al_day" || return 1
  done
  printf '%s\n' "$_al_day" > "$DATADIR/logs/legacy-migrated"
}
