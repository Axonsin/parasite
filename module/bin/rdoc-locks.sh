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
process_start() { sed 's/^.*) //' "/proc/$1/stat" 2>/dev/null | awk '{print $20}'; }
process_matches() {
  [ -n "$1" ] && [ -n "$2" ] && [ "$(process_start "$1")" = "$2" ] || return 1
  # Never feed procfs directly to Android tr: exit during read can spin on EIO.
  _process_command=$(cat "/proc/$1/cmdline" 2>/dev/null | tr '\000' ' ')
  [ "$(process_start "$1")" = "$2" ] || return 1
  case "$_process_command" in *"$3"*) return 0 ;; *) return 1 ;; esac
}
write_pid() { printf '%s %s\n' "$$" "$(process_start $$)" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; }
pid_record_alive() {
  [ -f "$1" ] || return 1
  read -r _pr_pid _pr_start < "$1"
  process_matches "$_pr_pid" "$_pr_start" "$2"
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
  _identity_lower=$(printf '%s' "$1" | sed 's|^/sdcard/|/data/media/0/|')
  [ ! -d "$(dirname "$_identity_lower")" ] || set -- "$_identity_lower"
  stat -c '%d:%i:%s:%y' "$1" 2>/dev/null
}

# Include exact package and package:child, never a similarly named package.
package_pids() {
  ps -A -o PID,ARGS 2>/dev/null | awk -v pkg="$1" '$2 == pkg || index($2,pkg ":") == 1 {print $1}'
}
