#!/system/bin/sh
# Sources are configuration, deployments are immutable records. Never source metadata.
LAYERDIR=$DATADIR/layers
BUNDLED=$MODDIR/tools/libVkLayer_GLES_RenderDoc.so
# Unset means "not configured yet" and defaults to bundled; an explicitly empty
# value is a broken selection and must fail layer_source_valid below.
if [ "${layer_source+set}" = set ]; then LAYER_SOURCE=$layer_source; else LAYER_SOURCE=bundled; fi
LAYER_PACKAGE=${layer_package:-}
layer_source_valid() { case "$LAYER_SOURCE" in bundled|extended) return 0 ;; *) return 1 ;; esac; }
layer_source_error() { printf '捕获层来源无效：%s（应为 bundled|extended）' "$LAYER_SOURCE"; }
# Prepare outputs are internal state, never caller input. Clear inherited values so a
# status query or capability check cannot be steered by an exported LP_PATH/LP_HASH.
LP_INPUT=; LP_PACKAGE=; LP_VERSION=; LP_CODE=; LP_APKS=; LP_PATH=; LP_HASH=; LP_CAPS=
layer_known_hash() { cat "$MODDIR/tools/BUNDLED_SHA256" 2>/dev/null; }
layer_hash() { file_sha "$1"; }
layer_caps() {
  _lc_hash=$1
  if [ -n "$_lc_hash" ] && [ "$_lc_hash" = "$(layer_known_hash)" ]; then
    printf '{"prop_trigger":true,"overlay_control":true,"short_hook":true}'
  else printf '{"prop_trigger":false,"overlay_control":false,"short_hook":false}'; fi
}
layer_check_hash() { printf '%s' "$LR_CHECK" | sed -n 's/.*"sha256":"\([0-9a-f]*\)".*/\1/p'; }
layer_record_value() { sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -1; }
layer_resolve() {
  LR_PACKAGE=$1; LR_INPUT=; LR_VERSION=; LR_ERROR=
  case "$1" in org.renderdoc.renderdoccmd.*) valid_package "$1" >/dev/null || return 1 ;; *) LR_ERROR='不是 RenderDocCmd 包'; return 1 ;; esac
  LR_APKS=$(pm path "$1" 2>/dev/null | tr -d '\r' | sed -n 's/^package://p')
  [ -n "$LR_APKS" ] || { LR_ERROR='所选 RenderDocCmd 未安装'; return 1; }
  LR_VERSION=$(dumpsys package "$1" 2>/dev/null | sed -n 's/^[[:space:]]*versionName=//p' | head -1)
  LR_CODE=$(dumpsys package "$1" 2>/dev/null | sed -n 's/^[[:space:]]*versionCode=\([0-9]*\).*/\1/p' | head -1)
  _lr_first=$(printf '%s\n' "$LR_APKS" | head -1)
  _lr_so=$(dirname "$_lr_first")/lib/arm64/libVkLayer_GLES_RenderDoc.so
  if [ -f "$_lr_so" ]; then
    LR_INPUT=$_lr_so
    if LR_CHECK=$("$MODDIR/bin/rdoc-layer" inspect "$LR_INPUT" 2>&1); then return 0; fi
    LR_ERROR=$LR_CHECK; return 1
  fi
  while IFS= read -r _lr_apk; do
    if LR_CHECK=$("$MODDIR/bin/rdoc-layer" inspect "$_lr_apk" 2>&1); then LR_INPUT=$_lr_apk; return 0; fi
    LR_ERROR=$LR_CHECK
  done <<EOF
$LR_APKS
EOF
  LR_ERROR="无可用 ARM64 SO：$LR_ERROR"; return 1
}
layer_packages() { pm list packages org.renderdoc.renderdoccmd. 2>/dev/null | tr -d '\r' | sed -n 's/^package://p' | sort -u; }
layer_scan() {
  printf '{"candidates":['; _ls_sep=
  for _ls_pkg in $(layer_packages); do
    _ls_valid=false; _ls_hash=; _ls_size=0
    if layer_resolve "$_ls_pkg"; then
      _ls_valid=true; _ls_hash=$(layer_check_hash)
      _ls_size=$(printf '%s' "$LR_CHECK" | sed -n 's/.*"size":\([0-9]*\).*/\1/p')
    fi
    printf '%s{"package":"%s","version":"%s","version_code":"%s","input":"%s","size":%s,"sha256":"%s","valid":%s,"reason":"%s"}' \
      "$_ls_sep" "$(json_escape "$_ls_pkg")" "$(json_escape "$LR_VERSION")" "$LR_CODE" "$(json_escape "$LR_INPUT")" "${_ls_size:-0}" "$_ls_hash" "$_ls_valid" "$(json_escape "$LR_ERROR")"
    _ls_sep=,
  done
  printf ']}\n'
}
layer_busy() {
  armed_any && return 0
  pid_record_alive "$TARGETDIR/worker.pid" rdoc-control && return 0
  for _lb_pkg in $TARGETS; do
    for _lb_pid in $(package_pids "$_lb_pkg"); do
      grep -qE 'libVkLayer_(Parasite|ParasiteFrida|P[0-9a-f]+|GLES_RenderDoc|khronos_validation|GLES_[0-9a-f]+)\.so|librs[0-9a-f]+\.so|libfrida_gadget\.so' "/proc/$_lb_pid/maps" 2>/dev/null && return 0
    done
  done
  return 1
}
layer_select() {
  layer_busy && { echo '请先解除全部目标附加并断开连接，再切换来源'; return 1; }
  case "$1" in bundled|extended) ;; *) echo 'source must be bundled|extended'; return 1 ;; esac
  _select_source=$1; _select_package=${2:-$LAYER_PACKAGE}
  if [ "$1" = extended ] && [ -z "$_select_package" ]; then
    _select_count=0
    for _select_pkg in $(layer_packages); do
      if layer_resolve "$_select_pkg"; then _select_count=$((_select_count+1)); _select_package=$_select_pkg; fi
    done
    [ "$_select_count" -le 1 ] || { echo '存在多个外部来源，请选择 RenderDocCmd 包'; return 1; }
  fi
  if [ -n "$_select_package" ]; then
    case "$_select_package" in org.renderdoc.renderdoccmd.*) valid_package "$_select_package" || return 1 ;; *) return 1 ;; esac
  fi
  mkdir -p "$DATADIR" || return 1
  { grep -vE '^(layer_source|layer_package)=' "$CONF" 2>/dev/null; printf 'layer_source=%s\nlayer_package=%s\n' "$_select_source" "$_select_package"; } > "$CONF.layer.tmp" || return 1
  mv -f "$CONF.layer.tmp" "$CONF" || return 1
  LAYER_SOURCE=$_select_source; LAYER_PACKAGE=$_select_package
  layer_status
}
layer_prepare() {
  layer_source_valid || { echo "ERROR: $(layer_source_error)"; return 1; }
  LP_INPUT=$BUNDLED; LP_PACKAGE=; LP_VERSION=; LP_CODE=; LP_APKS=
  if [ "$LAYER_SOURCE" = extended ]; then
    if [ -z "$LAYER_PACKAGE" ]; then
      _lp_count=0
      for _lp_pkg in $(layer_packages); do if layer_resolve "$_lp_pkg"; then _lp_count=$((_lp_count+1)); LAYER_PACKAGE=$_lp_pkg; fi; done
      [ "$_lp_count" = 1 ] || { echo '未扫描到可使用的 SO，或存在多个候选，请重新扫描并选择'; return 1; }
      layer_select extended "$LAYER_PACKAGE" >/dev/null || return 1
    fi
    layer_resolve "$LAYER_PACKAGE" || { echo "$LR_ERROR"; return 1; }
    LP_INPUT=$LR_INPUT; LP_PACKAGE=$LR_PACKAGE; LP_VERSION=$LR_VERSION; LP_CODE=$LR_CODE; LP_APKS=$LR_APKS
  fi
  [ -f "$LP_INPUT" ] || { echo '捕获层不可用'; return 1; }
  _lp_signature=$(stat -c '%d:%i:%s:%y' "$LP_INPUT") || return 1
  _lp_source_hash=$(layer_hash "$LP_INPUT"); [ -n "$_lp_source_hash" ] || return 1
  _lp_expected_hash=$_lp_source_hash
  case "$LP_INPUT" in *.apk) _lp_expected_hash=$(layer_check_hash) ;; esac
  [ -n "$_lp_expected_hash" ] || { echo '来源内容哈希不可用'; return 1; }
  if [ "$LAYER_SOURCE" = bundled ] && [ "$_lp_source_hash" != "$(layer_known_hash)" ]; then echo '内置 SO 哈希与构建清单不匹配'; return 1; fi
  mkdir -p "$LAYERDIR" || return 1; chmod 700 "$LAYERDIR"
  _lp_temp=$LAYERDIR/prepared.$$.tmp
  [ ! -e "$_lp_temp" ] || { echo '暂存文件冲突，请重试'; return 1; }
  "$MODDIR/bin/rdoc-layer" prepare "$LP_INPUT" "$_lp_temp" || return 1
  if [ "$(stat -c '%d:%i:%s:%y' "$LP_INPUT")" != "$_lp_signature" ] || [ "$(layer_hash "$LP_INPUT")" != "$_lp_source_hash" ]; then rm -f "$_lp_temp"; echo '来源文件变化，本次注入已中止'; return 1; fi
  if [ "$LAYER_SOURCE" = extended ]; then
    _lp_saved_input=$LP_INPUT
    if ! layer_resolve "$LP_PACKAGE" || [ "$LR_INPUT" != "$_lp_saved_input" ] || [ "$LR_VERSION" != "$LP_VERSION" ] || [ "$LR_CODE" != "$LP_CODE" ] || [ "$LR_APKS" != "$LP_APKS" ]; then
      rm -f "$_lp_temp"; echo 'RenderDocCmd 更新，本次注入已中止'; return 1
    fi
  fi
  LP_HASH=$(layer_hash "$_lp_temp"); [ -n "$LP_HASH" ] || { rm -f "$_lp_temp"; return 1; }
  [ "$LP_HASH" = "$_lp_expected_hash" ] || { rm -f "$_lp_temp"; echo '复制内容与已校验来源不同，本次注入已中止'; return 1; }
  LP_CAPS=$(layer_caps "$LP_HASH")
  _lp_final=$LAYERDIR/$LP_HASH.so
  if [ -L "$_lp_final" ] || { [ -e "$_lp_final" ] && [ ! -f "$_lp_final" ]; }; then
    rm -f "$_lp_temp"; echo '暂存产物路径异常，请清理后重试'; return 1
  fi
  if [ -f "$_lp_final" ]; then
    cmp -s "$_lp_temp" "$_lp_final" || { rm -f "$_lp_temp"; return 1; }
    rm -f "$_lp_temp"
  else
    mv "$_lp_temp" "$_lp_final" || return 1
  fi
  [ -f "$_lp_final" ] && [ ! -L "$_lp_final" ] || { echo '暂存产物不可用'; return 1; }
  LP_PATH=$_lp_final
  chmod 600 "$LP_PATH" || { LP_PATH=; return 1; }
}
layer_deployed_record() {
  printf 'source=%s\npackage=%s\nversion=%s\nsha256=%s\n' "$LAYER_SOURCE" "$LP_PACKAGE" "$LP_VERSION" "$LP_HASH"
}
layer_runtime_hash() {
  layer_source_valid || return 1
  [ -z "$LP_HASH" ] || { printf '%s\n' "$LP_HASH"; return; }
  _lrh_lib=$(app_libdir "$ACTIVE_TARGET")
  _lrh_file=$(deployed_layer "$_lrh_lib")
  if [ -n "$_lrh_file" ]; then layer_record_value "$_lrh_lib/parasite-layer.conf" sha256
  elif [ "$LAYER_SOURCE" = bundled ]; then layer_hash "$BUNDLED"
  elif [ -n "$LAYER_PACKAGE" ] && layer_resolve "$LAYER_PACKAGE"; then
    layer_check_hash
  fi
}
layer_has() { layer_caps "$(layer_runtime_hash)" | grep -q "\"$1\":true"; }
layer_effective_mode() { if layer_has prop_trigger; then echo "$TRIGGER_MODE"; else echo socket; fi; }
# Cheap overview never hashes SOs or invokes the native checker.
layer_overview() {
  _lov_available=false; _lov_reason=; _lov_hash=
  if ! layer_source_valid; then
    _lov_reason=$(layer_source_error)
  elif [ "$LAYER_SOURCE" = bundled ]; then
    if [ -f "$BUNDLED" ]; then _lov_available=true; _lov_hash=$(layer_known_hash); else _lov_reason='内置 SO 缺失'; fi
  elif [ -n "$LAYER_PACKAGE" ] && [ -n "$(pm path "$LAYER_PACKAGE" 2>/dev/null)" ]; then _lov_available=true
  else _lov_reason='未扫描到可使用的 SO，请扫描并选择'; fi
  _lov_deployments=
  _lov_lib=$(app_libdir "$ACTIVE_TARGET"); _lov_file=$(deployed_layer "$_lov_lib")
  if [ -n "$_lov_file" ] && [ -f "$_lov_lib/parasite-layer.conf" ]; then
    _lov_record=$_lov_lib/parasite-layer.conf
    _lov_dep_hash=$(layer_record_value "$_lov_record" sha256)
    _lov_deployments=$(printf '{"target":"%s","source":"%s","package":"%s","version":"%s","sha256":"%s","features":%s}' \
      "$(json_escape "$ACTIVE_TARGET")" "$(json_escape "$(layer_record_value "$_lov_record" source)")" \
      "$(json_escape "$(layer_record_value "$_lov_record" package)")" "$(json_escape "$(layer_record_value "$_lov_record" version)")" "$_lov_dep_hash" "$(layer_caps "$_lov_dep_hash")")
    if layer_source_valid; then _lov_hash=$_lov_dep_hash; fi
  fi
  _lov_caps=$(layer_caps "$_lov_hash"); _lov_mode=socket
  printf '%s' "$_lov_caps" | grep -q '"prop_trigger":true' && _lov_mode=$TRIGGER_MODE
  printf '{"source":"%s","package":"%s","available":%s,"reason":"%s","features":%s,"effective_trigger_mode":"%s","protocol":"pending_handshake","deployments":[%s]}' "$(json_escape "$LAYER_SOURCE")" "$(json_escape "$LAYER_PACKAGE")" "$_lov_available" "$(json_escape "$_lov_reason")" "$_lov_caps" "$_lov_mode" "$_lov_deployments"
}
layer_status() {
  _lst_available=false; _lst_reason=; _lst_input=; _lst_version=; _lst_hash=
  if ! layer_source_valid; then
    _lst_reason=$(layer_source_error)
  elif [ "$LAYER_SOURCE" = bundled ]; then
    _lst_input=$BUNDLED
    _lst_hash=$(layer_hash "$BUNDLED")
    if [ -n "$_lst_hash" ] && [ "$_lst_hash" = "$(layer_known_hash)" ]; then _lst_available=true; else _lst_reason='内置 SO 与构建清单不匹配'; fi
  elif [ -z "$LAYER_PACKAGE" ]; then _lst_reason='未扫描到可使用的 SO，请扫描并选择 RenderDocCmd'
  elif layer_resolve "$LAYER_PACKAGE"; then
    _lst_available=true; _lst_input=$LR_INPUT; _lst_version=$LR_VERSION
    _lst_hash=$(layer_check_hash)
  else _lst_input=; _lst_reason=$LR_ERROR; fi
  # features describe the layer that is actually in effect: a deployed record wins over
  # the selected source, matching effective_trigger_mode and layer_overview.
  _lst_caps=$(layer_caps "$(layer_runtime_hash)"); _lst_busy=false; layer_busy && _lst_busy=true
  printf '{"source":"%s","package":"%s","version":"%s","input":"%s","sha256":"%s","available":%s,"locked":%s,"reason":"%s","features":%s,"effective_trigger_mode":"%s","protocol":"pending_handshake","deployments":[' \
    "$(json_escape "$LAYER_SOURCE")" "$(json_escape "$LAYER_PACKAGE")" "$(json_escape "$_lst_version")" "$(json_escape "$_lst_input")" "$_lst_hash" "$_lst_available" "$_lst_busy" "$(json_escape "$_lst_reason")" "$_lst_caps" "$(layer_effective_mode)"
  _lst_sep=
  for _lst_pkg in $TARGETS; do
    _lst_lib=$(app_libdir "$_lst_pkg"); _lst_file=$(deployed_layer "$_lst_lib")
    [ -n "$_lst_file" ] || continue
    _lst_record=$_lst_lib/parasite-layer.conf; _lst_dhash=$(layer_record_value "$_lst_record" sha256)
    printf '%s{"target":"%s","source":"%s","package":"%s","version":"%s","sha256":"%s","features":%s}' "$_lst_sep" "$_lst_pkg" \
      "$(json_escape "$(layer_record_value "$_lst_record" source)")" "$(json_escape "$(layer_record_value "$_lst_record" package)")" "$(json_escape "$(layer_record_value "$_lst_record" version)")" "$_lst_dhash" "$(layer_caps "$_lst_dhash")"
    _lst_sep=,
  done
  printf ']}\n'
}
cmd_layer() {
  case "$1" in
    scan) layer_scan ;;
    status) layer_status ;;
    select)
      [ ! -f "$DATADIR/stopping" ] || { echo 'Module is stopping'; return 1; }
      operation_lock || return 1
      shift
      if layer_select "$@"; then
        set_card "$(card_text)"
      else
        return $?
      fi ;;
    *) echo 'usage: layer scan|status|select bundled|select extended [PACKAGE]'; return 1 ;;
  esac
}
