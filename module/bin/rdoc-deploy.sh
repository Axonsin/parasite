#!/system/bin/sh
# All-target transaction: backups and the journal survive an unsuccessful rollback.
deployment_snapshot() {
  mkdir -p "$1/props" "$1/settings" || return 1
  for _dp in ro.force.debuggable debug.gles.layers debug.vulkan.layers debug.rdoc.IGNORE_LAYERS debug.rdoc.injectfrom debug.rdoc.foreigndestroy debug.rdoc.capturenow debug.rdoc.overlay; do
    getprop "$_dp" > "$1/props/$_dp" || return 1
  done
  for _dk in enable_gpu_debug_layers gpu_debug_app gpu_debug_layer_app gpu_debug_layers gpu_debug_layers_gles; do
    settings get global "$_dk" > "$1/settings/$_dk" || return 1
  done
}
deployment_restore_props() {
  _dr_fail=0
  for _dr_file in "$1/props"/*; do
    [ -f "$_dr_file" ] || continue
    prop_set "$(basename "$_dr_file")" "$(cat "$_dr_file")" || _dr_fail=1
  done
  for _dr_file in "$1/settings"/*; do
    [ -f "$_dr_file" ] || continue
    _dr_value=$(cat "$_dr_file")
    if [ "$_dr_value" = null ] || [ -z "$_dr_value" ]; then settings delete global "$(basename "$_dr_file")";
    else settings put global "$(basename "$_dr_file")" "$_dr_value"; fi || _dr_fail=1
  done
  return "$_dr_fail"
}
deployment_rollback() {
  _rollback_fail=0
  for _rb_target in "$1/targets"/*; do
    [ -d "$_rb_target" ] || continue
    _rb_pkg=$(basename "$_rb_target")
    if [ -n "$(package_pids "$_rb_pkg")" ]; then
      am force-stop "$_rb_pkg" && [ -z "$(package_pids "$_rb_pkg")" ] || { _rollback_fail=1; continue; }
    fi
    _rb_lib=$(cat "$_rb_target/libdir")
    remove_deployed_layer "$_rb_lib" || _rollback_fail=1
    for _rb_file in "$_rb_target/files"/*; do
      [ -f "$_rb_file" ] || continue
      cp -p "$_rb_file" "$_rb_lib/$(basename "$_rb_file")" || _rollback_fail=1
      chcon u:object_r:apk_data_file:s0 "$_rb_lib/$(basename "$_rb_file")" 2>/dev/null || true
    done
  done
  deployment_restore_props "$1" || _rollback_fail=1
  return "$_rollback_fail"
}
cmd_arm() {
  _arm_pkgs=$*; [ -n "$_arm_pkgs" ] || _arm_pkgs=$(first_target)
  # a running reinstall replaces the app dir; a layer deployed into it now would be wiped
  repair_active && { echo 'ERROR: repair_busy: 安装修复进行中，请等待完成后再附加'; return 1; }
  layer_prepare || return 1
  frida_prepare || return 1
  _arm_tx=$DATADIR/deployment-transaction
  recover_deployment || return 1
  mkdir -p "$_arm_tx/targets" || return 1
  deployment_snapshot "$_arm_tx" || return 1
  for _arm_pkg in $_arm_pkgs; do
    valid_package "$_arm_pkg" || return 1
    case " $TARGETS " in *" $_arm_pkg "*) ;; *) echo 'ERROR: target not configured'; return 1 ;; esac
    _arm_lib=$(app_libdir "$_arm_pkg")
    [ -d "$_arm_lib" ] || { echo "ERROR: $_arm_pkg not installed with arm64 libraries"; return 1; }
    _arm_backup=$_arm_tx/targets/$_arm_pkg
    mkdir -p "$_arm_backup/files" || return 1
    printf '%s\n' "$_arm_lib" > "$_arm_backup/libdir"
    _arm_existing=$(deployed_layer "$_arm_lib")
    # frida files: whatever the previous deployment recorded (rolled aliases), plus confs;
    # the record must be read BEFORE _cmd_arm_impl removes and re-rolls the deployment
    for _arm_file in "$_arm_existing" "$_arm_lib/parasite-layer.conf" "$_arm_lib/parasite-compat.conf" \
      "$_arm_lib/libVkLayer_GLES_RenderDoc.so" "$_arm_lib/libVkLayer_Parasite.so" "$_arm_lib/$FRIDA_CONF" \
      $(frida_deployed_files "$_arm_lib" | sed "s|^|$_arm_lib/|"); do
      [ ! -f "$_arm_file" ] || cp -p "$_arm_file" "$_arm_backup/files/" || return 1
    done
  done
  for _arm_pkg in $_arm_pkgs; do
    if [ -n "$(package_pids "$_arm_pkg")" ]; then
      am force-stop "$_arm_pkg" && [ -z "$(package_pids "$_arm_pkg")" ] || { echo "ERROR: $_arm_pkg stop failed"; return 1; }
    fi
  done
  touch "$_arm_tx/committing" || return 1
  if _cmd_arm_impl $_arm_pkgs; then
    # The old implementation treated partial success as success; every target must exist.
    _arm_success=1
    for _arm_pkg in $_arm_pkgs; do deployed_layer "$(app_libdir "$_arm_pkg")" >/dev/null || _arm_success=0; done
    if [ "$FRIDA" = 1 ]; then
      for _arm_pkg in $_arm_pkgs; do frida_deployed "$(app_libdir "$_arm_pkg")" >/dev/null || _arm_success=0; done
    fi
    if [ "$_arm_success" = 1 ]; then rm -rf "$_arm_tx"; return 0; fi
  fi
  deployment_rollback "$_arm_tx" && rm -rf "$_arm_tx"
  echo 'ERROR: deployment failed; previous deployment/settings restored (journal retained if rollback failed)'
  return 1
}
cmd_disarm() {
  target_stop || return 1
  _disarm_pkgs=$*; [ -n "$_disarm_pkgs" ] || _disarm_pkgs=$TARGETS
  _disarm_fail=0
  for _disarm_pkg in $_disarm_pkgs; do
    if [ -n "$(package_pids "$_disarm_pkg")" ]; then
      if ! am force-stop "$_disarm_pkg" || [ -n "$(package_pids "$_disarm_pkg")" ]; then
        echo "ERROR: $_disarm_pkg stop failed"; _disarm_fail=1; continue
      fi
    fi
    _disarm_lib=$(app_libdir "$_disarm_pkg")
    [ -n "$_disarm_lib" ] || continue
    # audit before removal: the rolled frida names/port live only in the lib-dir conf
    _dd_frida=$(frida_deployed_files "$_disarm_lib" 2>/dev/null | tr '\n' ' ')
    [ -z "$_dd_frida" ] || daily_log frida "disarmed pkg=$_disarm_pkg removed=$(printf '%s' "$_dd_frida" | tr -s ' ' ' ')"
    if ! remove_deployed_layer "$_disarm_lib" || deployed_layer "$_disarm_lib" >/dev/null; then
      echo "ERROR: $_disarm_pkg removal failed"; _disarm_fail=1
    fi
  done
  [ "$_disarm_fail" = 0 ] || return 1
  _cmd_disarm_impl $_disarm_pkgs || return 1
  # The games are stopped by now, so no layer log fd is open: prune the expired ones
  # without ever letting a best-effort cleanup fail the disarm.
  layer_log_sweep
}

recover_deployment() {
  _recover_tx=$DATADIR/deployment-transaction
  [ -d "$_recover_tx" ] || return 0
  if [ -f "$_recover_tx/committing" ]; then
    deployment_rollback "$_recover_tx" || { echo 'ERROR: deployment recovery incomplete; journal retained'; return 1; }
  fi
  rm -rf "$_recover_tx"
}
