#!/system/bin/sh
# FD 7 pins the source until copying and both hashes are complete.
MODDIR=$1; SOURCE=$2; OUTPUT=$3; JOBDIR=$4; EXPECTED=$5; PUBLIC_OUTPUT=${6:-}
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-platform.sh"
SIZE=0; BYTES=0; BEFORE=''; CODE=1; STATE=error; HASH=''; COPY_CODE=1
CANDIDATE=$(exec 7>&-; stat -c %s "$SOURCE" 2>/dev/null)
case "$CANDIDATE" in ''|*[!0-9]*) ;; *) SIZE=$CANDIDATE ;; esac
if [ "$SIZE" -gt 0 ] && BEFORE=$(exec 7>&-; file_identity "$SOURCE") && [ "$BEFORE" = "$EXPECTED" ]; then
  COPY_MODE=copy
  [ -z "$PUBLIC_OUTPUT" ] || COPY_MODE=copy-exclusive
  LD_LIBRARY_PATH="$MODDIR/tools" "$MODDIR/bin/rdoc-capture" "$COPY_MODE" "$SOURCE" "$OUTPUT" "$JOBDIR/progress.json" "$JOBDIR/cancel" 7>&- > "$JOBDIR/copy.log" 2>&1 &
  COPY_PID=$!; COPY_START=$(process_start "$COPY_PID")
  printf '%s %s\n' "$COPY_PID" "$COPY_START" > "$JOBDIR/copy.pid"
  wait "$COPY_PID"; CODE=$?; COPY_CODE=$CODE
  if [ "$CODE" = 0 ]; then
    HASH=$(exec 7>&-; sha256sum "$SOURCE" 2>/dev/null | cut -d' ' -f1)
    COPYHASH=$(exec 7>&-; sha256sum "$OUTPUT" 2>/dev/null | cut -d' ' -f1)
    AFTER=$(exec 7>&-; file_identity "$SOURCE")
    case "$HASH" in ''|*[!a-f0-9]*) HASH='' ;; esac
    if [ "${#HASH}" = 64 ] && [ "$HASH" = "$COPYHASH" ] && [ "$BEFORE" = "$AFTER" ]; then STATE=done; BYTES=$SIZE; else HASH=''; CODE=1; fi
  fi
fi
if [ -n "$PUBLIC_OUTPUT" ]; then
  if [ "$STATE" = done ] && [ -f "$JOBDIR/cancel" ]; then STATE=cancelled; CODE=2; HASH=''; BYTES=0; fi
  if [ "$STATE" = done ]; then
    if [ ! -e "$PUBLIC_OUTPUT" ] && [ ! -L "$PUBLIC_OUTPUT" ] &&
        chmod 644 "$OUTPUT" && mv -n "$OUTPUT" "$PUBLIC_OUTPUT" && [ ! -e "$OUTPUT" ] &&
        [ -f "$PUBLIC_OUTPUT" ] && [ ! -L "$PUBLIC_OUTPUT" ]; then
      OUTPUT=$PUBLIC_OUTPUT
      content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
    else
      STATE=error; CODE=1; HASH=''; BYTES=0
    fi
  fi
  if [ "$STATE" != done ] && [ "$COPY_CODE" != 3 ]; then rm -f "$OUTPUT"; fi
  [ "$STATE" = done ] || [ ! -f "$JOBDIR/cancel" ] || STATE=cancelled
  PATH_JSON=',"path":"'$(json_escape "$PUBLIC_OUTPUT")'"'
else
  [ ! -f "$JOBDIR/cancel" ] || STATE=cancelled
  PATH_JSON=''
fi
printf '{"state":"%s","bytes":%s,"total":%s,"sha256":"%s","code":%s%s}\n' "$STATE" "$BYTES" "$SIZE" "$HASH" "$CODE" "$PATH_JSON" > "$JOBDIR/state.tmp" && mv "$JOBDIR/state.tmp" "$JOBDIR/state.json"
exit 0
