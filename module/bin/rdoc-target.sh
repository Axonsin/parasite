#!/system/bin/sh
# Root-only dedicated controller channel. Status never establishes a connection.
TARGETDIR=$DATADIR/target-control
_target_empty() { printf '{"state":"disconnected","session":"","apis":[],"windows":null,"capturing":false,"message":"尚未连接"}\n'; }
target_status() {
  if pid_record_alive "$DATADIR/realtime.pid" rdoc-control; then
    "$MODDIR/bin/rdoc-control" --call "$DATADIR" target status; return $?
  fi
  if pid_record_alive "$TARGETDIR/worker.pid" rdoc-control && [ -s "$TARGETDIR/status.json" ]; then
    cat "$TARGETDIR/status.json"
  elif [ -s "$TARGETDIR/status.json" ] && grep -q '"state":"busy"' "$TARGETDIR/status.json"; then
    _busy_pid=$(sed -n 's/.*"pid":\([0-9]*\).*/\1/p' "$TARGETDIR/status.json")
    _busy_start=$(sed -n 's/.*"start_time":"\([0-9]*\)".*/\1/p' "$TARGETDIR/status.json")
    if [ -n "$_busy_start" ] && [ "$(process_start "$_busy_pid")" = "$_busy_start" ]; then cat "$TARGETDIR/status.json"; else _target_empty; fi
  elif [ -s "$TARGETDIR/status.json" ] && grep -q '"state":"disconnected"' "$TARGETDIR/status.json"; then
    cat "$TARGETDIR/status.json"
  else _target_empty; fi
}
target_stop() {
  if pid_record_alive "$TARGETDIR/worker.pid" rdoc-control; then
    _ts_pid=$_rp_pid; _ts_start=$_rp_start
    kill "$_ts_pid" || return 1
    _ts_wait=0
    while process_matches "$_ts_pid" "$_ts_start" rdoc-control; do
      _ts_wait=$((_ts_wait+1)); [ "$_ts_wait" -lt 100 ] || return 1; sleep 0.1
    done
  fi
}
target_list() {
  if pid_record_alive "$DATADIR/realtime.pid" rdoc-control; then
    "$MODDIR/bin/rdoc-control" --call "$DATADIR" target list; return $?
  fi
  _tl_json=''; _tl_sockets=$(awk '$4 == "00010000" && $5 == "0001" && $8 ~ /^@renderdoc_3892[0-7]$/ {print $7, substr($8,12)}' /proc/net/unix)
  [ -n "$_tl_sockets" ] || { echo '{"candidates":[]}'; return 0; }
  _tl_ps=$(ps -A -o PID,ARGS 2>/dev/null || ps -A -o pid,args 2>/dev/null) || { echo '无法枚举目标进程'; return 1; }
  _tl_pids=$(printf '%s\n' "$_tl_ps" | awk -v pkg="$ACTIVE_TARGET" '$2 == pkg || index($2,pkg ":") == 1 {print $1}')
  for _tl_pid in $_tl_pids; do
    case "$_tl_pid" in ''|*[!0-9]*) continue ;; esac
    _tl_proc=/proc/$_tl_pid; _tl_start=$(process_start "$_tl_pid")
    [ -n "$_tl_start" ] || continue
    _tl_name=$(cat "$_tl_proc/cmdline" 2>/dev/null | tr '\000' '\n' | head -1)
    case "$_tl_name" in "$ACTIVE_TARGET"|"$ACTIVE_TARGET":*) ;; *) continue ;; esac
    while read -r _tl_inode _tl_port; do
      [ -n "$_tl_inode" ] || continue
      _tl_owned=0
      for _tl_fd in "$_tl_proc"/fd/*; do
        [ "$(readlink "$_tl_fd" 2>/dev/null)" != "socket:[$_tl_inode]" ] || { _tl_owned=1; break; }
      done
      [ "$_tl_owned" = 1 ] && [ "$(process_start "$_tl_pid")" = "$_tl_start" ] || continue
      [ -z "$_tl_json" ] || _tl_json="$_tl_json,"
      _tl_json="$_tl_json{\"pid\":$_tl_pid,\"start_time\":\"$_tl_start\",\"port\":$_tl_port,\"process\":\"$(json_escape "$_tl_name")\",\"package\":\"$ACTIVE_TARGET\"}"
    done <<EOF
$_tl_sockets
EOF
  done
  printf '{"candidates":[%s]}\n' "$_tl_json"
}
target_connect() {
  if pid_record_alive "$DATADIR/realtime.pid" rdoc-control; then
    "$MODDIR/bin/rdoc-control" --call "$DATADIR" target connect "$@"; return $?
  fi
  _tc_pid=$1; _tc_start=$2; _tc_port=$3; _tc_owner=${4:-manual}; _tc_force=${5:-0}
  case "$_tc_pid:$_tc_start:$_tc_port" in *[!0-9:]*|'') echo 'invalid target identity'; return 1 ;; esac
  case "$_tc_owner" in manual) ;; *[!a-zA-Z0-9-]*|'') echo 'invalid owner'; return 1 ;; esac
  case "$_tc_force" in 0|1) ;; *) return 1 ;; esac
  _tc_list=$(target_list)
  case "$_tc_list" in *"\"pid\":$_tc_pid,\"start_time\":\"$_tc_start\",\"port\":$_tc_port,"*) ;; *) echo '进程或 socket 身份已变化，请重新选择'; return 1 ;; esac
  # Ordinary connection never interrupts a connection already owned by the module.
  if pid_record_alive "$TARGETDIR/worker.pid" rdoc-control; then echo '模块已有连接，请先断开'; return 1; fi
  mkdir -p "$TARGETDIR" || return 1; chmod 700 "$TARGETDIR"
  _tc_session=$(cat /proc/sys/kernel/random/uuid); _tc_lease=''
  [ "$_tc_owner" = manual ] || _tc_lease=/data/user/0/com.rdcparasite.console/files/parasite_target_lease
  rm -f "$TARGETDIR/request" "$TARGETDIR/status.json"
  "$MODDIR/bin/rdoc-control" "$TARGETDIR" "$_tc_port" "$_tc_pid" "$_tc_start" "$ACTIVE_TARGET" "$_tc_session" "$_tc_force" "$_tc_lease" "$_tc_owner" 6>&- 7>&- 8>&- 9>&- > "$TARGETDIR/worker.log" 2>&1 &
  _tc_worker=$!; _tc_birth=$(process_start "$_tc_worker")
  _tc_wait=0
  while [ "$_tc_wait" -lt 300 ]; do
    if [ -s "$TARGETDIR/status.json" ]; then
      if grep -q '"state":"connected"' "$TARGETDIR/status.json"; then cat "$TARGETDIR/status.json"; return 0; fi
      if grep -Eq '"state":"(busy|disconnected)"' "$TARGETDIR/status.json"; then cat "$TARGETDIR/status.json"; return 1; fi
    fi
    if ! process_matches "$_tc_worker" "$_tc_birth" rdoc-control; then echo '连接进程已退出，请检查模块存储与日志'; return 1; fi
    _tc_wait=$((_tc_wait+1)); sleep 0.1
  done
  echo '连接同步超时，未重试'; return 1
}
target_command() {
  if pid_record_alive "$DATADIR/realtime.pid" rdoc-control; then
    "$MODDIR/bin/rdoc-control" --call "$DATADIR" target "$1" "$2" "${3:-1}"; return $?
  fi
  _tq_op=$1; _tq_session=$2; _tq_frames=${3:-0}; _tq_budget=${4:-0}
  case "$_tq_session" in ''|*[!a-zA-Z0-9-]*) echo 'invalid session'; return 1 ;; esac
  pid_record_alive "$TARGETDIR/worker.pid" rdoc-control || { echo '没有有效连接，请重新连接'; return 1; }
  _tq_id=${RDOC_REQUEST_ID:-$(cat /proc/sys/kernel/random/uuid)}
  case "$_tq_id" in ''|*[!a-zA-Z0-9-]*) return 1 ;; esac
  [ ! -f "$TARGETDIR/request" ] || { echo '控制请求正在排队'; return 1; }
  printf '%s %s %s %s %s\n' "$_tq_id" "$_tq_session" "$_tq_op" "$_tq_frames" "$_tq_budget" > "$TARGETDIR/request.tmp" && mv -f "$TARGETDIR/request.tmp" "$TARGETDIR/request" || return 1
  _tq_wait=0; _tq_limit=$(( (_tq_budget+5)*10 ))
  while [ "$_tq_wait" -lt "$_tq_limit" ]; do
    if [ -s "$TARGETDIR/$_tq_id.reply" ]; then
      cat "$TARGETDIR/$_tq_id.reply"
      grep -q '"code":0,' "$TARGETDIR/$_tq_id.reply"; _tq_rc=$?
      rm -f "$TARGETDIR/$_tq_id.reply"; return "$_tq_rc"
    fi
    pid_record_alive "$TARGETDIR/worker.pid" rdoc-control || { [ ! -s "$TARGETDIR/$_tq_id.reply" ] || continue; echo '连接中断，操作结果未确认；未重发'; return 1; }
    _tq_wait=$((_tq_wait+1)); sleep 0.1
  done
  echo '控制请求超时，操作结果未确认；未重发'; return 1
}
cmd_target() {
  if [ -f "$DATADIR/stopping" ]; then
    case "$1" in list|status|release) ;; *) echo 'Module is stopping; retry after recovery'; return 1 ;; esac
  fi
  case "$1" in
    list) target_list ;;
    status) target_status ;;
    query) "$MODDIR/bin/rdoc-control" --call "$DATADIR" target query "$2" ;;
    connect) shift; target_connect "$@" ;;
    release|cycle) _target_op=$1; shift; target_command "$_target_op" "$1" ;;
    trigger)
      shift
      case "${2:-1}" in ''|*[!0-9]*) return 1 ;; esac
      [ "${2:-1}" -ge 1 ] && [ "${2:-1}" -le 10 ] || return 1
      target_command trigger "$1" "${2:-1}" "$TRIGGER_WAIT"; _target_rc=$?
      return "$_target_rc" ;;
    *) echo 'usage: target list|status|connect <pid> <start> <port> [owner] [takeover=0|1]|release <session>|cycle <session>|trigger <session> [frames]'; return 1 ;;
  esac
}
