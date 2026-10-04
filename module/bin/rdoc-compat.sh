# Per-target compatibility policy. Never source profile files as shell code.
compat_value() {
  _cv=$(sed -n "s/^$2=//p" "$DATADIR/compat/$1" 2>/dev/null | tail -1)
  case "$2:$_cv" in
    hook_policy:legacy|deployment_name:original|deployment_name:khronos|deployment_name:random) echo "$_cv" ;;
    hook_policy:*) echo auto ;;
    deployment_name:*) echo parasite ;;
  esac
}

cmd_compat_set() {
  _cp=$1; _ck=$2; _cv=$3
  valid_package "$_cp" || return 1
  case " $TARGETS " in *" $_cp "*) ;; *) echo 'target not configured'; return 1 ;; esac
  case "$_ck:$_cv" in
    hook_policy:auto|hook_policy:legacy|deployment_name:parasite|deployment_name:original|deployment_name:khronos|deployment_name:random) ;;
    *) echo 'invalid compatibility policy'; return 1 ;;
  esac
  armed_any && { echo '请先解除武装，修改后重新武装并启动生效'; return 1; }
  mkdir -p "$DATADIR/compat"
  _cf=$DATADIR/compat/$_cp
  { grep -v "^$_ck=" "$_cf" 2>/dev/null; printf '%s=%s\n' "$_ck" "$_cv"; } > "$_cf.tmp"
  mv "$_cf.tmp" "$_cf" || return 1
  echo "$_cp: $_ck=$_cv"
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
    _cs_records=$(grep -a "RDOC $(printf '%06d' "$_cs_pid"):" "$_cs_log")
    _cs_result=$(printf '%s\n' "$_cs_records" | sed -n 's/.*PARASITE_COMPAT policy=\([a-z]*\) vulkan=\([a-z]*\).*/\1 \2/p' | tail -1)
    if [ -n "$_cs_result" ]; then
      _cs_policy=${_cs_result% *}; _cs_hook=${_cs_result#* }
    fi
    # hwui/Chromium initialization alone is not proof of engine injection.
    if printf '%s\n' "$_cs_records" | grep -q "VKINJECT:.*engine='Unity'" &&
       printf '%s\n' "$_cs_records" | grep -q 'Initialised capture layer in Vulkan instance'; then
      _cs_capture=observed; _cs_api=vulkan
    elif printf '%s\n' "$_cs_records" | grep -q 'Initialising Android GLES layer' &&
         printf '%s\n' "$_cs_records" | grep -q 'Adding OpenGLES frame capturer'; then
      # GLES games never produce VKINJECT engine records: layering loads the library
      # through the EGL loader, so layer init plus a registered GL capturer is the
      # GLES-side proof that engine frames are being intercepted.
      _cs_capture=observed; _cs_api=gles
    fi
  fi
  printf '{"package":"%s","hook_policy":"%s","deployment_name":"%s","deployed_file":"%s","runtime_policy":"%s","runtime_hook":"%s","engine_capture":"%s","graphics_api":"%s","pid":"%s"}' \
    "$(json_escape "$_cs_pkg")" "$(compat_value "$_cs_pkg" hook_policy)" \
    "$(compat_value "$_cs_pkg" deployment_name)" "$(json_escape "${_cs_path##*/}")" \
    "$_cs_policy" "$_cs_hook" "$_cs_capture" "$_cs_api" "$_cs_pid"
}
