#!/system/bin/sh
# FD 7 pins the source until copying and both hashes are complete.
MODDIR=$1; SOURCE=$2; OUTPUT=$3; JOBDIR=$4; EXPECTED=$5
. "$MODDIR/bin/rdoc-locks.sh"
SIZE=0; BYTES=0; BEFORE=''; CODE=1; STATE=error; HASH=''
CANDIDATE=$(exec 7>&-; stat -c %s "$SOURCE" 2>/dev/null)
case "$CANDIDATE" in ''|*[!0-9]*) ;; *) SIZE=$CANDIDATE ;; esac
if [ "$SIZE" -gt 0 ] && BEFORE=$(exec 7>&-; file_identity "$SOURCE") && [ "$BEFORE" = "$EXPECTED" ]; then
  LD_LIBRARY_PATH="$MODDIR/tools" "$MODDIR/bin/rdoc-capture" copy "$SOURCE" "$OUTPUT" "$JOBDIR/progress.json" "$JOBDIR/cancel" 7>&- > "$JOBDIR/copy.log" 2>&1 &
  COPY_PID=$!; COPY_START=$(process_start "$COPY_PID")
  printf '%s %s\n' "$COPY_PID" "$COPY_START" > "$JOBDIR/copy.pid"
  wait "$COPY_PID"; CODE=$?
  if [ "$CODE" = 0 ]; then
    HASH=$(exec 7>&-; sha256sum "$SOURCE" 2>/dev/null | cut -d' ' -f1)
    COPYHASH=$(exec 7>&-; sha256sum "$OUTPUT" 2>/dev/null | cut -d' ' -f1)
    AFTER=$(exec 7>&-; file_identity "$SOURCE")
    case "$HASH" in ''|*[!a-f0-9]*) HASH='' ;; esac
    if [ "${#HASH}" = 64 ] && [ "$HASH" = "$COPYHASH" ] && [ "$BEFORE" = "$AFTER" ]; then STATE=done; BYTES=$SIZE; else HASH=''; CODE=1; fi
  fi
fi
[ ! -f "$JOBDIR/cancel" ] || STATE=cancelled
printf '{"state":"%s","bytes":%s,"total":%s,"sha256":"%s","code":%s}\n' "$STATE" "$BYTES" "$SIZE" "$HASH" "$CODE" > "$JOBDIR/state.tmp" && mv "$JOBDIR/state.tmp" "$JOBDIR/state.json"
exit 0