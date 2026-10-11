#!/system/bin/sh
# repair worker: reinstall a Play streamed (incremental-fs) app through a pm install session so
# its lib dir becomes writable again, then restore the installer attribution for PairIP apps.
# Created by rdoc.sh repair start; polled via repair status; see docs/REPAIR_INSTALL.md.
#
# The rdoc.sh helpers cannot be sourced here (sourcing it runs the command dispatcher), so the
# two small helpers this worker needs are duplicated below and must be kept in sync with
# bin/rdoc-repair.sh.
MODDIR=$1; DATADIR=$2; JOBDIR=$3; TMPD=$4
PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:$PATH
export PATH
SCRIPT=$MODDIR/bin/rdoc.sh
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-platform.sh"

json_escape() {
  printf '%s' "$1" | od -An -tu1 | LC_ALL=C awk '{ for (i=1; i<=NF; i++) {
    n=$i; if (n==34 || n==92) printf "\\%c", n;
    else if (n<32) printf "\\u%04x", n;
    else printf "%c", n;
  }}'
}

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

. "$JOBDIR/plan.env"

# stop the framework and only return once system_server is verifiably gone — a live PMS keeps
# writing packages.xml, so "issued stop" is not enough before reading or replacing the db
stop_framework() {
  stop > /dev/null 2>&1 || return 1
  _sfw=0
  while [ "$_sfw" -lt 45 ]; do
    sleep 1; _sfw=$((_sfw + 1))
    ps -A 2>/dev/null | grep -q system_server || break
  done
  ps -A 2>/dev/null | grep -q system_server && return 1
  sleep 2   # let PackageManagerService's final write land before anyone reads the db
  return 0
}

_fw_down=0   # set while the framework is stopped: every exit path must `start` again
_bak=""      # packages.xml backup path once taken
_swapped=0   # the edited packages.xml has replaced the original

mark_dirty() {
  touch "$DATADIR/status-dirty" 2>/dev/null
  rm -f "$DATADIR/status-cache.json" 2>/dev/null
  # a repair rewrites the installer attribution without changing the probe cache key
  # (same apk size/mtime), so the cached installer must go too
  rm -f "$DATADIR/install-probe.cache" 2>/dev/null
}

set_state() { # <state> <error> [file] [file_total]
  _st_state=$1; _st_error=$2; _st_file=${3:-}; _st_ft=${4:-0}
  printf '{"state":"%s","pkg":"%s","error":"%s","file":"%s","file_total":%s,"spoof":%s}\n' \
    "$_st_state" "$PKG" "$(json_escape "$_st_error")" "$_st_file" "$_st_ft" "$SPOOF" \
    > "$JOBDIR/state.tmp" && mv "$JOBDIR/state.tmp" "$JOBDIR/state.json"
}

fail() {
  # never leave the device with a stopped framework or a swapped-in stale package db
  if [ "$_fw_down" = 1 ]; then
    if [ "$_swapped" = 1 ] && [ -n "$_bak" ] && [ -f "$_bak" ]; then
      cp "$_bak" /data/system/packages.xml
      chown system:system /data/system/packages.xml 2>/dev/null
      chmod 660 /data/system/packages.xml 2>/dev/null
      chcon u:object_r:system_data_file:s0 /data/system/packages.xml 2>/dev/null
    fi
    start
    _fw_wait=0
    while [ "$_fw_wait" -lt 90 ]; do
      sleep 1; _fw_wait=$((_fw_wait + 1))
      [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] || continue
      break
    done
    _fw_down=0
  fi
  mark_dirty
  set_state error "$1"
  rm -rf "$TMPD"
  exit 0
}
cancelled() { [ -f "$JOBDIR/cancel" ]; }
finish_cancel() { mark_dirty; set_state cancelled ""; rm -rf "$TMPD"; exit 0; }

# ---- stopping: a running app and a stale deployment must not survive into the reinstall ------
set_state stopping ""
if ! sh "$SCRIPT" disarm "$PKG" > "$JOBDIR/disarm.log" 2>&1; then
  # without a clean disarm the props/settings snapshot may be lost on the reinstall
  fail disarm_failed
fi
cancelled && finish_cancel

# ---- extracting: materialise every split; incfs reads can block/EIO so guard with timeout -----
set_state extracting ""
while IFS="	" read -r _src _size _name; do
  [ -n "$_src" ] || continue
  cancelled && finish_cancel
  set_state extracting "" "$TMPD/$_name" "$_size"
  if ! timeout 900 cat "$_src" > "$TMPD/$_name" 2>/dev/null; then fail extract_failed; fi
  _got=$(stat -c %s "$TMPD/$_name" 2>/dev/null)
  [ "$_got" = "$_size" ] || fail extract_failed
done < "$JOBDIR/apks.txt"

# ---- installing: one session, one write per split, then commit (blocks until replaced) --------
# after the session is created the job runs to completion: a cancel arriving here must not
# leave a half-repaired install whose PairIP source can no longer be fixed (repair start
# refuses non-incremental targets), so this is the last cancel checkpoint
set_state installing ""
cancelled && finish_cancel
_sid=$(pm install-create -r 2>&1 | tr -d '\r\n' | sed 's/[^0-9]//g')
case "$_sid" in ''|*[!0-9]*) fail install_create_failed ;; esac
[ "${#_sid}" -le 12 ] || fail install_create_failed
while IFS="	" read -r _src _size _name; do
  [ -n "$_src" ] || continue
  if ! cat "$TMPD/$_name" | pm install-write -S "$_size" "$_sid" "${_name%.apk}" > "$JOBDIR/install.log" 2>&1; then
    # an uncommitted session keeps its staged APKs on /data; give it back
    pm install-abandon "$_sid" > /dev/null 2>&1
    fail install_write_failed
  fi
done < "$JOBDIR/apks.txt"
if ! pm install-commit "$_sid" >> "$JOBDIR/install.log" 2>&1; then
  _reason=$(sed -n 's/.*Failure \[\([^]]*\)\].*/\1/p' "$JOBDIR/install.log" | head -1)
  pm install-abandon "$_sid" > /dev/null 2>&1
  fail "install_failed:$_reason"
fi

# ---- verifying: the new app dir must be a normal filesystem that accepts a probe file ---------
set_state verifying ""
_apk=$(pm path "$PKG" 2>/dev/null | tr -d '\r' | head -1 | sed 's/^package://')
[ -n "$_apk" ] || fail verify_failed
_base=$(dirname "$_apk")
case "$(install_mount_type "$_base")" in incremental*) fail verify_failed ;; esac
_libdir="$_base/lib/arm64"
if ! touch "$_libdir/.repair-probe" 2>/dev/null; then fail verify_failed; fi
rm -f "$_libdir/.repair-probe"

# ---- spoofing: PairIP apps exit at launch unless the recorded installer is the store -----------
# the reinstall itself rewrites the attribution (root sessions record com.android.shell), so
# the precheck's answer is re-verified on the fully materialised local copy, and the live
# installer is re-probed after the commit — only an actually-lost store source touches
# packages.xml
if [ "$SPOOF" = 1 ]; then
  set_state spoofing ""
  command -v abx2xml >/dev/null 2>&1 && command -v xml2abx >/dev/null 2>&1 || fail spoof_unsupported
  [ -f /data/system/packages.xml ] || fail spoof_unsupported
  # authoritative pairip re-check on the extracted copy: the pre-scan ran against incfs where
  # unreadable chunks could hide the marker; this file is complete and local
  grep -q -a -m1 pairip "$TMPD/base.apk" 2>/dev/null
  _pp_rc=$?
  case "$_pp_rc" in
    0) _need_spoof=1 ;;
    1) _need_spoof=0 ;;
    *) fail probe_failed ;;
  esac
  if [ "$_need_spoof" = 1 ]; then
    _post_inst=$(pm list packages -i "$PKG" 2>/dev/null | tr -d '\r' | sed -n 's/.*installer=//p')
    if [ "$_post_inst" != "$STORE" ]; then
      _vuid=$(stat -c %u "/data/user/0/$STORE" 2>/dev/null)
      case "$_vuid" in ''|*[!0-9]*) fail spoof_failed ;; esac
      mkdir -p "$DATADIR/backups" || fail spoof_failed
      # point of no return: freeze the package database FIRST, and only read it once
      # system_server is verifiably gone — a live PMS keeps writing and the swap would revert it
      _fw_down=1
      if ! stop_framework; then fail spoof_failed; fi
      _bak=$DATADIR/backups/packages.xml.bak-$(date +%Y%m%d-%H%M%S)
      cp /data/system/packages.xml "$_bak" || fail spoof_failed
      abx2xml /data/system/packages.xml "$TMPD/packages.txt" || fail spoof_failed
    # rewrite only the target's <package> tag. The package name is matched as a LITERAL string
    # (index/substr) — never as a regex, where its dots would match other packages — and the
    # edit only proceeds when exactly one tag matched. We drop whatever installer attribution
    # is on record and set the four fields a store install carries (installer/installerUid/
    # installInitiator/packageSource; Play-recorded packages on this ROM carry
    # packageSource="0"), inserting them right after the name so no attribute order is assumed
    awk -v pkg="$PKG" -v store="$STORE" -v vuid="$_vuid" '
      BEGIN { needle = "<package name=\"" pkg "\"" }
      index($0, needle) {
        n++
        gsub(/ installer="[^"]*"/, ""); gsub(/ installerUid="[^"]*"/, "")
        gsub(/ installInitiator="[^"]*"/, ""); gsub(/ packageSource="[^"]*"/, "")
        i = index($0, needle)
        $0 = substr($0, 1, i + length(needle) - 1) " installer=\"" store "\" installerUid=\"" vuid "\"" \
          " installInitiator=\"" store "\" packageSource=\"0\"" substr($0, i + length(needle))
      }
      { print }
      END { exit n == 1 ? 0 : 1 }' "$TMPD/packages.txt" > "$TMPD/packages.new" || fail spoof_failed
      _old=$(stat -c %s "$TMPD/packages.txt" 2>/dev/null)
      _new=$(stat -c %s "$TMPD/packages.new" 2>/dev/null)
      case "$_old" in ''|*[!0-9]*) fail spoof_failed ;; esac
      case "$_new" in ''|*[!0-9]*) fail spoof_failed ;; esac
      [ "$_new" -gt $((_old * 8 / 10)) ] && [ "$_new" -lt $((_old * 12 / 10)) ] || fail spoof_failed
      xml2abx "$TMPD/packages.new" "$TMPD/packages.abx" || fail spoof_failed
      chown system:system "$TMPD/packages.abx" 2>/dev/null
      chmod 660 "$TMPD/packages.abx" 2>/dev/null
      chcon u:object_r:system_data_file:s0 "$TMPD/packages.abx" 2>/dev/null
      mv -f "$TMPD/packages.abx" /data/system/packages.xml || fail spoof_failed
      _swapped=1
      start
      _fw_down=0
      set_state booting ""
      _spoof_ok=0; _waited=0
      while [ "$_waited" -lt 180 ]; do
        sleep 1; _waited=$((_waited + 1))
        [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] || continue
        case "$(pm list packages -i "$PKG" 2>/dev/null | tr -d '\r' | head -1)" in
          *"installer=$STORE"*) _spoof_ok=1; break ;;
        esac
      done
      if [ "$_spoof_ok" != 1 ]; then
        # targeted rollback: the db may have absorbed other installs during the verification
        # window, so restoring the whole pre-swap snapshot would drop them — stop again, then
        # revert only the four fields this job touched on the target's tag, from the backup.
        # the wholesale fail() restore is disabled from here: mid-revert failures must leave
        # the (functional) edited db alone rather than clobber it with a stale snapshot
        _swapped=0
        _fw_down=1
        if ! stop_framework; then fail spoof_failed; fi
        abx2xml /data/system/packages.xml "$TMPD/packages.now.txt" || fail spoof_failed
        # the original values come from $TMPD/packages.txt — the decoded PRE-SWAP copy: the raw
        # backup is binary ABX on this ROM and cannot be awk'ed for tags — and the current tag
        # is matched as a LITERAL string by package name (never a regex; dots in package names
        # would hit other packages), with the rollback aborted unless exactly one tag matched
        _bak_tag=$(awk -v pkg="$PKG" 'BEGIN { needle = "<package name=\"" pkg "\"" } index($0, needle) { print; exit }' "$TMPD/packages.txt")
        [ -n "$_bak_tag" ] || fail spoof_failed
        _orig_attrs=$(printf '%s' "$_bak_tag" | grep -o ' installer="[^"]*"\| installerUid="[^"]*"\| installInitiator="[^"]*"\| packageSource="[^"]*"' | tr -d '\n')
        awk -v pkg="$PKG" -v attrs="$_orig_attrs" '
          BEGIN { needle = "<package name=\"" pkg "\"" }
          index($0, needle) {
            n++
            gsub(/ installer="[^"]*"/, ""); gsub(/ installerUid="[^"]*"/, "")
            gsub(/ installInitiator="[^"]*"/, ""); gsub(/ packageSource="[^"]*"/, "")
            if (attrs != "") {
              i = index($0, needle)
              $0 = substr($0, 1, i + length(needle) - 1) " " attrs substr($0, i + length(needle))
            }
          }
          { print }
          END { exit n == 1 ? 0 : 1 }' "$TMPD/packages.now.txt" > "$TMPD/packages.revert" || fail spoof_failed
        xml2abx "$TMPD/packages.revert" "$TMPD/packages.revert.abx" || fail spoof_failed
        chown system:system "$TMPD/packages.revert.abx" 2>/dev/null
        chmod 660 "$TMPD/packages.revert.abx" 2>/dev/null
        chcon u:object_r:system_data_file:s0 "$TMPD/packages.revert.abx" 2>/dev/null
        mv -f "$TMPD/packages.revert.abx" /data/system/packages.xml || fail spoof_failed
        start
        _fw_down=0
        fail spoof_failed
      fi
    fi
  fi
fi

mark_dirty
rm -rf "$TMPD"
set_state done ""
exit 0
