# Per-target compatibility policy. Never source profile files as shell code.
compat_value() {
  _cv=$(sed -n "s/^$2=//p" "$DATADIR/compat/$1" 2>/dev/null | tail -1)
  if [ "$2" = frida_preload ]; then
    [ -n "$_cv" ] && echo "$_cv"
    return 0
  fi
  case "$2:$_cv" in
    hook_policy:legacy|deployment_name:original|deployment_name:khronos|deployment_name:random) echo "$_cv" ;;
    hook_policy:*) echo auto ;;
    deployment_name:*) echo parasite ;;
    frida_rename:0) echo 0 ;;
    frida_rename:*) echo 1 ;;
    frida_unhook:|frida_unhook:*[!0-9]*) echo 0 ;;
    frida_unhook:*) echo "$_cv" ;;
  esac
}

cmd_compat_set() {
  _cp=$1; _ck=$2; _cv=$3
  [ "$_ck" != hook_policy ] || layer_has short_hook || { echo '当前捕获层未确认短入口 Hook 扩展，需要 bundled'; return 1; }
  valid_package "$_cp" || return 1
  case " $TARGETS " in *" $_cp "*) ;; *) echo 'target not configured'; return 1 ;; esac
  case "$_ck:$_cv" in
    hook_policy:auto|hook_policy:legacy|deployment_name:parasite|deployment_name:original|deployment_name:khronos|deployment_name:random) ;;
    frida_preload:) ;;
    frida_preload:*[!A-Za-z0-9._-]*) echo 'frida_preload must be empty or a library basename'; return 1 ;;
    frida_preload:*) [ "${#_cv}" -le 128 ] || { echo 'frida_preload basename too long'; return 1; } ;;
    frida_rename:0|frida_rename:1) ;;
    frida_unhook:) ;;
    frida_unhook:0|frida_unhook:00|frida_unhook:000) ;;
    frida_unhook:[1-9]|frida_unhook:[1-9][0-9]|frida_unhook:[1-5][0-9][0-9]|frida_unhook:600) ;;
    frida_unhook:*) echo 'frida_unhook must be 0-600 seconds'; return 1 ;;
    *) echo 'invalid compatibility policy'; return 1 ;;
  esac
  armed_any && { echo '请先解除附加，修改后重新附加并启动生效'; return 1; }
  mkdir -p "$DATADIR/compat"
  _cf=$DATADIR/compat/$_cp
  { grep -v "^$_ck=" "$_cf" 2>/dev/null; printf '%s=%s\n' "$_ck" "$_cv"; } > "$_cf.tmp"
  mv "$_cf.tmp" "$_cf" || return 1
  echo "$_cp: $_ck=$_cv"
}

# Stream session records: Android's external printf cannot accept a log-sized argument.
compat_runtime_status() {
  _cr_pid=$(printf '%06d' "$2")
  awk -v pid="RDOC $_cr_pid:" '
    BEGIN { policy="unknown"; hook="unknown" }
    index($0, pid) {
      if (match($0, /PARASITE_COMPAT policy=[a-z]+ vulkan=[a-z]+/)) {
        split(substr($0, RSTART, RLENGTH), fields, " ")
        policy=fields[2]; sub(/^policy=/, "", policy)
        hook=fields[3]; sub(/^vulkan=/, "", hook)
      }
      if ($0 ~ /VKINJECT:.*engine=\047Unity\047/) unity=1
      if (index($0, "Initialised capture layer in Vulkan instance")) vk=1
      if (index($0, "Initialising Android GLES layer")) gl=1
      if (index($0, "Adding OpenGLES frame capturer")) capturer=1
    }
    END {
      capture="unknown"; api="unknown"
      if (unity && vk) { capture="observed"; api="vulkan" }
      else if (gl && capturer) { capture="observed"; api="gles" }
      printf "%s %s %s %s\n", policy, hook, capture, api
    }
  ' "$1"
}

compat_status() {
  _cs_pkg=$(first_target)
  _cs_lib=$(app_libdir "$_cs_pkg")
  _cs_path=$(deployed_layer "$_cs_lib")
  _cs_pid=$(_first_target_pid)
  _cs_policy=unknown; _cs_hook=unknown; _cs_capture=unknown; _cs_api=unknown
  # Read only the newest session, and only records belonging to the live PID.
  _cs_log=$(ls -t /sdcard/Android/media/"$_cs_pkg"/files/RenderDoc/RenderDoc_app_*.log 2>/dev/null | head -1)
  if [ -n "$_cs_pid" ] && [ -f "$_cs_log" ]; then
    # Only four bounded tokens return to the shell, regardless of session size.
    _cs_result=$(compat_runtime_status "$_cs_log" "$_cs_pid")
    if [ -n "$_cs_result" ]; then
      read -r _cs_policy _cs_hook _cs_capture _cs_api <<EOF
$_cs_result
EOF
    fi
  fi
  _cs_effective=$(compat_value "$_cs_pkg" hook_policy)
  if ! layer_has short_hook; then _cs_effective=unsupported; _cs_policy=unsupported; _cs_hook=unsupported; fi
  printf '{"package":"%s","hook_policy":"%s","deployment_name":"%s","frida_preload":"%s","frida_rename":"%s","frida_unhook":"%s","deployed_file":"%s","runtime_policy":"%s","runtime_hook":"%s","engine_capture":"%s","graphics_api":"%s","pid":"%s","effective_hook_policy":"%s"}' \
    "$(json_escape "$_cs_pkg")" "$(compat_value "$_cs_pkg" hook_policy)" \
    "$(compat_value "$_cs_pkg" deployment_name)" "$(json_escape "$(compat_value "$_cs_pkg" frida_preload)")" \
    "$(compat_value "$_cs_pkg" frida_rename)" "$(compat_value "$_cs_pkg" frida_unhook)" "$(json_escape "${_cs_path##*/}")" \
    "$_cs_policy" "$_cs_hook" "$_cs_capture" "$_cs_api" "$_cs_pid" "$_cs_effective"
}
