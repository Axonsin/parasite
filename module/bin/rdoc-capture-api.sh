#!/system/bin/sh
cmd_capture() {
  _op=$1; shift
  case "$_op" in
    sync-start|sync-status|index)
      "$MODDIR/bin/rdoc-control" --call "$DATADIR" capture "$_op" "$@" ;;
    list) catalog_json ;;
    show)
      capture_path "$1" >/dev/null || return 1
      catalog_read "$1" existing || return 1
      catalog_entry_json
      printf '\n' ;;
    path) capture_path "$1" ;;
    cleanup)
      _cleanup_now=$(date +%s)
      for _cleanup_dir in "$DATADIR/export-jobs"/*; do
        [ -f "$_cleanup_dir/state.json" ] || continue
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(done|error|cancelled)"' "$_cleanup_dir/state.json" || continue
        [ "$((_cleanup_now - $(stat -c %Y "$_cleanup_dir/state.json")))" -gt 604800 ] || continue
        pid_record_alive "$_cleanup_dir/worker.pid" rdoc-export-worker.sh && continue
        _cleanup_id=$(basename "$_cleanup_dir")
        _cleanup_app=/data/user/0/com.rdcparasite.console/files/captures/exports/$_cleanup_id.json
        if [ -f "$_cleanup_app" ] && ! grep -Eq '"state"[[:space:]]*:[[:space:]]*"(done|error|cancelled)"' "$_cleanup_app"; then continue; fi
        rm -rf "$_cleanup_dir" || return 1
      done ;;
    sync)
      if [ "$RDOC_BACKGROUND_MAINTENANCE" != 1 ] && pid_record_alive "$DATADIR/realtime.pid" rdoc-control; then
        _sync_start=$("$MODDIR/bin/rdoc-control" --call "$DATADIR" capture sync-start) || return 1
        _sync_task=$(printf '%s' "$_sync_start" | sed -n 's/.*"request_id":"\([a-zA-Z0-9-]*\)".*/\1/p')
        [ -n "$_sync_task" ] || { printf '%s\n' "$_sync_start"; return 1; }
        _sync_wait=0
        # The app-side caller times out after 30s; polling far past that only burns
        # a forked rdoc-control per round with nobody left to read the answer.
        while [ "$_sync_wait" -lt 250 ]; do
          _sync_result=$("$MODDIR/bin/rdoc-control" --call "$DATADIR" capture sync-status "$_sync_task")
          case "$_sync_result" in
            *'"state":"done"'*) return 0 ;;
            *'"state":"error"'*) printf '%s\n' "$_sync_result"; return 1 ;;
          esac
          _sync_wait=$((_sync_wait+1)); sleep 0.2
        done
        printf '后台同步结果未确认，请查询 capture sync-status %s；未重复提交\n' "$_sync_task"; return 1
      fi
      catalog_sync ;;
    delete-all)
      case "$1" in --all) _delpkg= ;; *) valid_package "$1" || return 1; _delpkg=$1 ;; esac
      catalog_sync || return 1
      _deleted=''; _failed=''; _ds=''; _fs=''; _drc=0
      for _dm in "$INDEX"/*.meta; do
        [ -f "$_dm" ] || continue
        catalog_read "$(basename "$_dm" .meta)" || continue
        [ -z "$_delpkg" ] || [ "$CPKG" = "$_delpkg" ] || continue
        [ -f "$CPATH" ] && [ "$(capture_signature "$CPATH")" = "$CSIG" ] || continue
        if capture_pin "$CID" 2>/dev/null && rm -f "$CPATH"; then
          _deleted="$_deleted$_ds\"$CID\""; _ds=,
        else _failed="$_failed$_fs\"$CID\""; _fs=,; _drc=1; fi
        exec 7>&-
      done
      printf '{"deleted":[%s],"failed":[%s]}\n' "$_deleted" "$_failed"
      return "$_drc" ;;
    delete)
      _source=$(capture_path "$1") || return 1
      capture_pin "$1" || return 1
      rm -f "$_source" && echo "deleted $1" ;;
    thumbnail)
      _source=$(capture_path "$1") || return 1
      app_output "$2" || { echo 'invalid app output'; return 1; }
      capture_pin "$1" || return 1
      LD_LIBRARY_PATH="$MODDIR/tools" "$MODDIR/bin/rdoc-capture" thumbnail "$_source" "$2" ;;
    export)
      [ "$#" -eq 1 ] || { echo 'usage: capture export CAPTURE_ID'; return 1; }
      _source=$(capture_path "$1") || return 1
      catalog_read "$1" || return 1
      _public_root=/sdcard/Download/RDCParasite
      mkdir -p "$_public_root" || return 1
      [ -d "$_public_root" ] && [ ! -L "$_public_root" ] || { echo 'ERROR: export_dir_invalid'; return 1; }
      _public_output=$_public_root/$CNAME
      [ ! -L "$_public_output" ] || { echo 'ERROR: export_exists'; return 1; }
      if [ -e "$_public_output" ]; then
        _public_output=$_public_root/${CNAME%.rdc}--$CID.rdc
      fi
      [ ! -e "$_public_output" ] && [ ! -L "$_public_output" ] || { echo 'ERROR: export_exists'; return 1; }
      _id=$(cat /proc/sys/kernel/random/uuid) || return 1
      case "$_id" in ''|*[!a-f0-9-]*) return 1 ;; esac
      _public_base=$(basename "$_public_output")
      _public_part=$_public_root/.$_public_base.$_id.part
      [ ! -e "$_public_part" ] && [ ! -L "$_public_part" ] || { echo 'ERROR: export_temp_exists'; return 1; }
      capture_pin "$1" || return 1
      catalog_read "$1" || return 1
      _source=$(capture_path "$1") || return 1
      _size=$(stat -c %s "$_source") || return 1
      case "$_size" in ''|*[!0-9]*) echo 'invalid source size'; return 1 ;; esac
      _dir=$DATADIR/export-jobs/$_id
      mkdir -p "$DATADIR/export-jobs" && mkdir "$_dir" || return 1
      printf '%s\n' "$1" > "$_dir/capture_id"
      printf '{"state":"copying","bytes":0,"total":%s,"path":"%s"}\n' "$_size" "$(json_escape "$_public_output")" > "$_dir/state.tmp" && mv "$_dir/state.tmp" "$_dir/state.json" || return 1
      nohup sh "$MODDIR/bin/rdoc-export-worker.sh" "$MODDIR" "$_source" "$_public_part" "$_dir" "$CSIG" "$_public_output" 6>&- 7>&7 8>&- 9>&- >"$_dir/worker.log" 2>&1 &
      _wp=$!; printf '%s %s\n' "$_wp" "$(process_start "$_wp")" > "$_dir/worker.pid"
      exec 7>&-
      printf '{"job":"%s","output":"%s"}\n' "$_id" "$(json_escape "$_public_output")" ;;
    export-start)
      _source=$(capture_path "$1") || return 1
      app_output "$2" || return 1
      _id=$3
      case "$_id" in ''|*[!a-f0-9-]*) return 1 ;; esac
      _dir=$DATADIR/export-jobs/$_id
      if [ -f "$_dir/state.json" ]; then printf '{"job":"%s"}\n' "$_id"; return 0; fi
      capture_pin "$1" || return 1
      catalog_read "$1" || return 1
      _source=$(capture_path "$1") || return 1
      _size=$(stat -c %s "$_source") || return 1
      case "$_size" in ''|*[!0-9]*) echo 'invalid source size'; return 1 ;; esac
      mkdir -p "$_dir" || return 1
      printf '%s\n' "$1" > "$_dir/capture_id"
      printf '{"state":"copying","bytes":0,"total":%s}\n' "$_size" > "$_dir/state.tmp" && mv "$_dir/state.tmp" "$_dir/state.json" || return 1
      nohup sh "$MODDIR/bin/rdoc-export-worker.sh" "$MODDIR" "$_source" "$2" "$_dir" "$CSIG" 6>&- 7>&7 8>&- 9>&- >"$_dir/worker.log" 2>&1 &
      _wp=$!; printf '%s %s\n' "$_wp" "$(process_start "$_wp")" > "$_dir/worker.pid"
      exec 7>&-
      printf '{"job":"%s"}\n' "$_id" ;;
    export-status)
      case "$1" in ''|*[!a-f0-9-]*) return 1 ;; esac
      _dir=$DATADIR/export-jobs/$1
      [ -f "$_dir/state.json" ] || return 1
      if grep -q '"state":"copying"' "$_dir/state.json" && [ -f "$_dir/worker.pid" ] && ! pid_record_alive "$_dir/worker.pid" rdoc-export-worker.sh; then
        # pid_record_alive leaves the verified identity in _rp_pid/_rp_start
        if pid_record_alive "$_dir/copy.pid" rdoc-capture; then stop_process_tree "$_rp_pid" "$_rp_start"; fi
        # The worker publishes its terminal state atomically before exiting, so
        # re-read here: a job that finished between the two checks must not be
        # overwritten with "export worker stopped".
        if grep -q '"state":"copying"' "$_dir/state.json"; then
          printf '{"state":"error","bytes":0,"total":0,"code":-1,"error":"export worker stopped"}\n' > "$_dir/state.tmp"
          mv "$_dir/state.tmp" "$_dir/state.json"
        fi
      fi
      if grep -q '"state":"copying"' "$_dir/state.json" && [ -f "$_dir/progress.json" ]; then cat "$_dir/progress.json"; else cat "$_dir/state.json"; fi ;;
    export-cancel)
      case "$1" in ''|*[!a-f0-9-]*) return 1 ;; esac
      [ -d "$DATADIR/export-jobs/$1" ] || return 1
      touch "$DATADIR/export-jobs/$1/cancel"; echo cancelled ;;
    *) echo 'API 4: capture list|show ID|path ID|sync|delete ID|delete-all --all|thumbnail ID OUTPUT|export ID|export-start ID OUTPUT JOB|export-status JOB|export-cancel JOB'; return 1 ;;
  esac
}
