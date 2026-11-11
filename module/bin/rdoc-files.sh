#!/system/bin/sh
# API 4 file operations. Sourced by rdoc.sh; worker mode is also run as a separate process.
valid_package() {
  case "$1" in ''|*[!a-zA-Z0-9_.]*) echo 'invalid package'; return 1 ;; esac
}
armed_any() {
  for _target in $TARGETS; do
    _lib=$(app_libdir "$_target")
    deployed_layer "$_lib" >/dev/null && return 0
  done
  return 1
}
cmd_target_add() {
  valid_package "$1" || return 1
  case " $TARGETS " in *" $1 "*) echo 'already configured'; return 0 ;; esac
  cmd_set targets "${TARGETS:+$TARGETS }$1"
}
cmd_target_use() {
  [ "$#" -eq 1 ] || { echo 'usage: target use PACKAGE'; return 1; }
  valid_package "$1" || return 1
  case " $TARGETS " in *" $1 "*) ;; *) cmd_target_add "$1" || return 1 ;; esac
  cmd_set active_target "$1"
}
cmd_target_remove() {
  valid_package "$1" || return 1
  _list=""
  for _target in $TARGETS; do
    [ "$_target" = "$1" ] || _list="${_list:+$_list }$_target"
  done
  [ -n "$_list" ] || { echo '至少保留一个目标'; return 1; }
  cmd_set targets "$_list"
}
capture_path() {
  capture_resolve "$1"
}
app_output() {
  case "$1" in
    /data/user/0/com.rdcparasite.console/files/captures/*|/data/data/com.rdcparasite.console/files/captures/*)
      [ -f "$1" ] && [ ! -L "$1" ] || return 1
      _resolved=$(readlink -f "$1")
      _base=$(readlink -f /data/user/0/com.rdcparasite.console/files/captures)
      case "$_resolved" in "$_base"/*) return 0 ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}
exports_running() {
  for _job in "$DATADIR"/export-jobs/*/state.json; do
    [ -f "$_job" ] && grep -q '"state":"copying"' "$_job" && return 0
  done
  return 1
}

# ---- capture collection -------------------------------------------------------------------------
# The layer always writes captures into the running game's own RenderDoc folder (scoped storage:
# the game process cannot create files in another package's directory). collect_pending moves
# finished captures into the console app's own media folder, so every game's output lands in one
# place the app can read without permissions. Moves are same-filesystem renames on the lower fs
# (/data/media/0) and are instant regardless of capture size; the FUSE view is the fallback.
# Enumeration keeps scanning the game folders as well, so a capture that fails to move is still
# listed, exportable and deletable - collection never destroys a capture.
COLLECT_DIR=${COLLECT_DIR:-/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc}
COLLECT_LOWER=${COLLECT_LOWER:-/data/media/0/Android/media/com.rdcparasite.console/files/RenderDoc}

# RenderDoc names captures <package>_<date>_<time>_frame<N>.rdc; recover the owning package from
# the name so the console can keep grouping and filtering by game after the file moved. Prints
# nothing when the name does not carry a package-looking prefix.
parse_capture_pkg() {
  _pp=${1%.rdc}
  _pp=$(printf '%s' "$_pp" | sed -E 's/^(.*)_2[0-9]{3}\.[0-9]{2}\.[0-9]{2}_.*/\1/')
  [ "$_pp" = "${1%.rdc}" ] && return 0
  valid_package "$_pp" >/dev/null 2>&1 && printf '%s\n' "$_pp" || true
}

_collect_one() {
  exec 6>"$DATADIR/catalog.lock" || return 1
  lock_fd 6 || { exec 6>&-; return 1; }
  _co_src=$1
  _co_origin=media; case "$1" in */Android/data/*) _co_origin=data ;; esac
  catalog_register "$1" "$pkg" "$_co_origin" source || return 1
  # Pin failure means "skip this file, not moved" - the caller counts only
  # clean moves, so a lock hiccup must not inflate the collected tally.
  capture_pin "$CID" >/dev/null 2>&1 || return 2
  mkdir -p "$COLLECT_DIR" || { exec 7>&-; return 1; }
  CTARGET=$COLLECT_DIR/$CNAME
  [ ! -e "$CTARGET" ] || CTARGET=$COLLECT_DIR/${CNAME%.rdc}--$CID.rdc
  [ ! -e "$CTARGET" ] || { exec 7>&-; return 1; }
  CLOCATION=moving; catalog_write || { exec 7>&-; return 1; }
  _co_low=$(printf '%s' "$CPATH" | sed 's|^/sdcard/|/data/media/0/|')
  _co_lowdest=$COLLECT_LOWER/$(basename "$CTARGET")
  if mv -n "$CPATH" "$CTARGET" 2>/dev/null || { [ -f "$_co_low" ] && mkdir -p "$COLLECT_LOWER" && mv -n "$_co_low" "$_co_lowdest"; }; then
    ! capture_signature "$CPATH" >/dev/null || { exec 7>&-; return 1; }
    CPATH=$CTARGET; CTARGET=; CLOCATION=collected
    CSIG=$(capture_signature "$CPATH") || { exec 7>&-; return 1; }
    catalog_write; _co_rc=$?
    exec 7>&-
    [ "$_co_rc" = 0 ] && echo "COLLECT $CPATH"
    return "$_co_rc"
  fi
  CTARGET=; CLOCATION=source; catalog_write
  exec 7>&-
  return 1
}

# collect_pending [quick|full] [budget_s]
#   quick: only touches captures older than a minute (no sleeping) - used by explicit collection
#     and the agent sweep, and unable to race the trigger's "a new capture appeared" check.
#   full: also waits (up to budget seconds) for a young capture's size to settle, then moves it.
collect_pending() {
  catalog_sync || return 1
  [ "$COLLECT" = 1 ] || return 0
  _cp_mode=${1:-quick}
  _cp_budget=${2:-30}
  case "$_cp_budget" in ''|*[!0-9]*) echo 'invalid collection budget'; return 1 ;; esac
  _cp_left=$_cp_budget
  _cp_moved=0
  _cp_now=$(date +%s)
  for pkg in $TARGETS; do
    for d in /sdcard/Android/media/$pkg/files/RenderDoc /sdcard/Android/data/$pkg/files/RenderDoc; do
      [ -d "$d" ] || continue
      for f in "$d"/*.rdc; do
        [ -f "$f" ] || continue
        _cp_age=$((_cp_now - $(stat -c %Y "$f" 2>/dev/null || echo "$_cp_now")))
        if [ "$_cp_age" -lt 60 ]; then
          [ "$_cp_mode" = full ] || continue
          _cp_s1=$(stat -c %s "$f" 2>/dev/null)
          [ -n "$_cp_s1" ] || continue
          _cp_s2=""
          _cp_stable=0
          _cp_t=0
          while [ "$_cp_t" -lt "$_cp_budget" ] && [ "$_cp_left" -gt 0 ]; do
            sleep 1
            _cp_t=$((_cp_t + 1)); _cp_left=$((_cp_left - 1))
            _cp_s2=$(stat -c %s "$f" 2>/dev/null) || break
            if [ "$_cp_s2" = "$_cp_s1" ]; then _cp_stable=1; break; fi
            _cp_s1=$_cp_s2
          done
          if [ "$_cp_stable" != 1 ]; then
            echo "COLLECT pending $(basename "$f")"
            continue
          fi
        fi
        ( _collect_one "$f" ) && _cp_moved=$((_cp_moved + 1))
      done
    done
  done
  if [ "$_cp_moved" -gt 0 ]; then
    # best-effort: let MediaStore notice the files that appeared in the console's media folder
    content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
  fi
  return 0
}

cmd_collect() {
  case "$1" in
    completed)
      pkg=$2; valid_package "$pkg" || return 1
      _completed=$3
      case "$_completed" in /storage/emulated/0/*) _completed=/sdcard/${_completed#/storage/emulated/0/} ;; esac
      set -- completed "$pkg" "$_completed"
      case "$3" in /sdcard/Android/media/"$pkg"/files/RenderDoc/*.rdc|/sdcard/Android/data/"$pkg"/files/RenderDoc/*.rdc) ;; *) return 1 ;; esac
      [ -f "$3" ] && [ ! -L "$3" ] || return 0
      if [ "$COLLECT" = 1 ]; then
        ( _collect_one "$3" ); _completed_rc=$?
        [ "$_completed_rc" != 0 ] || content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
        return "$_completed_rc"
      fi
      exec 6>"$DATADIR/catalog.lock" && lock_fd 6 || return 1
      catalog_register "$3" "$pkg" media source ;;
    ''|full) collect_pending full "${2:-$COLLECT_WAIT}" ;;
    quick) collect_pending quick ;;
    *) echo 'usage: rdoc.sh collect [full|quick] [budget_s]'; return 1 ;;
  esac
}

# ---- layer log pruning --------------------------------------------------------------------------
# The layer's own session logs (RenderDoc_app_*.log) stay in each game's folder by design:
# compat_status reads the newest one there and the running game holds its fd. They are not
# captures, so collection never moves them - but nothing removed them either, and they pile
# up one per day forever. layer_log_sweep prunes the expired ones. It runs after a successful
# disarm (the game was just force-stopped, so no fd is open) and once at boot; lower-fs paths
# keep it working before the FUSE view is mounted. The newest log per directory is always
# kept: it is the evidence for the session that just ended and the one compat_status reads.
# LAYER_LOG_KEEP is days; 0 disables pruning. Best-effort by contract: never fails the caller.
layer_log_sweep() {
  _ll_deleted=0
  case "$LAYER_LOG_KEEP" in ''|*[!0-9]*) return 0 ;; esac
  [ "$LAYER_LOG_KEEP" -gt 0 ] || return 0
  _ll_limit=$((LAYER_LOG_KEEP * 86400))
  _ll_now=$(date +%s)
  for pkg in $TARGETS $(catalog_packages); do
    valid_package "$pkg" >/dev/null 2>&1 || continue
    for _ll_dir in /data/media/0/Android/media/$pkg/files/RenderDoc /data/media/0/Android/data/$pkg/files/RenderDoc; do
      [ -d "$_ll_dir" ] || continue
      _ll_new=$(ls -1t "$_ll_dir"/RenderDoc_app_*.log 2>/dev/null | head -1)
      [ -n "$_ll_new" ] || continue
      for _ll_file in "$_ll_dir"/RenderDoc_app_*.log; do
        [ -f "$_ll_file" ] && [ ! -L "$_ll_file" ] || continue
        [ "$_ll_file" != "$_ll_new" ] || continue
        # An unreadable mtime means "cannot date it": never delete what we cannot date.
        _ll_mtime=$(stat -c %Y "$_ll_file" 2>/dev/null) || continue
        case "$_ll_mtime" in ''|*[!0-9]*) continue ;; esac
        [ "$((_ll_now - _ll_mtime))" -gt "$_ll_limit" ] || continue
        rm -f "$_ll_file" && _ll_deleted=$((_ll_deleted + 1))
      done
    done
  done
  return 0
}

cmd_layer_logs() {
  layer_log_sweep
  echo "layer logs pruned: $_ll_deleted"
}

cmd_diagnostics() {
  _diag_summary=""
  if [ "$1" = --app-summary-base64 ]; then
    [ "${#2}" -le 87384 ] || { echo 'App 诊断摘要过大'; return 1; }
    case "$2" in ''|*[!A-Za-z0-9+/=]*) echo 'App 诊断摘要编码无效'; return 1 ;; esac
    _diag_summary=$(printf '%s' "$2" | base64 -d 2>/dev/null) || return 1
  fi
  _out=/sdcard/Download/rdoc_diag_$(date +%Y%m%d_%H%M%S).txt
  mkdir -p /sdcard/Download
  {
    if [ -n "$_diag_summary" ]; then
      echo '== app snapshot =='; printf '%s\n' "$_diag_summary"
    fi
    echo '== status =='; cmd_status
    echo '== about =='; cmd_about
    echo '== config =='; cat "$CONF"
    echo '== module =='; cat "$MODDIR/module.prop"
    echo '== daily logs =='
    _diag_day=$(date +%Y-%m-%d)
    _diag_main=$(log_dir)
    for _diag_kind in agent control collect runtime; do
      # A storage-unavailable window sends writers to the fallback dir; read every
      # part of the day that exists, and never read the same file twice.
      for _diag_dir in "$_diag_main" "$DATADIR/logs"; do
        [ "$_diag_dir" = "$DATADIR/logs" ] && [ "$_diag_main" = "$DATADIR/logs" ] && continue
        [ -f "$_diag_dir/$_diag_kind-$_diag_day.log" ] || continue
        echo "-- $_diag_kind ($_diag_dir)"
        tail -100 "$_diag_dir/$_diag_kind-$_diag_day.log" 2>/dev/null
      done
    done
    echo '== layer log =='; cmd_log 300
  } > "$_out" || return 1
  echo "$_out"
}
. "$MODDIR/bin/rdoc-capture-api.sh"
