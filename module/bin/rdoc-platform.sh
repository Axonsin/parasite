#!/system/bin/sh
# Android Binder commands cannot receive output FDs opened on root-only adb_data_file.
# Keep their stdout/stderr on a pipe, then publish the captured output ourselves.
_settings_binary=$(command -v settings)
settings() {
  _settings_output=$("$_settings_binary" "$@" 2>&1)
  _settings_result=$?
  [ -z "$_settings_output" ] || printf '%s\n' "$_settings_output"
  return "$_settings_result"
}

_am_binary=$(command -v am)
am() {
  _am_output=$("$_am_binary" "$@" 2>&1)
  _am_result=$?
  [ -z "$_am_output" ] || printf '%s\n' "$_am_output"
  return "$_am_result"
}

_pm_binary=$(command -v pm)
pm() {
  # install-write consumes stdin, so the wrapper must not touch it; only stdout/stderr are captured.
  _pm_output=$("$_pm_binary" "$@" 2>&1)
  _pm_result=$?
  [ -z "$_pm_output" ] || printf '%s\n' "$_pm_output"
  return "$_pm_result"
}

json_escape() {
  # Printable ASCII excluding JSON metacharacters needs no od/awk pipeline.
  # Keep the byte-oriented fallback for controls, quotes, backslashes and UTF-8.
  case "$1" in
    *[!\ -~]*|*[\"\\]*|-*) ;;
    *) if [ -n "${KSH_VERSION:-}" ]; then print -rn -- "$1";
       else printf '%s' "$1"; fi; return ;;
  esac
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

resetprop_tool() {
  for _rt in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop; do
    [ -x "$_rt" ] && { echo "$_rt"; return 0; }
  done
  command -v resetprop 2>/dev/null || echo ""
}
