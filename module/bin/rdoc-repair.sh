# ---- repair-install: replace a Play streamed (incremental-fs) install with a full one ---------
# incremental-fs rejects file creation even for root, so arm's layer copy cannot land in the
# app's lib dir. The durable fix is re-feeding the same APKs through a pm install session,
# which materialises a normal directory. PairIP apps additionally kill themselves at launch
# when the recorded installer is not com.android.vending, so after such a reinstall the
# installer attribution is restored from a packages.xml edit made while the framework is
# stopped (backup kept under $DATADIR/backups). See docs/REPAIR_INSTALL.md.

REPAIR_JOBS=$DATADIR/repair-jobs
REPAIR_TMP=$DATADIR/repair-tmp
REPAIR_STORE=com.android.vending
REPAIR_PROBE_CACHE=$DATADIR/install-probe.cache

# longest mount-point prefix of <dir> wins; echo the fstype (empty when nothing matched)
install_mount_type() {
  _imt_dir=$1
  _imt_type=""; _imt_best=0
  while read -r _imt_dev _imt_mnt _imt_fstype _imt_rest; do
    case "$_imt_dir" in "$_imt_mnt"|$_imt_mnt/*)
      _imt_len=${#_imt_mnt}
      [ "$_imt_len" -gt "$_imt_best" ] && { _imt_best=$_imt_len; _imt_type=$_imt_fstype; } ;;
    esac
  done < /proc/mounts
  echo "$_imt_type"
}

# probe one target; sets REPAIR_FS / REPAIR_INSTALLER / REPAIR_PAIRIP / REPAIR_PAIRIP_UNKNOWN.
# <libdir> may be empty (then pm path is consulted). REPAIR_FS: none|normal|incremental-fs.
# Results are cached per pkg+apk size+mtime so the frequent status call does not rescan every
# APK; repair-start passes <no_cache>=1 to always decide on a fresh probe.
repair_pkg_state() {
  _rps_pkg=$1; _rps_libdir=$2; _rps_nocache=${3:-}
  REPAIR_FS=none; REPAIR_INSTALLER=none; REPAIR_PAIRIP=0; REPAIR_PAIRIP_UNKNOWN=0
  if [ -z "$_rps_libdir" ]; then
    _rps_libdir=$(app_libdir "$_rps_pkg" 2>/dev/null)
    [ -n "$_rps_libdir" ] || return 1
  fi
  _rps_fs=$(install_mount_type "$_rps_libdir")
  case "$_rps_fs" in
    incremental*) REPAIR_FS=$_rps_fs ;;
    *) REPAIR_FS=normal ;;
  esac
  # base.apk lives two levels above lib/arm64; stat pairs as the cache identity because a
  # reinstall changes the app dir and an update changes size/mtime
  _rps_apk="$(dirname "$_rps_libdir")/../base.apk"
  _rps_stat=$(stat -c '%s:%Y' "$_rps_apk" 2>/dev/null)
  _rps_key="$_rps_pkg:$_rps_stat"
  if [ -z "$_rps_nocache" ] && [ -n "$_rps_key" ] && [ -f "$REPAIR_PROBE_CACHE" ]; then
    # mksh treats "|" as a pattern metachar in ${var%%..}, so never split with it — extract by line
    _rps_hit=$(awk -F'|' -v k="$_rps_key" '$1 == k {printf "%s\n%s\n%s\n", $2, $3, $4; exit}' "$REPAIR_PROBE_CACHE" 2>/dev/null)
    if [ -n "$_rps_hit" ]; then
      REPAIR_FS=$(printf '%s\n' "$_rps_hit" | sed -n 1p)
      REPAIR_INSTALLER=$(printf '%s\n' "$_rps_hit" | sed -n 2p)
      REPAIR_PAIRIP=$(printf '%s\n' "$_rps_hit" | sed -n 3p)
      return 0
    fi
  fi
  _rps_line=$(pm list packages -i "$_rps_pkg" 2>/dev/null | tr -d '\r' | head -1)
  _rps_inst=$(printf '%s' "$_rps_line" | sed -n 's/.*installer=//p')
  [ -n "$_rps_inst" ] || _rps_inst=none
  REPAIR_INSTALLER=$_rps_inst
  # pairip detection: the protection ships uncompressed pairipcore data deep inside base.apk
  # (starMain: ~93% into the file; entry names do not contain the marker), so the whole file
  # must be scanned. grep exits 0 match / 1 clean no-match / 2 read error; `timeout` kills with
  # 124 — an unreadable APK (unmaterialised incfs chunks) must NOT read as "no pairip"
  REPAIR_PAIRIP_UNKNOWN=0
  if [ -n "$_rps_stat" ]; then
    timeout 30 grep -q -a -m1 pairip "$_rps_apk" 2>/dev/null
    _rps_grep=$?
    case "$_rps_grep" in
      0) REPAIR_PAIRIP=1 ;;
      1) REPAIR_PAIRIP=0 ;;
      *) REPAIR_PAIRIP=0; REPAIR_PAIRIP_UNKNOWN=1; return 0 ;;
    esac
  fi
  if [ -n "$_rps_key" ]; then
    {
      awk -F'|' -v k="$_rps_key" '$1 != k' "$REPAIR_PROBE_CACHE" 2>/dev/null
      printf '%s|%s|%s|%s\n' "$_rps_key" "$REPAIR_FS" "$REPAIR_INSTALLER" "$REPAIR_PAIRIP"
    } > "$REPAIR_PROBE_CACHE.tmp" 2>/dev/null && mv "$REPAIR_PROBE_CACHE.tmp" "$REPAIR_PROBE_CACHE"
  fi
  return 0
}

install_probe_json() { # <pkg> <libdir> -> {"fs":..,"installer":..,"pairip":..,"pairip_unknown":..}
  if ! repair_pkg_state "$1" "$2"; then
    printf '{"fs":"none","installer":"none","pairip":false,"pairip_unknown":false}'
    return 0
  fi
  printf '{"fs":"%s","installer":"%s","pairip":%s,"pairip_unknown":%s}' \
    "$REPAIR_FS" "$(json_escape "$REPAIR_INSTALLER")" \
    "$([ "$REPAIR_PAIRIP" = 1 ] && echo true || echo false)" \
    "$([ "$REPAIR_PAIRIP_UNKNOWN" = 1 ] && echo true || echo false)"
}

# true while any repair job is still running (arm refuses to touch a lib dir that a reinstall
# is about to replace). A worker that died with a non-terminal state (crash, reboot) is
# self-healed to error here, so a stale job cannot block arm/repair until a user happens to
# run repair status — the gate re-checks worker liveness itself.
repair_active() {
  for _ra_dir in "$REPAIR_JOBS"/*/; do
    [ -f "$_ra_dir/state.json" ] || continue
    if grep -Eq '"state"[[:space:]]*:[[:space:]]*"(done|error|cancelled)"' "$_ra_dir/state.json"; then
      continue
    fi
    if [ -f "$_ra_dir/worker.pid" ] && pid_record_alive "$_ra_dir/worker.pid" rdoc-repair-worker.sh; then
      return 0
    fi
    printf '{"state":"error","pkg":"%s","error":"worker_died","file":"","file_total":0,"spoof":false}\n' \
      "$(sed -n 's/.*"pkg"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_ra_dir/state.json" 2>/dev/null | head -1)" \
      > "$_ra_dir/state.tmp" && mv "$_ra_dir/state.tmp" "$_ra_dir/state.json"
  done
  return 1
}

cmd_repair() {
  _op=$1; shift
  case "$_op" in
    start) cmd_repair_start "$@" ;;
    status) cmd_repair_status "$@" ;;
    cancel) cmd_repair_cancel "$@" ;;
    cleanup) cmd_repair_cleanup ;;
    *) echo 'API 4: repair start PKG|status [JOB]|cancel JOB|cleanup'; return 1 ;;
  esac
}

cmd_repair_start() {
  _pkg=$1
  valid_package "$_pkg" || { echo 'invalid package'; return 1; }
  _libdir=$(app_libdir "$_pkg" 2>/dev/null)
  # fresh probe: the repair decision must not come from the display cache
  repair_pkg_state "$_pkg" "$_libdir" 1 || { echo "ERROR: repair: $_pkg not installed"; return 1; }
  case "$REPAIR_FS" in
    incremental*) ;;
    *) echo "ERROR: repair_not_needed: $_pkg 安装目录为 $REPAIR_FS，无需修复"; return 1 ;;
  esac
  if [ "$REPAIR_PAIRIP_UNKNOWN" = 1 ]; then
    echo "ERROR: probe_failed: 无法完整扫描 APK（增量分块未物化或读取错误），来源恢复判定不确定，请稍后重试"
    return 1
  fi
  repair_active && { echo 'ERROR: repair_busy: 已有安装修复任务进行中'; return 1; }
  if pid_record_alive "$DATADIR/target-control/worker.pid" rdoc-control && grep -q '"capturing":true' "$DATADIR/target-control/status.json" 2>/dev/null; then
    echo '正在截帧，完成后请重新操作'; return 1
  fi
  # PairIP licensecheck exits at launch unless the recorded installer is the store itself. The
  # reinstall rewrites the attribution (root sessions record com.android.shell), so EVERY
  # PairIP target plans a post-commit source re-check — even one installed by the store today.
  # The worker skips the framework restart when the store source survives the reinstall.
  _spoof=0
  if [ "$REPAIR_PAIRIP" = 1 ]; then
    _spoof=1
    command -v abx2xml >/dev/null 2>&1 && command -v xml2abx >/dev/null 2>&1 || {
      echo 'ERROR: spoof_unsupported: 此 ROM 缺少 abx2xml/xml2abx，无法自动恢复安装来源'; return 1; }
    [ -f /data/system/packages.xml ] || { echo 'ERROR: spoof_unsupported: packages.xml 不可用'; return 1; }
  fi

  # inventory every split we must re-feed to the install session
  mkdir -p "$REPAIR_TMP" || return 1
  _list=$REPAIR_TMP/apks.$$
  : > "$_list"
  _total=0; _count=0
  for _apk in $(pm path "$_pkg" 2>/dev/null | tr -d '\r' | sed 's/^package://'); do
    _sz=$(stat -c %s "$_apk" 2>/dev/null)
    case "$_sz" in ''|*[!0-9]*) rm -f "$_list"; echo "ERROR: repair: 无法读取 $_apk"; return 1 ;; esac
    _count=$((_count + 1))
    case "$_count" in 1) _name=base.apk ;; *) _name=split$_count.apk ;; esac
    printf '%s\t%s\t%s\n' "$_apk" "$_sz" "$_name" >> "$_list"
    _total=$((_total + _sz))
  done
  [ "$_count" -gt 0 ] || { rm -f "$_list"; echo 'ERROR: repair: pm path 未返回任何 APK'; return 1; }

  # extraction copy + install session staging both live on /data
  _need_kb=$(( (_total * 2) / 1024 + 102400 ))
  _free_kb=$(df -k /data/local/tmp 2>/dev/null | awk 'NR==2 {print $4}' | tr -d '\r')
  case "$_free_kb" in ''|*[!0-9]*) rm -f "$_list"; echo 'ERROR: repair: 无法确认 /data 剩余空间'; return 1 ;; esac
  [ "$_free_kb" -ge "$_need_kb" ] || {
    rm -f "$_list"
    echo "ERROR: repair_no_space: /data 剩余约 $(( _free_kb / 1024 ))MB，修复至少需要约 $(( _need_kb / 1024 ))MB"
    return 1
  }

  _id=$(cat /proc/sys/kernel/random/uuid 2>/dev/null)
  case "$_id" in ''|*[!0-9a-f-]*) _id="manual-$(date +%s)-$$" ;; esac
  _dir=$REPAIR_JOBS/$_id
  _tmp=$REPAIR_TMP/$_id
  mkdir -p "$_dir" "$_tmp" || { rm -f "$_list"; return 1; }
  mv "$_list" "$_dir/apks.txt"

  _pairip_json=false; [ "$REPAIR_PAIRIP" = 1 ] && _pairip_json=true
  _spoof_json=false; [ "$_spoof" = 1 ] && _spoof_json=true
  {
    printf 'PKG=%s\nSPOOF=%s\nPAIRIP=%s\nINSTALLER=%s\nSTORE=%s\nTOTAL=%s\nCOUNT=%s\nFS=%s\n' \
      "$_pkg" "$_spoof" "$REPAIR_PAIRIP" "$REPAIR_INSTALLER" "$REPAIR_STORE" "$_total" "$_count" "$REPAIR_FS"
  } > "$_dir/plan.env"
  printf '{"pkg":"%s","fs":"%s","installer":"%s","pairip":%s,"spoof":%s,"total":%s,"apks":%s}\n' \
    "$(json_escape "$_pkg")" "$REPAIR_FS" "$(json_escape "$REPAIR_INSTALLER")" \
    "$_pairip_json" "$_spoof_json" "$_total" "$_count" > "$_dir/plan.json"
  printf '{"state":"preparing","pkg":"%s","error":"","file":"","file_total":0,"spoof":%s}\n' \
    "$(json_escape "$_pkg")" "$_spoof_json" > "$_dir/state.tmp" && mv "$_dir/state.tmp" "$_dir/state.json"

  nohup sh "$MODDIR/bin/rdoc-repair-worker.sh" "$MODDIR" "$DATADIR" "$_dir" "$_tmp" \
    6>&- 7>&- 8>&- 9>&- >"$_dir/worker.log" 2>&1 &
  _wp=$!; printf '%s %s\n' "$_wp" "$(process_start "$_wp")" > "$_dir/worker.pid"
  printf '{"job":"%s","plan":%s}\n' "$_id" "$(cat "$_dir/plan.json")"
}

# read one flat string/number field out of a state JSON we wrote ourselves (values never contain
# quotes because package names and our error codes are plain tokens)
_repair_field() { sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$1" 2>/dev/null | head -1; }
_repair_num() { sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\\([0-9][0-9]*\\).*/\\1/p" "$1" 2>/dev/null | head -1; }

cmd_repair_status() {
  _id=$1
  if [ -z "$_id" ]; then
    _id=$(ls -1t "$REPAIR_JOBS" 2>/dev/null | head -1)
    [ -n "$_id" ] || return 1
  fi
  case "$_id" in ''|*[!0-9a-zA-Z-]*) return 1 ;; esac
  _dir=$REPAIR_JOBS/$_id
  [ -f "$_dir/state.json" ] || return 1
  _state=$(_repair_field "$_dir/state.json" state)
  case "$_state" in
    done|error|cancelled) ;;
    *)
      # worker died mid-flight: mark the job failed so the app is not left polling forever
      if [ -f "$_dir/worker.pid" ] && ! pid_record_alive "$_dir/worker.pid" rdoc-repair-worker.sh; then
        printf '{"state":"error","pkg":"%s","error":"worker_died","file":"","file_total":0,"spoof":false}\n' \
          "$(_repair_field "$_dir/state.json" pkg)" \
          > "$_dir/state.tmp" && mv "$_dir/state.tmp" "$_dir/state.json"
        _state=error
      fi ;;
  esac
  [ -n "$_state" ] || _state=error
  _pkg=$(_repair_field "$_dir/state.json" pkg)
  _error=$(_repair_field "$_dir/state.json" error)
  _spoof=$(_repair_field "$_dir/state.json" spoof)
  [ -n "$_spoof" ] || _spoof=false
  _total=$(sed -n 's/^TOTAL=//p' "$_dir/plan.env" 2>/dev/null | head -1)
  case "$_total" in ''|*[!0-9]*) _total=0 ;; esac
  _bytes=0
  if [ "$_state" = done ]; then
    _bytes=$_total
  elif [ "$_state" = extracting ]; then
    _cur=$(_repair_field "$_dir/state.json" file)
    [ -n "$_cur" ] && _bytes=$(stat -c %s "$_cur" 2>/dev/null)
  fi
  case "$_bytes" in ''|*[!0-9]*) _bytes=0 ;; esac
  printf '{"job":"%s","state":"%s","pkg":"%s","error":"%s","bytes":%s,"total":%s,"spoof":%s}\n' \
    "$_id" "$_state" "$(json_escape "$_pkg")" "$(json_escape "$_error")" "$_bytes" "$_total" "$_spoof"
}

cmd_repair_cancel() {
  case "$1" in ''|*[!0-9a-zA-Z-]*) return 1 ;; esac
  _dir=$REPAIR_JOBS/$1
  [ -d "$_dir" ] || return 1
  touch "$_dir/cancel"
  cmd_repair_status "$1"
}

cmd_repair_cleanup() {
  _now=$(date +%s)
  for _cleanup_dir in "$REPAIR_JOBS"/*; do
    [ -f "$_cleanup_dir/state.json" ] || continue
    grep -Eq '"state"[[:space:]]*:[[:space:]]*"(done|error|cancelled)"' "$_cleanup_dir/state.json" || continue
    [ "$((_now - $(stat -c %Y "$_cleanup_dir/state.json")))" -gt 604800 ] || continue
    pid_record_alive "$_cleanup_dir/worker.pid" rdoc-repair-worker.sh && continue
    rm -rf "$_cleanup_dir" || return 1
  done
  for _cleanup_tmp in "$REPAIR_TMP"/*; do
    [ -d "$_cleanup_tmp" ] || continue
    [ "$((_now - $(stat -c %Y "$_cleanup_tmp")))" -gt 604800 ] || continue
    rm -rf "$_cleanup_tmp" || return 1
  done
  # stale entries for uninstalled apps would otherwise accumulate forever; a full reset is
  # safe (the cache only spares a rescan) and cheaper than per-entry bookkeeping
  [ "$(wc -l < "$REPAIR_PROBE_CACHE" 2>/dev/null || echo 0)" -le 200 ] || rm -f "$REPAIR_PROBE_CACHE"
}
