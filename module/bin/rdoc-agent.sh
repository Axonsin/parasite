#!/system/bin/sh
# API 4 authenticated file channel. Legacy framing is read-only version discovery.
APPDIR=${APPDIR:-/data/user/0/com.rdcparasite.console/files}
DATADIR=${DATADIR:-/data/adb/parasite}
MODDIR=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=${RDOC_SCRIPT:-$MODDIR/bin/rdoc.sh}
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-logs.sh"
REQ=$APPDIR/parasite_req; RES=$APPDIR/parasite_res; TOK=$APPDIR/parasite_token
PIDFILE=$DATADIR/agent.pid
ONCE=0
[ "$1" != --once ] || ONCE=1
log() {
  daily_log agent "rdoc-agent: $*"
}
if [ "$1" = --stop ]; then
  . "$MODDIR/bin/rdoc-target.sh"
  target_stop || { echo '控制器尚未停止，已保留状态，请检查后重试'; exit 1; }
  if pid_record_alive "$PIDFILE" rdoc-agent.sh; then
    kill "$_pr_pid" || { echo '无法停止已核验代理，请刷新进程状态后重试'; exit 1; }
    _stop_wait=0
    while pid_record_alive "$PIDFILE" rdoc-agent.sh; do
      _stop_wait=$((_stop_wait+1)); [ "$_stop_wait" -lt 300 ] || { echo '代理停止未完成，已保留 PID 和管理状态，请检查后重试'; exit 1; }; sleep 0.1
    done
  fi
  exit 0
fi
mkdir -p "$DATADIR" || exit 1
prepare_lock_file "$DATADIR/agent.lock" || exit 1
exec 9>"$DATADIR/agent.lock" || exit 1
lock_fd 9 || exit 0
write_pid "$PIDFILE" || exit 1
archive_old_logs || exit 1
relocate_logs || log "relocate_logs failed; logs stay in $DATADIR/logs for now"
_child=''; _child_start=''
_realtime=''; _logger=''; _maintenance=''
start_background() {
  [ "$ONCE" != 1 ] || return
  if [ -z "$_realtime" ] || ! process_matches "$_realtime" "$_realtime_start" rdoc-realtime-worker.sh; then
    [ -z "$_realtime" ] || wait "$_realtime" 2>/dev/null
    sh "$MODDIR/bin/rdoc-realtime-worker.sh" "$MODDIR" "$DATADIR" "$APPDIR" 9>&- >/dev/null 2>&1 &
    _realtime=$!; _realtime_start=$(process_start "$_realtime")
  fi
  if [ -z "$_logger" ] || ! process_matches "$_logger" "$_logger_start" rdoc-log-worker.sh; then
    sh "$MODDIR/bin/rdoc-log-worker.sh" "$MODDIR" "$DATADIR" 9>&- >/dev/null 2>&1 &
    _logger=$!; _logger_start=$(process_start "$_logger")
  fi
}
start_maintenance() {
  [ "$ONCE" != 1 ] || return
  if [ -z "$_maintenance" ] || ! process_matches "$_maintenance" "$_maintenance_start" rdoc-maintenance.sh; then
    [ -z "$_maintenance" ] || wait "$_maintenance" 2>/dev/null
    sh "$MODDIR/bin/rdoc-maintenance.sh" "$MODDIR" "$DATADIR" 9>&- >/dev/null 2>&1 &
    _maintenance=$!; _maintenance_start=$(process_start "$_maintenance")
  fi
}
run_script() {
  _run_request=$1; shift
  RDOC_REQUEST_ID="$_run_request" sh "$SCRIPT" "$@" 9>&- &
  _child=$!; _child_start=$(process_start "$_child")
  wait "$_child"; _run_code=$?
  _child=; _child_start=
  return "$_run_code"
}
cleanup() {
  for _bg in realtime logger maintenance; do
    case "$_bg" in
      realtime) _bg_pid=$_realtime; _bg_start=$_realtime_start ;;
      logger) _bg_pid=$_logger; _bg_start=$_logger_start ;;
      maintenance) _bg_pid=$_maintenance; _bg_start=$_maintenance_start ;;
    esac
    [ -z "$_bg_pid" ] || { stop_process_tree "$_bg_pid" "$_bg_start"; wait "$_bg_pid" 2>/dev/null; }
  done
  . "$MODDIR/bin/rdoc-target.sh"
  target_stop
  if [ -n "$_child" ]; then stop_process_tree "$_child" "$_child_start"; wait "$_child" 2>/dev/null; fi
  [ "$(awk '{print $1}' "$PIDFILE" 2>/dev/null)" != "$$" ] || rm -f "$PIDFILE"
}
trap 'cleanup' EXIT
trap 'exit 130' INT TERM
log 'started API 4'
start_background
start_maintenance
_tick=0
while :; do
  [ ! -f "$DATADIR/stopping" ] || exit 0
  if [ -f "$REQ" ]; then
    tok=; cmd=; request_id=; protocol=0
    {
      read -r tok || [ -n "$tok" ]
      read -r cmd || [ -n "$cmd" ]
      case "$cmd" in @protocol=*) protocol=${cmd#@protocol=}; read -r cmd ;; esac
      case "$cmd" in @request=*) request_id=${cmd#@request=}; read -r cmd ;; esac
      set -- "$cmd"
      while read -r a || [ -n "$a" ]; do set -- "$@" "$a"; done
    } < "$REQ"
    rm -f "$REQ"
    want=$(cat "$TOK" 2>/dev/null)
    if [ -n "$want" ] && [ "$tok" = "$want" ] && [ -n "$cmd" ]; then
      code=1; out='App 和模块协议不匹配，请同步升级到 API 4'
      _valid_id=false
      case "$request_id" in ''|*[!a-zA-Z0-9-]*) ;; *) _valid_id=true ;; esac
      if { [ "$protocol" = 4 ] && [ "$_valid_id" = true ]; } || { [ "$protocol" = 0 ] && [ "$cmd" = status ]; }; then
        case "$cmd" in shell) out='通用 Root shell 已移除，请使用专用命令'; code=64 ;;
        *)
          log "request $cmd operation=${2:-none} id=${request_id:-discovery}"
          run_script "$request_id" "$@" > "$DATADIR/request-output.$$" 2>&1; code=$?
          if [ "$code" = 0 ] && [ "$cmd" = status ]; then cp "$DATADIR/request-output.$$" "$DATADIR/status-cache.tmp.agent" && mv "$DATADIR/status-cache.tmp.agent" "$DATADIR/status-cache.json"; fi
          case "$cmd" in control|arm|disarm|set|select-target|target-add|target-remove|launch|layer|compat-set|launch-set) touch "$DATADIR/status-dirty"; rm -f "$DATADIR/status-cache.json" ;; esac
          # repair status is polled every second while a job runs; only the mutating subcommands dirty the cache
          case "$cmd:$2" in repair:start|repair:cancel|repair:cleanup) touch "$DATADIR/status-dirty"; rm -f "$DATADIR/status-cache.json" ;; esac
          out=$(cat "$DATADIR/request-output.$$"); rm -f "$DATADIR/request-output.$$" ;;
        esac
      fi
      {
        printf '%s\n' "$tok"
        [ "$protocol" != 4 ] || printf '@protocol=4\n'
        [ -z "$request_id" ] || printf '@request=%s\n' "$request_id"
        printf '%s\n%s' "$code" "$out"
      } > "$RES.tmp" 2>/dev/null
      chown "$(stat -c '%u:%g' "$TOK")" "$RES.tmp" 2>/dev/null
      chmod 600 "$RES.tmp" 2>/dev/null
      context=$(ls -Zd "$TOK" 2>/dev/null); context=${context%% *}
      case "$context" in u:*) chcon "$context" "$RES.tmp" 2>/dev/null ;; esac
      mv -f "$RES.tmp" "$RES"
      log "response id=${request_id:-discovery} exit=$code"
    else log 'ignored unauthenticated request'; fi
  fi
  [ "$ONCE" != 1 ] || break
  _tick=$((_tick+1))
  if [ "$_tick" -ge 3 ]; then
    _tick=0
    start_background
    start_maintenance
  fi
  sleep 0.3
done
