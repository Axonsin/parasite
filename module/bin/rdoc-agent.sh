#!/system/bin/sh
# Root-side agent for the console app.
#
# Why this exists: on this ROM the KernelSU su binary is not reachable from an app process at all
# (susfs try_umount removes the KSU mount from app mount namespaces, so /system/bin/su is ENOENT for
# an app uid), which means an ordinary app cannot get root the usual way. Instead of asking for the
# hiding to be relaxed, the module serves the app's requests itself.
#
# Channel: files in the app's own private directory - the app needs no permission to write there,
# Android already keeps other apps out, and root can read and write it (verified on device):
#   <app files>/parasite_token   written by the app once; every request must echo it
#   <app files>/parasite_req     written by the app: line 1 token, line 2 command, then one argument per
#                            line (so arguments may contain spaces)
#   <app files>/parasite_res     written by this agent: line 1 token, line 2 exit code, then the output
# The request is unlinked before it runs, so one request is executed exactly once, and the response
# is written through a temp file + rename so the app never reads a half-written reply.
#
# Started by service.sh at boot when the config says agent=1, or on demand:
#   sh rdoc.sh agent start|stop|status
#
# usage: rdoc-agent.sh [--once|--stop]

APPDIR="${APPDIR:-/data/data/com.rdcparasite.console/files}"
REQ="$APPDIR/parasite_req"
RES="$APPDIR/parasite_res"
TOK="$APPDIR/parasite_token"
DATADIR=/data/adb/parasite
PIDFILE=$DATADIR/agent.pid

SELF=$0
case "$SELF" in
  /*) ;;
  *) SELF=$PWD/$SELF ;;
esac
MODDIR=$(cd "$(dirname "$SELF")/.." 2>/dev/null && pwd)
SCRIPT="$MODDIR/bin/rdoc.sh"

ONCE=0
[ "$1" = "--once" ] && ONCE=1

LOG=/data/adb/parasite/agent.log
log() { echo "$(date +%H:%M:%S) rdoc-agent: $*" >> "$LOG"; }

if [ "$1" = "--stop" ]; then
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null
    rm -f "$PIDFILE"
    log "stopped"
  fi
  exit 0
fi

# single instance
if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
  exit 0
fi

mkdir -p "$DATADIR"
echo $$ > "$PIDFILE"
log "started (pid $$), watching $APPDIR"

while :; do
  if [ -f "$REQ" ]; then
    tok=""
    cmd=""
    {
      read -r tok || [ -n "$tok" ]
      read -r cmd || [ -n "$cmd" ]
      set -- "$cmd"
      while read -r a || [ -n "$a" ]; do
        set -- "$@" "$a"
      done
    } < "$REQ"
    rm -f "$REQ"

    want=$(cat "$TOK" 2>/dev/null)
    log "request: $*"
    if [ -n "$want" ] && [ "$tok" = "$want" ] && [ -n "$cmd" ]; then
      if [ "$cmd" = "shell" ]; then
        # raw shell request: the single argument is a one-line script
        out=$(sh -c "$1" 2>&1)
      else
        out=$(sh "$SCRIPT" "$@" 2>&1)
      fi
      code=$?
      {
        printf '%s\n' "$tok"
        printf '%s\n' "$code"
        printf '%s' "$out"
      } > "$RES.tmp" 2>/dev/null && mv -f "$RES.tmp" "$RES"
      log "done: exit $code"
    elif [ -n "$want" ]; then
      log "ignored a request with a bad token"
    fi
  fi

  [ "$ONCE" = 1 ] && break
  sleep 0.3
done
