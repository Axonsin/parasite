#!/system/bin/sh
# API 3 file operations. Sourced by rdoc.sh; worker mode is also run as a separate process.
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
  # any package is allowed: the timeline lists captures of targets that were
  # removed from config later, and their delete / thumbnail / export must work
  valid_package "$1" >/dev/null || return 1
  case "$2" in media|data) ;; *) return 1 ;; esac
  case "$3" in ''|*/*|*..*) return 1 ;; *.rdc) ;; *) return 1 ;; esac
  # a collected capture lives in the console's own media folder; check it first so delete,
  # thumbnail and export keep resolving after collection moved the file out of the game folder
  if [ -f "$COLLECT_DIR/$3" ]; then echo "$COLLECT_DIR/$3"; return 0; fi
  printf '/sdcard/Android/%s/%s/files/RenderDoc/%s\n' "$2" "$1" "$3"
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
  _co_src=$1
  _co_name=$(basename "$_co_src")
  # same name twice (a stale copy left behind by an interrupted pass): keep the newer one
  if [ -f "$COLLECT_LOWER/$_co_name" ]; then
    _co_dst=$COLLECT_LOWER/$_co_name
  elif [ -f "$COLLECT_DIR/$_co_name" ]; then
    _co_dst=$COLLECT_DIR/$_co_name
  else
    _co_dst=""
  fi
  if [ -n "$_co_dst" ]; then
    _co_new=$(stat -c %Y "$_co_src" 2>/dev/null || echo 0)
    _co_old=$(stat -c %Y "$_co_dst" 2>/dev/null || echo 0)
    if [ "$_co_new" -gt "$_co_old" ]; then
      rm -f "$_co_dst"
    else
      rm -f "$_co_src" && echo "COLLECT duplicate $_co_name removed"
      return 0
    fi
  fi
  # fresh move: prefer the lower-fs rename (instant, independent of the FUSE view), fall back
  # to moving the reported path itself; never leave the capture missing on a failed rename
  _co_low=$(printf '%s' "$_co_src" | sed 's|^/sdcard/|/data/media/0/|')
  if [ -n "$_co_dst" ]; then
    _co_tgt=$_co_dst
  elif [ -f "$_co_low" ]; then
    [ -d "$COLLECT_LOWER" ] || mkdir -p "$COLLECT_LOWER" 2>/dev/null
    _co_tgt=$COLLECT_LOWER/$_co_name
  else
    mkdir -p "$COLLECT_DIR" 2>/dev/null
    _co_tgt=$COLLECT_DIR/$_co_name
  fi
  if mv "$_co_low" "$_co_tgt" 2>/dev/null || mv "$_co_src" "$_co_tgt" 2>/dev/null; then
    echo "COLLECT $COLLECT_DIR/$_co_name"
    return 0
  fi
  echo "COLLECT failed $_co_name (left in place)"
  return 1
}

# collect_pending [quick|full] [budget_s]
#   quick: only touches captures older than a minute (no sleeping) - safe to run from status
#     and the agent sweep, and unable to race the trigger's "a new capture appeared" check.
#   full: also waits (up to budget seconds) for a young capture's size to settle, then moves it.
collect_pending() {
  [ "$COLLECT" = 1 ] || return 0
  _cp_mode=${1:-quick}
  _cp_budget=${2:-30}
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
          while [ "$_cp_t" -lt "$_cp_budget" ]; do
            sleep 1
            _cp_t=$((_cp_t + 1))
            _cp_s2=$(stat -c %s "$f" 2>/dev/null) || break
            if [ "$_cp_s2" = "$_cp_s1" ]; then _cp_stable=1; break; fi
            _cp_s1=$_cp_s2
          done
          if [ "$_cp_stable" != 1 ]; then
            echo "COLLECT pending $(basename "$f")"
            continue
          fi
        fi
        _collect_one "$f" && _cp_moved=$((_cp_moved + 1))
      done
    done
  done
  if [ "$_cp_moved" -gt 0 ]; then
    # best-effort: let MediaStore notice the files that appeared in the console's media folder
    content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
  fi
  [ "$_cp_moved" -gt 0 ]
}

cmd_collect() {
  case "$1" in
    ''|full) collect_pending full "${2:-$COLLECT_WAIT}" ;;
    quick) collect_pending quick ;;
    *) echo 'usage: rdoc.sh collect [full|quick] [budget_s]'; return 1 ;;
  esac
}

cmd_import_layer() {
  armed_any && { echo '请先解除武装再导入'; return 1; }
  [ -f "$1" ] || { echo '层文件不存在'; return 1; }
  _tool=$MODDIR/bin/rdoc-capture
  [ -x "$_tool" ] || { echo '缺少 rdoc-capture，请更新模块'; return 1; }
  _dest=$(so_path)
  cp "$1" "$_dest.import" || return 1
  if ! LD_LIBRARY_PATH="$MODDIR/tools" "$_tool" check-layer "$_dest.import"; then
    rm -f "$_dest.import"; return 1
  fi
  chmod 644 "$_dest.import"
  cp -p "$_dest" "$_dest.backup" || { rm -f "$_dest.import"; return 1; }
  mv -f "$_dest.import" "$_dest" || return 1
  sha256sum "$_dest"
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
    echo '== agent =='; tail -100 "$DATADIR/agent.log"
    echo '== layer log =='; cmd_log 300
  } > "$_out" || return 1
  echo "$_out"
}
cmd_capture() {
  _op=$1; shift
  case "$_op" in
    delete-all)
      # not restricted to configured targets: the console lists captures of
      # targets removed from config later and must still be able to clear them
      valid_package "$1" || return 1
      exports_running && { echo '导出期间不能删除'; return 1; }
      TARGETS=$1; cmd_delete all ;;
    delete)
      _source=$(capture_path "$1" "$2" "$3") || return 1
      exports_running && { echo '导出期间不能删除'; return 1; }
      [ -f "$_source" ] || { echo '产物不存在'; return 1; }
      rm -f "$_source" && echo "deleted $3" ;;
    thumbnail)
      _source=$(capture_path "$1" "$2" "$3") || return 1
      app_output "$4" || { echo 'invalid app output'; return 1; }
      LD_LIBRARY_PATH="$MODDIR/tools" "$MODDIR/bin/rdoc-capture" thumbnail "$_source" "$4" ;;
    export-start)
      _source=$(capture_path "$1" "$2" "$3") || return 1
      [ -f "$_source" ] || return 1
      app_output "$4" || return 1
      _id=${5:-$(date +%s)-$$}
      case "$_id" in ''|*[!a-f0-9-]*) return 1 ;; esac
      _dir=$DATADIR/export-jobs/$_id
      # App persists this ID before submitting. Recovery repeats are idempotent.
      if [ -f "$_dir/state.json" ]; then printf '{"job":"%s"}\n' "$_id"; return 0; fi
      mkdir -p "$_dir"
      printf '{"state":"copying","bytes":0,"total":%s}\n' "$(stat -c %s "$_source")" > "$_dir/state.json"
      nohup sh "$MODDIR/bin/rdoc-files.sh" --worker "$MODDIR" "$_source" "$4" "$_dir" >/dev/null 2>&1 &
      echo $! > "$_dir/worker.pid"
      printf '{"job":"%s"}\n' "$_id" ;;
    export-status)
      case "$1" in ''|*[!a-f0-9-]*) return 1 ;; esac
      _dir=$DATADIR/export-jobs/$1
      [ -f "$_dir/state.json" ] || return 1
      if grep -q '"state":"copying"' "$_dir/state.json" &&
         [ -f "$_dir/worker.pid" ] && ! kill -0 "$(cat "$_dir/worker.pid")" 2>/dev/null; then
        printf '{"state":"error","code":-1,"error":"export worker stopped"}\n' > "$_dir/state.tmp"
        mv "$_dir/state.tmp" "$_dir/state.json"
      fi
      if grep -q '"state":"copying"' "$_dir/state.json" && [ -f "$_dir/progress.json" ]; then
        cat "$_dir/progress.json"
      else cat "$_dir/state.json"; fi ;;
    export-cancel)
      case "$1" in ''|*[!a-f0-9-]*) return 1 ;; esac
      [ -d "$DATADIR/export-jobs/$1" ] || return 1
      touch "$DATADIR/export-jobs/$1/cancel"; echo cancelled ;;
    *) echo 'capture delete|delete-all|thumbnail|export-start|export-status|export-cancel'; return 1 ;;
  esac
}

if [ "$1" = --worker ]; then
  MODDIR=$2; SOURCE=$3; OUTPUT=$4; JOBDIR=$5
  SIZE=$(stat -c %s "$SOURCE")
  BEFORE=$(stat -c '%s:%Y' "$SOURCE")
  LD_LIBRARY_PATH="$MODDIR/tools" "$MODDIR/bin/rdoc-capture" copy "$SOURCE" "$OUTPUT" "$JOBDIR/progress.json" "$JOBDIR/cancel" > "$JOBDIR/copy.log" 2>&1
  CODE=$?
  STATE=error; HASH=""
  if [ "$CODE" = 0 ]; then
    HASH=$(sha256sum "$SOURCE" | cut -d' ' -f1)
    COPYHASH=$(sha256sum "$OUTPUT" | cut -d' ' -f1)
    AFTER=$(stat -c '%s:%Y' "$SOURCE")
    if [ "$HASH" = "$COPYHASH" ] && [ "$BEFORE" = "$AFTER" ]; then STATE=done; else HASH=""; fi
  fi
  [ ! -f "$JOBDIR/cancel" ] || STATE=cancelled
  printf '{"state":"%s","bytes":%s,"total":%s,"sha256":"%s","code":%s}\n' "$STATE" "$SIZE" "$SIZE" "$HASH" "$CODE" > "$JOBDIR/state.tmp"
  mv "$JOBDIR/state.tmp" "$JOBDIR/state.json"
  exit 0
fi
