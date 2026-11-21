#!/system/bin/sh
# Read-only supplement to status. Never source build records as shell code.
cmd_about() {
  _about_record="$MODDIR/tools/BUILD_INFO.json"
  _about_data=""
  _about_record_state=missing
  if [ -f "$_about_record" ]; then
    _about_bytes=$(stat -c %s "$_about_record" 2>/dev/null)
    if [ "${_about_bytes:-0}" -gt 0 ] && [ "$_about_bytes" -le 262144 ]; then
      _about_data=$(base64 < "$_about_record" 2>/dev/null | tr -d '\r\n')
      _about_record_state=present
      [ -n "$_about_data" ] || _about_record_state=unreadable
    else
      _about_record_state=invalid_size
    fi
  fi
  # SurfaceFlinger is a system report, not a Vulkan device probe. Keep one bounded line.
  _about_gles=$(timeout 3 dumpsys SurfaceFlinger 2>/dev/null | grep -m 1 'GLES:' | tr -d '\r\n\t')
  _about_selinux=$(getenforce 2>/dev/null | tr -d '\r\n')
  _about_kernel=$(uname -r 2>/dev/null | tr -d '\r\n')
  # about is read-only: status normally refreshes the catalog cache file, so suppress that.
  RDOC_CATALOG_READONLY=1
  export RDOC_CATALOG_READONLY
  _about_status=$(cmd_status) || return 1
  cat <<EOF
{"schema":1,"status":$_about_status,
"module_details":{"name":"$(json_escape "$(grep -a '^name=' "$MODDIR/module.prop" | cut -d= -f2-)")","version_code":"$(grep -a '^versionCode=' "$MODDIR/module.prop" | cut -d= -f2)","author":"$(json_escape "$(grep -a '^author=' "$MODDIR/module.prop" | cut -d= -f2-)")","config_dir":"$(json_escape "$DATADIR")","log_dir":"$(json_escape "$LOG_DIR_VIEW")"},
"environment":{"kernel":"$(json_escape "$_about_kernel")","selinux":"$(json_escape "$_about_selinux")","gles":"$(json_escape "$_about_gles")","graphics_source":"SurfaceFlinger 系统报告"},
"build_record_state":"$_about_record_state","build_info_base64":"$_about_data"}
EOF
}
