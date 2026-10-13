#!/system/bin/sh
# Locks are kernel-owned; never unlink a live lock file (that creates a second lock inode).
lock_fd() {
  # mksh marks persistent exec descriptors CLOEXEC; explicitly duplicate into the helper.
  _lock_number=$1
  if command -v flock >/dev/null 2>&1; then set -- flock -n 3;
  else set -- "$MODDIR/bin/rdoc-trigger" --lock-fd 3; fi
  case "$_lock_number" in
    6) "$@" 3>&6 ;;
    7) "$@" 3>&7 ;;
    8) "$@" 3>&8 ;;
    9) "$@" 3>&9 ;;
    *) echo 'invalid lock descriptor' >&2; return 1 ;;
  esac
}
# TODO(KERNEL-SCX-FORK-LEAK): device traces implicate scx_pre_fork allocations
# retained after task exit. This only reduces fork pressure, NOT the kernel leak.
# Remove this TODO after a fixed kernel passes repeated fork/exit + slab tests;
# keep the general subprocess reductions and PID-reuse checks.
process_start_read() {
  _ps_start=
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  _ps_stat=
  { IFS= read -r _ps_stat < "/proc/$1/stat"; } 2>/dev/null || return 1
  # comm can contain spaces and ')'; fields after the LAST ') ' begin at field 3.
  _ps_fields=${_ps_stat##*) }
  [ "$_ps_fields" != "$_ps_stat" ] || return 1
  _ps_n=19
  while [ "$_ps_n" -gt 0 ]; do
    case "$_ps_fields" in *' '*) _ps_fields=${_ps_fields#* } ;; *) return 1 ;; esac
    _ps_n=$((_ps_n-1))
  done
  _ps_start=${_ps_fields%% *}
  case "$_ps_start" in ''|*[!0-9]*) _ps_start=; return 1 ;; esac
}
process_start() { process_start_read "$1" && echo "$_ps_start"; }
process_matches() {
  [ -n "$2" ] && process_start_read "$1" && [ "$_ps_start" = "$2" ] || return 1
  if [ -n "${KSH_VERSION:-}${BASH_VERSION:-}" ]; then
    _process_command=
    # NUL-delimited reads preserve argv boundaries without cat/tr subprocesses.
    { while IFS= read -r -d '' _process_arg; do
        _process_command="$_process_command$_process_arg "
      done < "/proc/$1/cmdline"; } 2>/dev/null
  else
    # Portable regression hosts without read -d; never let tr read procfs directly.
    _process_command=$(cat "/proc/$1/cmdline" 2>/dev/null | tr '\000' ' ')
  fi
  process_start_read "$1" && [ "$_ps_start" = "$2" ] || return 1
  case "$_process_command" in *"$3"*) return 0 ;; *) return 1 ;; esac
}
write_pid() { printf '%s %s\n' "$$" "$(process_start $$)" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; }
# Both helpers leave the verified identity in _rp_pid/_rp_start for callers
# that need to act on the same process the check approved.
read_pid_record() {
  _rp_pid=; _rp_start=
  [ -f "$1" ] || return 1
  read -r _rp_pid _rp_start < "$1"
  [ -n "$_rp_pid" ] && [ -n "$_rp_start" ]
}
pid_record_alive() {
  read_pid_record "$1" && process_matches "$_rp_pid" "$_rp_start" "$2"
}
stop_process_tree() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$(process_start "$1")" = "$2" ] || return 0
  for _child_pid in $(ps -A -o PID,PPID 2>/dev/null | awk -v parent="$1" '$2 == parent {print $1}'); do
    ( stop_process_tree "$_child_pid" "$(process_start "$_child_pid")" )
  done
  [ "$(process_start "$1")" != "$2" ] || kill "$1" 2>/dev/null
}
prepare_lock_file() {
  [ -d "$1" ] || return 0
  _old=$(cat "$1/pid" 2>/dev/null)
  if [ -n "$_old" ] && kill -0 "$_old" 2>/dev/null; then
    _old_cmd=$(cat "/proc/$_old/cmdline" 2>/dev/null | tr '\000' ' ')
    case "$_old_cmd" in *rdoc.sh*|*rdoc-agent.sh*) return 1 ;; esac
  fi
  rm -f "$1/pid" && rmdir "$1"
}
operation_lock() {
  mkdir -p "$DATADIR" || return 1
  prepare_lock_file "$DATADIR/operation.lock" || return 1
  exec 8>"$DATADIR/operation.lock" || return 1
  _wait=0
  until lock_fd 8; do
    _wait=$((_wait + 1))
    [ "$_wait" -lt 50 ] || { echo '模块正在执行其他操作，请稍后重试'; return 1; }
    sleep 0.1
  done
}

file_identity() {
  _identity_lower=$1
  case "$1" in /sdcard/*) _identity_lower=/data/media/0/${1#/sdcard/} ;; esac
  [ ! -d "${_identity_lower%/*}" ] || set -- "$_identity_lower"
  stat -c '%d:%i:%s:%y' "$1" 2>/dev/null
}

# Include exact package and package:child, never a similarly named package.
# Android's ps wants uppercase columns; procps needs lowercase and may fail with
# either a non-zero exit or an empty listing, so fall back on an empty result too.
package_pids() {
  _pp_ps=$(ps -A -o PID,ARGS 2>/dev/null)
  [ -n "$_pp_ps" ] || _pp_ps=$(ps -A -o pid,args 2>/dev/null)
  printf '%s\n' "$_pp_ps" | awk -v pkg="$1" '$2 == pkg || index($2,pkg ":") == 1 {print $1}'
}
