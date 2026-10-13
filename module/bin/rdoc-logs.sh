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

# The app-visible dir when creatable, else the root-only fallback (storage windows).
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
