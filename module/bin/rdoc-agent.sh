#!/system/bin/sh
# API 4 authenticated file channel. Legacy framing is read-only version discovery.
APPDIR=${APPDIR:-/data/user/0/com.rdcparasite.console/files}
DATADIR=${DATADIR:-/data/adb/parasite}
MODDIR=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=${RDOC_SCRIPT:-$MODDIR/bin/rdoc.sh}
. "$MODDIR/bin/rdoc-locks.sh"
REQ=$APPDIR/parasite_req; RES=$APPDIR/parasite_res; TOK=$APPDIR/parasite_token
PIDFILE=$DATADIR/agent.pid; LOG=$DATADIR/agent.log
ONCE=0
[ "$1" != --once ] || ONCE=1
log() {
  [ ! -f "$LOG" ] || [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -lt 5242880 ] || mv -f "$LOG" "$LOG.1"
  printf '%s rdoc-agent: %s\n' "$(date +%H:%M:%S)" "$*" >> "$LOG"
}
if [ "$1" = --stop ]; then
  if pid_record_alive "$PIDFILE" rdoc-agent.sh; then
    kill "$_pr_pid" || exit 1
    _stop_wait=0
    while pid_record_alive "$PIDFILE" rdoc-agent.sh; do
      _stop_wait=$((_stop_wait+1)); [ "$_stop_wait" -lt 100 ] || exit 1; sleep 0.1
    done
  fi
  exit 0
fi
mkdir -p "$DATADIR" || exit 1
prepare_lock_file "$DATADIR/agent.lock" || exit 1
exec 9>"$DATADIR/agent.lock" || exit 1
lock_fd 9 || exit 0
write_pid "$PIDFILE" || exit 1
_child=''; _child_start=''
cleanup() {
  if [ -n "$_child" ]; then stop_process_tree "$_child" "$_child_start"; fi
  [ "$(awk '{print $1}' "$PIDFILE" 2>/dev/null)" != "$$" ] || rm -f "$PIDFILE"
}
trap 'cleanup' EXIT
trap 'exit 130' INT TERM
log 'started API 4'
[ "$ONCE" = 1 ] || sh "$SCRIPT" capture sync 9>&- >/dev/null 2>&1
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
          log "request $cmd id=${request_id:-discovery}"
          sh "$SCRIPT" "$@" 9>&- > "$DATADIR/request-output.$$" 2>&1 &
          _child=$!; _child_start=$(process_start "$_child")
          wait "$_child"; code=$?; _child=; _child_start=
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
  if [ "$_tick" -ge 50 ]; then
    _tick=0
    sh "$SCRIPT" capture cleanup 9>&- >/dev/null 2>&1
    if sh "$SCRIPT" collect quick 9>&- > "$DATADIR/collect.pending" 2>&1; then
      [ ! -s "$DATADIR/collect.pending" ] || cat "$DATADIR/collect.pending" >> "$DATADIR/collect.log"
    fi
    rm -f "$DATADIR/collect.pending"
  fi
  sleep 0.3
done
