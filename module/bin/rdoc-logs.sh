#!/system/bin/sh
# Device-local daily logs. An injectable date command is used only by the regression harness.
log_date() { if [ -n "$RDOC_LOG_DATE_COMMAND" ]; then "$RDOC_LOG_DATE_COMMAND" "$1"; else date "$1"; fi; }

# Logs live in the console app's media tree so the app and any file manager can read
# them without root. Writers use the FUSE backing store (/data/media/0) directly: it is
# available as soon as /data is mounted and keeps per-line appends off the FUSE path.
# 0755/0644 are mandatory — MediaProvider can only serve files it is allowed to open.
# RDOC_LOG_DIR overrides the location for the regression harness.
LOG_DIR=${RDOC_LOG_DIR:-/data/media/0/Android/media/com.rdcparasite.console/files/logs}
LOG_DIR_VIEW=/sdcard/Android/media/com.rdcparasite.console/files/logs

# The app-visible dir when creatable, else the legacy root-only dir (storage windows).
log_dir() {
  if mkdir -p "$LOG_DIR" 2>/dev/null; then
    # su sessions can run umask 0027 under the setgid media parent; keep 0755.
    chmod 755 "$LOG_DIR" 2>/dev/null
    printf '%s\n' "$LOG_DIR"
  else
    mkdir -p "$DATADIR/logs" 2>/dev/null
    printf '%s\n' "$DATADIR/logs"
  fi
}

daily_log() {
  _dl_kind=$1; shift
  _dl_dir=$(log_dir)
  _dl_stamp=$(log_date '+%Y-%m-%d %H:%M:%S')
  _dl_file="$_dl_dir/$_dl_kind-${_dl_stamp%% *}.log"
  # Create without truncating (append-mode no-op write), then open up for MediaProvider.
  [ -e "$_dl_file" ] || { : >> "$_dl_file" 2>/dev/null; chmod 644 "$_dl_file" 2>/dev/null; }
  printf '[%s] %s\n' "$_dl_stamp" "$*" >> "$_dl_file"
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

relocate_logs() {
  # One-time move of the pre-0.12 root-only logs into the app-visible dir; the old dir
  # keeps only marker files. mv preserves inodes, so writers holding open fds lose
  # nothing and per-line openers land in the new dir on their next write.
  [ ! -f "$DATADIR/logs/relocated" ] || return 0
  mkdir -p "$DATADIR/logs" || return 1
  mkdir -p "$LOG_DIR" 2>/dev/null || return 1
  for _rl_f in "$DATADIR/logs"/*; do
    case "${_rl_f##*/}" in relocated|legacy-migrated) continue ;; esac
    [ -f "$_rl_f" ] || continue
    chmod 644 "$_rl_f" 2>/dev/null
    mv -f "$_rl_f" "$LOG_DIR/" || return 1
  done
  printf '%s\n' "$(log_date +%Y-%m-%d)" > "$DATADIR/logs/relocated"
}
