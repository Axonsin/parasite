#!/system/bin/sh
# API 3 file operations. Sourced by rdoc.sh; worker mode is also run as a separate process.
valid_package() {
  case "$1" in ''|*[!a-zA-Z0-9_.]*) echo 'invalid package'; return 1 ;; esac
}
armed_any() {
  for _target in $TARGETS; do
    _lib=$(app_libdir "$_target")
    [ -n "$_lib" ] && [ -f "$_lib/$SO_FILE" ] && return 0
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
  valid_package "$1" >/dev/null || return 1
  case " $TARGETS " in *" $1 "*) ;; *) echo 'target not configured' >&2; return 1 ;; esac
  case "$2" in media|data) ;; *) return 1 ;; esac
  case "$3" in ''|*/*|*..*) return 1 ;; *.rdc) ;; *) return 1 ;; esac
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
      valid_package "$1" || return 1
      case " $TARGETS " in *" $1 "*) ;; *) return 1 ;; esac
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
