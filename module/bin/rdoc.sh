#!/system/bin/sh
# Parasite - on-device control script.
#
# Everything the WebUI, action.sh and the PC-side scripts do goes through here, so there is one
# implementation of "what does armed mean". Runs as root (KSU WebUI exec / action.sh / su).
#
#   rdoc.sh status              print a JSON snapshot (the WebUI renders this)
#   rdoc.sh health              print the aggregated module health JSON
#   rdoc.sh card                refresh the manager card (health + attach + target)
#   rdoc.sh arm [pkg ...]       deploy the layer into the target app's native lib dir + set props
#   rdoc.sh disarm [pkg ...]    remove the layer and restore props/settings
#   rdoc.sh trigger [frames]    ask the in-process layer for a capture (on-device, no PC)
#   rdoc.sh captures [n]        list capture files in the app's RenderDoc folder
#   rdoc.sh collect [full|quick]  move finished captures into the console's RenderDoc folder
#   rdoc.sh log [n]             tail the layer's logcat lines
#   rdoc.sh set <key> <value>   update config (targets|settings_gate|force_debuggable|...)
#
# Config lives in /data/adb/parasite/config.sh (not in the module dir, so a module update does
# not reset it). Everything is best-effort-or-verify: KSU's su is denied setattr on the app's
# lib dir on some ROMs, so chown/chmod/chcon are advisory and the directory listing is the check.

PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:$PATH
export PATH

SELF=$0
case "$SELF" in
  /*) ;;
  *) SELF=$PWD/$SELF ;;
esac
MODDIR=$(cd "$(dirname "$SELF")/.." 2>/dev/null && pwd)
DATADIR=/data/adb/parasite
CONF=$DATADIR/config.sh

# Lock before loading config. The agent owns a separate lifetime lock.
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-platform.sh"
_operation=$1
[ "$1" != control ] || _operation=$2
# Set while this process holds operation.lock for a trigger.
_trigger_locked=0
case "$_operation" in
  trigger)
    # Serialise the local trigger work: the property path writes a global nonce, so two
    # concurrent triggers would clear each other's request. The lock is released again before
    # any broker call (see release_broker_lock) because realtime_admission() takes this same
    # file - holding it across a connect deadlocked the CLI on a cold start, where the broker is
    # up but no target-control worker exists yet.
    operation_lock || exit 1
    _trigger_locked=1 ;;
esac
case "$_operation:$2" in
  repair:start|launch:*|launch-set:*|compat-set:*|arm:*|disarm:*|set:*|select-target:*|target-add:*|target-remove:*|target:use|overlay:*|action:*)
    # repair start holds the operation lock only for its precheck; the worker runs unheld afterwards
    if pid_record_alive "$DATADIR/target-control/worker.pid" rdoc-control && grep -q '"capturing":true' "$DATADIR/target-control/status.json" 2>/dev/null; then echo '正在截帧，完成后请重新操作'; exit 1; fi
    [ ! -f "$DATADIR/stopping" ] || [ "$_operation" = disarm ] || { echo 'Module is stopping; retry after recovery'; exit 1; }
    operation_lock || exit 1
    _lock=$DATADIR/operation.lock ;;
esac
# File readers and export jobs use per-capture pins; they must never gate a live socket command.
case "$_operation:$2" in capture:delete|capture:delete-all) operation_lock || exit 1 ;; esac

# ---- defaults, overridden by config.sh -------------------------------------------------------
# config.sh uses lowercase keys (they are what the WebUI writes); the rest of the script works with
# the uppercase names. Keep both spellings in sync in cmd_set/status.
# Canonical decimal: a hand-edited '007' would reach status JSON as an invalid literal and shell
# arithmetic would read it as octal. Applied on set and on config load alike.
canon_number() {
  _cnum=$(printf '%s' "$1" | sed 's/^0*//')
  printf '%s' "${_cnum:-0}"
}
TARGETS="com.hottagames.yh.laohu"
SETTINGS_GATE=1
FORCE_DEBUGGABLE=1
TRIGGER_WAIT=90
TRIGGER_MODE=auto
OVERLAY=unset
AGENT=1
FRIDA=0
FRIDA_PORT_ROLL=1
FRIDA_SOURCE=bundled
ACTIVE_TARGET=""
COLLECT=1
COLLECT_WAIT=30
LAYER_LOG_KEEP=7
[ -f "$CONF" ] && . "$CONF"
[ -n "$targets" ] && TARGETS=$targets
[ -n "$settings_gate" ] && SETTINGS_GATE=$settings_gate
[ -n "$force_debuggable" ] && FORCE_DEBUGGABLE=$force_debuggable
[ -n "$trigger_wait" ] && TRIGGER_WAIT=$(canon_number "$trigger_wait")
[ -n "$trigger_mode" ] && TRIGGER_MODE=$trigger_mode
[ -n "$overlay" ] && OVERLAY=$overlay
[ -n "$agent" ] && AGENT=$agent
[ -n "$frida" ] && FRIDA=$frida
[ -n "$frida_port_roll" ] && FRIDA_PORT_ROLL=$frida_port_roll
[ -n "$frida_source" ] && FRIDA_SOURCE=$frida_source
[ -n "$active_target" ] && ACTIVE_TARGET=$active_target
[ -n "$collect" ] && COLLECT=$collect
[ -n "$layer_log_keep" ] && LAYER_LOG_KEEP=$(canon_number "$layer_log_keep")
case " $TARGETS " in
  *" $ACTIVE_TARGET "*) ;;
  *) ACTIVE_TARGET=$(echo "$TARGETS" | awk '{print $1}') ;;
esac

# the phone app checks this to know which commands/fields it can rely on
API_VERSION=4
# Card health expects this API. Bump together with API_VERSION and the App.
HEALTH_API=4

# ---- defaults, overridden by config.sh -------------------------------------------------------

# property write; an empty value clears it. resetprop when available because plain setprop cannot
# touch some props from a normal root shell on some ROMs.
prop_set() {
  _rp=$(resetprop_tool)
  if [ -n "$_rp" ]; then "$_rp" "$1" "$2" 2>/dev/null; else setprop "$1" "$2" 2>/dev/null; fi
}

# The realtime broker takes $DATADIR/operation.lock for admission, so a trigger that is about to
# call it must drop the local lock first. When no broker runs the calls below talk to the
# target-control worker directly, and the lock stays held for the whole operation.
release_broker_lock() {
  [ "$_trigger_locked" = 1 ] || return 0
  pid_record_alive "$DATADIR/realtime.pid" rdoc-control || return 0
  exec 8>&-
  _trigger_locked=0
}

# The pair of release_broker_lock: local property work after a broker call needs the lock back.
# _trigger_locked=0 can only mean this process released it above, so no broker liveness check.
reacquire_broker_lock() {
  [ "$_trigger_locked" = 0 ] || return 0
  operation_lock || return 1
  _trigger_locked=1
}

first_target() { echo "$ACTIVE_TARGET"; }

_first_target_pid() { pidof "$(first_target)" 2>/dev/null | tr -d '\r' | awk '{print $1}'; }

# Capabilities require an exact match with the packaged build's content hash.
layer_supports_prop() {
  layer_has prop_trigger
}

# app native lib dir: pm path -> /data/app/~~hash/pkg-hash/base.apk -> .../lib/arm64
app_libdir() {
  _p=$(pm path "$1" 2>/dev/null | tr -d '\r' | head -1 | sed 's/^package://')
  [ -n "$_p" ] || return 1
  echo "$(dirname "$_p")/lib/arm64"
}

# Keep the packaged filename/SONAME for replay helper linkage, but deploy the stock
# layer under the module's name. ZZZ exits when the legacy basename stays mapped.
# The compat profile can pick a disguise alias instead: khronos mimics Android's own
# GPU validation layer, random rolls a fresh suffix every arm so nothing stays
# signature-stable. Whatever is deployed lands in parasite-compat.conf
# (deployed_name) so removal still finds it.
ALIAS_KHRONOS=libVkLayer_khronos_validation.so

# Frida payload (set frida 1): a pass-through bootstrap layer plus the Florida gadget are
# deployed beside the capture layer; the bootstrap dlopens the gadget once the OS loader
# maps it. FRIDA_BOOTSTRAP/FRIDA_GADGET are the module tools/ artifact names; every arm
# deploys them under rolled aliases (libVkLayer_P<hex>.so / librs<hex>.so) recorded in
# parasite-frida.conf, so maps never carry a fixed fingerprint. The fixed names survive
# only as the legacy v0.14 cleanup list and the C-side dev fallback.
FRIDA_BOOTSTRAP=libVkLayer_ParasiteFrida.so
FRIDA_GADGET=libfrida_gadget.so
FRIDA_CONF=parasite-frida.conf
FRIDA_PORT=27042

random_alias() {
  printf 'libVkLayer_GLES_%s.so' "$(od -An -N3 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')"
}

deployment_file() {
  case "$(compat_value "${1:-$ACTIVE_TARGET}" deployment_name)" in
    original) echo libVkLayer_GLES_RenderDoc.so ;;
    khronos) echo "$ALIAS_KHRONOS" ;;
    random) random_alias ;;
    *) echo libVkLayer_Parasite.so ;;
  esac
}
deployed_layer() {
  [ -n "$1" ] || return 1
  # the conf record covers disguise aliases that are not in the fixed name list
  for _name in libVkLayer_Parasite.so libVkLayer_GLES_RenderDoc.so \
      "$(sed -n 's/^deployed_name=//p' "$1/parasite-compat.conf" 2>/dev/null | tail -1)"; do
    [ -n "$_name" ] && [ -f "$1/$_name" ] && { echo "$1/$_name"; return 0; }
  done
  return 1
}
remove_deployed_layer() {
  [ -n "$1" ] || return 1
  _dn=$(sed -n 's/^deployed_name=//p' "$1/parasite-compat.conf" 2>/dev/null | tail -1)
  # collect the recorded frida names BEFORE the conf itself is removed below
  _rdf_list=$(frida_deployed_files "$1")
  rm -f "$1/libVkLayer_Parasite.so" "$1/libVkLayer_GLES_RenderDoc.so" "$1/parasite-compat.conf" "$1/parasite-layer.conf" \
    "$1/libVkLayer_ParasiteFrida.so" "$1/libfrida_gadget.so" "$1/libfrida_gadget.config.so" "$1/$FRIDA_CONF" || return 1
  for _rdf_name in $_rdf_list; do rm -f "$1/$_rdf_name" || return 1; done
  if [ -n "$_dn" ]; then rm -f "$1/$_dn"; fi
}

# The frida payload is independent of the capture layer oracle above: arm deploys both,
# but a missing gadget must not make a capture-armed target look unarmed (or vice versa).
frida_payload_present() {
  [ -f "$MODDIR/tools/$FRIDA_BOOTSTRAP" ] && [ -f "$MODDIR/tools/$FRIDA_GADGET" ]
}
frida_payload_hash_ok() {
  _fph=$(file_sha "$MODDIR/tools/$FRIDA_GADGET")
  [ -n "$_fph" ] && [ "$_fph" = "$(cat "$MODDIR/tools/FRIDA_SHA256" 2>/dev/null)" ]
}
frida_prepare() {
  [ "$FRIDA" = 1 ] || return 0
  case "$FRIDA_SOURCE" in
    bundled) ;;
    # TODO(frida_source): extended - adopt an external gadget .so the way layer_source=extended
    # adopts RenderDocCmd; official - fetch the unpatched upstream gadget. Both need a
    # scan/record flow mirroring rdoc-layer.sh layer_resolve before arming off-module.
    *) echo 'ERROR: frida_source 暂仅支持 bundled(TODO: extended/official)'; daily_log frida "arm blocked reason=source-unsupported source=$FRIDA_SOURCE"; return 1 ;;
  esac
  frida_payload_present || { echo "ERROR: frida payload missing in module tools/ (run scripts/fetch_frida_gadget.py, rebuild libVkLayer_ParasiteFrida.so, repack)"; daily_log frida "arm blocked reason=payload-missing"; return 1; }
  frida_payload_hash_ok || { echo 'ERROR: frida gadget sha256 与打包清单不匹配'; daily_log frida "arm blocked reason=sha-mismatch"; return 1; }
}
# One hex per arm, shared by bootstrap/gadget/config so frida_bootstrap.c can derive the
# gadget path from its own filename; the listen port rolls with it unless pinned.
frida_roll() {
  _fr_hex=$(od -An -N3 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
  case "$_fr_hex" in ''|*[!0-9a-f]*) _fr_hex=fa11ed ;; esac
  FRIDA_ALIAS_BOOTSTRAP=libVkLayer_P$_fr_hex.so
  FRIDA_ALIAS_GADGET=librs$_fr_hex.so
  FRIDA_ALIAS_CONFIG=librs$_fr_hex.config.so
  if [ "$FRIDA_PORT_ROLL" = 1 ]; then
    FRIDA_ALIAS_PORT=$((27000 + 0x$_fr_hex % 1000))
  else
    FRIDA_ALIAS_PORT=$FRIDA_PORT
  fi
}
frida_record_value() { sed -n "s/^$2=//p" "$1/$FRIDA_CONF" 2>/dev/null | tail -1; }
# Recorded names win; fixed names cover legacy v0.14 deployments left across upgrades.
frida_deployed_files() {
  [ -n "$1" ] || return 0
  for _fdf_name in "$(frida_record_value "$1" bootstrap)" "$(frida_record_value "$1" gadget)" \
      "$(frida_record_value "$1" config)" \
      libVkLayer_ParasiteFrida.so libfrida_gadget.so libfrida_gadget.config.so; do
    [ -n "$_fdf_name" ] || continue
    [ -f "$1/$_fdf_name" ] && printf '%s\n' "$_fdf_name"
  done
  return 0
}
frida_deployed() {
  [ -n "$1" ] || return 1
  _fd_boot=$(frida_record_value "$1" bootstrap)
  _fd_gadget=$(frida_record_value "$1" gadget)
  if [ -n "$_fd_boot" ] && [ -f "$1/$_fd_boot" ] && [ -n "$_fd_gadget" ] && [ -f "$1/$_fd_gadget" ]; then
    echo "$1/$_fd_boot"; return 0
  fi
  [ -f "$1/libVkLayer_ParasiteFrida.so" ] && [ -f "$1/libfrida_gadget.so" ] && { echo "$1/libVkLayer_ParasiteFrida.so"; return 0; }
  return 1
}
# Port for status/overview: the deployed record's port while armed, else the configured default.
frida_port_current() {
  _fpc=$(frida_record_value "$(app_libdir "$ACTIVE_TARGET" 2>/dev/null)" port)
  printf '%s' "${_fpc:-$FRIDA_PORT}"
}

file_sha() { [ -f "$1" ] && sha256sum "$1" 2>/dev/null | cut -d' ' -f1 || echo ""; }

# The layer listens on an abstract unix socket ("renderdoc_<port>"), not a TCP port, so the trigger
# goes through bin/rdoc-trigger. See module/src/rdoc_trigger.c for the wire format and the two
# framing rules that make a hand-written client fail silently.
find_port() {
  # Diagnostic only; never infer a process from global logcat history.
  if pid_record_alive "$TARGETDIR/worker.pid" rdoc-control; then
    _connected_port=$(sed -n 's/.*"port":\([0-9]*\).*/\1/p' "$TARGETDIR/status.json")
    [ -z "$_connected_port" ] || { echo "$_connected_port"; return; }
  fi
  echo 0
}

# ---- module.prop description: the module card in the manager is the cheapest status view ------
set_card() {
  _prop=$MODDIR/module.prop
  [ -f "$_prop" ] || return 0
  _desc=$1
  _current=$(grep -a '^description=' "$_prop" 2>/dev/null | head -n1)
  [ "$_current" = "description=$_desc" ] && return 0
  # Keep the original ownership/mode: this runs as root and replaces the file atomically.
  _owner=$(stat -c '%u:%g' "$_prop" 2>/dev/null)
  _mode=$(stat -c '%a' "$_prop" 2>/dev/null)
  # Rewrite instead of sed: the description carries a literal \n for the manager's
  # Java-properties parser, and sed would turn it into a real newline and break the file.
  _tmp=$_prop.tmp.$$
  {
    grep -v '^description=' "$_prop" 2>/dev/null || true
    printf '%s\n' "description=$_desc"
  } > "$_tmp" 2>/dev/null && mv "$_tmp" "$_prop" || { rm -f "$_tmp"; return 0; }
  [ -z "$_owner" ] || chown "$_owner" "$_prop" 2>/dev/null
  [ -z "$_mode" ] || chmod "$_mode" "$_prop" 2>/dev/null
}

# Aggregate health used by the module card and `rdoc.sh health`.
# Reuses pid_record_alive (rdoc-locks.sh), layer_overview (rdoc-layer.sh) and app_libdir.
module_health() {
  _mh_pkg=${1:-$ACTIVE_TARGET}
  _mh_state=running
  _mh_reason=
  _mh_enabled=true
  _mh_agent=true
  _mh_api=true
  _mh_version=true
  _mh_layer=true
  _mh_target=true

  if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; then
    _mh_enabled=false
    _mh_state=not_running
    _mh_reason=module_disabled
    return 0
  fi

  if ! agent_running; then
    _mh_agent=false
    if [ "$AGENT" != 1 ] || [ -f "$DATADIR/agent.stopped" ]; then
      _mh_state=not_running
      _mh_reason=agent_disabled
    else
      _mh_state=problems
      _mh_reason=agent_not_running
    fi
    return 0
  fi

  if [ "$API_VERSION" != "$HEALTH_API" ]; then
    _mh_api=false
    _mh_state=problems
    _mh_reason=api_mismatch
  fi

  _mh_ver=$(grep -a '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)
  _mh_code=$(grep -a '^versionCode=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)
  case "$_mh_code" in ''|*[!0-9]*) _mh_version=false ;; esac
  [ -n "$_mh_ver" ] || _mh_version=false
  if [ "$_mh_version" != true ]; then
    _mh_state=problems
    [ -n "$_mh_reason" ] || _mh_reason=version_invalid
  fi

  case "$(layer_overview)" in
    *'"available":true'*) ;;
    *) _mh_layer=false; _mh_state=problems; [ -n "$_mh_reason" ] || _mh_reason=layer_unavailable ;;
  esac

  _mh_lib=""
  [ -n "$_mh_pkg" ] && [ "$_mh_pkg" != none ] && _mh_lib=$(app_libdir "$_mh_pkg" 2>/dev/null)
  if [ -z "$_mh_lib" ]; then
    _mh_target=false
    _mh_state=problems
    [ -n "$_mh_reason" ] || _mh_reason=target_missing
  fi
  return 0
}

health_json() {
  module_health "$1"
  printf '{"state":"%s","reason":"%s","checks":{"enabled":%s,"agent":%s,"api":%s,"version":%s,"layer":%s,"target":%s}}' \
    "$_mh_state" "$(json_escape "$_mh_reason")" \
    "$_mh_enabled" "$_mh_agent" "$_mh_api" "$_mh_version" "$_mh_layer" "$_mh_target"
}

cmd_health() {
  health_json "$ACTIVE_TARGET"
  printf '\n'
}

card_text() {
  _state=${1:-}
  _pkg=${2:-$ACTIVE_TARGET}
  [ -n "$_pkg" ] || _pkg=none

  if [ "$_pkg" = none ]; then
    _attach="⚪ Not attached"
  elif [ "$_state" = armed ]; then
    _attach="✅ Attached"
  elif [ "$_state" = disarmed ]; then
    _attach="⚪ Not attached"
  else
    _libdir=$(app_libdir "$_pkg" 2>/dev/null)
    if [ -n "$_libdir" ] && deployed_layer "$_libdir" >/dev/null 2>&1; then
      _attach="✅ Attached"
    else
      _attach="⚪ Not attached"
    fi
  fi

  module_health "$_pkg"
  case "$_mh_state" in
    running) _health="✅ success running" ;;
    not_running) _health="Not running" ;;
    *) _health="❌ meet some problems" ;;
  esac
  printf '%s' "status: $_health · $_attach\ntarget: $_pkg"
}

cmd_card() {
  set_card "$(card_text)"
}

# ---- commands ---------------------------------------------------------------------------------
# Metadata only: usable from the manager even when the app or agent is unavailable.
cmd_overview() {
  _ov_armed=false; _ov_installed=false; _ov_deployed=false; _ov_pid=""; _ov_lib_active=""
  for _ov_pkg in $TARGETS; do
    _ov_lib=$(app_libdir "$_ov_pkg" 2>/dev/null)
    _ov_has_layer=false
    if deployed_layer "$_ov_lib" >/dev/null; then
      _ov_has_layer=true; _ov_armed=true
    fi
    if [ "$_ov_pkg" = "$ACTIVE_TARGET" ]; then
      [ -z "$_ov_lib" ] || _ov_installed=true
      _ov_deployed=$_ov_has_layer
      _ov_pid=$(pidof "$_ov_pkg" 2>/dev/null | tr -d '\r')
      _ov_lib_active=$_ov_lib
    fi
  done
  _ov_app=false
  [ -z "$(pm path com.rdcparasite.console 2>/dev/null)" ] || _ov_app=true
  cat <<EOF
{"api":$API_VERSION,"config":{"trigger_wait":$TRIGGER_WAIT,"trigger_mode":"$TRIGGER_MODE","frida":$FRIDA,"frida_port_roll":$FRIDA_PORT_ROLL},
"module":{"version":"$(json_escape "$(sed -n 's/^version=//p' "$MODDIR/module.prop" | head -1)")","log_dir":"$(json_escape "$LOG_DIR_VIEW")"},
"active_target":"$(json_escape "$ACTIVE_TARGET")","armed":$_ov_armed,
"target":{"package":"$(json_escape "$ACTIVE_TARGET")","installed":$_ov_installed,"deployed":$_ov_deployed,"pid":"$_ov_pid"},
"install":$(install_probe_json "$ACTIVE_TARGET" "$_ov_lib_active"),
"agent":{"enabled":$AGENT,"running":$(agent_running && echo true || echo false),"pid":"$(agent_pid)"},
"frida":{"enabled":$FRIDA,"payload":$(frida_payload_present && echo true || echo false),"deployed":$(frida_deployed "$_ov_lib_active" >/dev/null && echo true || echo false),"port":$(frida_port_current)},
"target_control":$(target_status),
"layer_selection":$(layer_overview),
"app":{"installed":$_ov_app}}
EOF
}

cmd_status() {
  case "$LAYER_SOURCE" in
    extended) _so=$(deployed_layer "$(app_libdir "$ACTIVE_TARGET")") ;;
    bundled) _so=$BUNDLED ;;
    *) _so="" ;;
  esac
  _sosha=$(file_sha "$_so")
  _sosize=$( [ -f "$_so" ] && stat -c %s "$_so" 2>/dev/null || echo 0 )
  _armed=0
  _targets_json=""
  for pkg in $TARGETS; do
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    _installed=false; _deployed=false; _dsha=""; _pid=""
    if [ -n "$_libdir" ]; then
      _installed=true
      _deployed_path=$(deployed_layer "$_libdir")
      if [ -n "$_deployed_path" ]; then
        _deployed=true
        _armed=1
        _dsha=$(file_sha "$_deployed_path")
      fi
    fi
    _pid=$(pidof "$pkg" 2>/dev/null | tr -d '\r')
    [ -n "$_targets_json" ] && _targets_json="$_targets_json,"
    _targets_json="$_targets_json{\"package\":\"$(json_escape "$pkg")\",\"installed\":$_installed,\"libdir\":\"$(json_escape "$_libdir")\",\"deployed\":$_deployed,\"deployed_sha\":\"$_dsha\",\"pid\":\"$_pid\",\"install\":$(install_probe_json "$pkg" "$_libdir")}"
  done

  _caps=$(catalog_json)
  _status_health=$(health_json "$ACTIVE_TARGET")

  cat <<EOF
{"api":$API_VERSION,
"module":{"dir":"$(json_escape "$MODDIR")","version":"$(grep -a '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)","log_dir":"$(json_escape "$LOG_DIR_VIEW")"},
"config":{"targets":"$(json_escape "$TARGETS")","active_target":"$(json_escape "$ACTIVE_TARGET")","overlay":"$(json_escape "$OVERLAY")","launch_activity":"$(json_escape "$(launch_override "$ACTIVE_TARGET")")","agent":$AGENT,"frida":$FRIDA,"frida_port_roll":$FRIDA_PORT_ROLL,"frida_source":"$(json_escape "$FRIDA_SOURCE")","settings_gate":$SETTINGS_GATE,"force_debuggable":$FORCE_DEBUGGABLE,"trigger_mode":"$(json_escape "$TRIGGER_MODE")","trigger_wait":$TRIGGER_WAIT,"collect":$COLLECT,"layer_log_keep":$LAYER_LOG_KEEP},
"layer_selection":$(layer_status),
"compatibility":$(compat_status),
"layer":{"path":"$(json_escape "$_so")","size":${_sosize:-0},"sha256":"$_sosha","prop_trigger":$(layer_supports_prop && echo true || echo false)},
"armed":$([ "$_armed" = 1 ] && echo true || echo false),
"props":{"force_debuggable":"$(json_escape "$(getprop ro.force.debuggable | tr -d '\r')")","enable_gpu_debug_layers":"$(json_escape "$(settings get global enable_gpu_debug_layers 2>/dev/null | tr -d '\r')")","gpu_debug_app":"$(json_escape "$(settings get global gpu_debug_app 2>/dev/null | tr -d '\r')")","rdoc_capturenow":"$(json_escape "$(getprop debug.rdoc.capturenow | tr -d '\r')")","rdoc_overlay":"$(json_escape "$(getprop debug.rdoc.overlay | tr -d '\r')")","gles_layers":"$(json_escape "$(getprop debug.gles.layers | tr -d '\r')")"},
"agent":{"enabled":$AGENT,"running":$(agent_running && echo true || echo false),"pid":"$(agent_pid)"},
"frida":{"enabled":$FRIDA,"payload":$(frida_payload_present && echo true || echo false),"deployed":$(frida_deployed "$(app_libdir "$ACTIVE_TARGET" 2>/dev/null)" >/dev/null && echo true || echo false),"port":$(frida_port_current)},
"health":$_status_health,
"port":$(find_port),
"targets":[$_targets_json],
"target_control":$(target_status),
"captures":$_caps}
EOF
}

# Only the live control fields: no SO hashing, capture enumeration or logcat scan.
# Returned in the same locked operation as arm/disarm so the UI need not round-trip status.
cmd_control_state() {
  _control_armed=false
  _control_targets=""
  for pkg in $TARGETS; do
    _control_lib=$(app_libdir "$pkg" 2>/dev/null)
    _control_installed=false; _control_deployed=false
    [ -z "$_control_lib" ] || _control_installed=true
    if deployed_layer "$_control_lib" >/dev/null; then
      _control_deployed=true; _control_armed=true
    fi
    [ -z "$_control_targets" ] || _control_targets="$_control_targets,"
    _control_targets="$_control_targets{\"package\":\"$pkg\",\"installed\":$_control_installed,\"libdir\":\"$(json_escape "$_control_lib")\",\"deployed\":$_control_deployed,\"pid\":\"$(pidof "$pkg" 2>/dev/null | tr -d '\r')\"}"
  done
  cat <<EOF
{"armed":$_control_armed,"frida":{"enabled":$FRIDA,"deployed":$(frida_deployed "$(app_libdir "$ACTIVE_TARGET" 2>/dev/null)" >/dev/null && echo true || echo false),"port":$(frida_port_current)},"targets":[$_control_targets],"layer_selection":$(layer_status),
"compatibility":$(compat_status),
"props":{"force_debuggable":"$(json_escape "$(getprop ro.force.debuggable | tr -d '\r')")","enable_gpu_debug_layers":"$(json_escape "$(settings get global enable_gpu_debug_layers 2>/dev/null | tr -d '\r')")","gpu_debug_app":"$(json_escape "$(settings get global gpu_debug_app 2>/dev/null | tr -d '\r')")","rdoc_capturenow":"$(json_escape "$(getprop debug.rdoc.capturenow | tr -d '\r')")","rdoc_overlay":"$(json_escape "$(getprop debug.rdoc.overlay | tr -d '\r')")","gles_layers":"$(json_escape "$(getprop debug.gles.layers | tr -d '\r')")"}}
EOF
}

cmd_control() {
  case "$1" in
    state) cmd_control_state; return ;;
    arm) _control_output=$(cmd_arm 2>&1); _control_code=$? ;;
    disarm) _control_output=$(cmd_disarm 2>&1); _control_code=$? ;;
    *) echo 'control arm|disarm|state'; return 1 ;;
  esac
  # Preserve multi-line human output inside one JSON string.
  _control_text=$(json_escape "$_control_output" | awk 'BEGIN { sep="" } { printf "%s%s", sep, $0; sep="\\n" }')
  printf '{"code":%s,"output":"%s","state":' "$_control_code" "$_control_text"
  cmd_control_state
  printf '}\n'
  return "$_control_code"
}

# ---- root-side agent (see bin/rdoc-agent.sh: how the console app reaches root on this ROM) ----
agent_pid() { [ -f "$DATADIR/agent.pid" ] && awk '{print $1}' "$DATADIR/agent.pid" 2>/dev/null || echo ""; }
agent_running() { pid_record_alive "$DATADIR/agent.pid" rdoc-agent.sh; }

cmd_agent() {
  case "$1" in
    start)
      rm -f "$DATADIR/agent.stopped"
      if agent_running; then echo "agent already running (pid $(agent_pid))"; set_card "$(card_text)"; return 0; fi
      # A manager WebUI shell inherits its app mount namespace. Enter init's mount
      # namespace when possible so app-private paths and target lib directories agree.
      if command -v nsenter >/dev/null 2>&1 && nsenter -t 1 -m -- true 2>/dev/null; then
        nohup nsenter -t 1 -m -- sh "$MODDIR/bin/rdoc-agent.sh" 8>&- >/dev/null 2>&1 &
      else
        nohup sh "$MODDIR/bin/rdoc-agent.sh" 8>&- >/dev/null 2>&1 &
      fi
      sleep 1
      if agent_running; then
        echo "agent started (pid $(agent_pid))"
        set_card "$(card_text)"
      else
        echo "agent failed to start"
        set_card "$(card_text)"
        return 1
      fi
      ;;
    stop)
      if sh "$MODDIR/bin/rdoc-agent.sh" --stop; then
        : > "$DATADIR/agent.stopped"
        set_card "$(card_text)"
      else
        set_card "$(card_text)"
        return 1
      fi
      ;;
    status)
      if agent_running; then echo "running (pid $(agent_pid))"; else echo "not running"; fi
      ;;
    *) echo "usage: rdoc.sh agent start|stop|status"; return 1 ;;
  esac
}

_cmd_arm_impl() {
  _pkgs=$*
  [ -n "$_pkgs" ] || _pkgs=$(first_target)
  _so=$LP_PATH
  if [ -z "$_so" ] || [ -L "$_so" ] || [ ! -f "$_so" ]; then
    echo "ERROR: layer not prepared: ${_so:-<empty>}"; return 1
  fi

  # roll the shared frida aliases (one hex per arm) alongside the per-target layer names
  [ "$FRIDA" = 1 ] && frida_roll
  # roll every target's deployment name once per arm so the deployed file, the GLES
  # layer property and the recorded deployed_name all agree (random rolls fresh here)
  _roll=
  for pkg in $_pkgs; do
    _roll="$_roll$pkg=$(deployment_file "$pkg")
"
  done

  for _line in $_roll; do
    pkg=${_line%%=*}
    _deploy_file=${_line#*=}
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    if [ -z "$_libdir" ]; then echo "  $pkg: not installed"; return 1; fi
    if [ ! -d "$_libdir" ]; then echo "  $pkg: no arm64 lib dir ($_libdir)"; return 1; fi
    # A Play streamed install puts the app dir on incremental-fs, which refuses file creation
    # even for root; say so instead of letting the copy below fail with a bare errno.
    _pkg_fs=$(install_mount_type "$_libdir")
    case "$_pkg_fs" in
      incremental*)
        echo "  ERROR: install_incremental: $pkg lib 目录位于 $_pkg_fs（Play 流式安装不可写），请先执行 rdoc.sh repair start $pkg"; return 1 ;;
    esac
    if ! touch "$_libdir/.parasite-probe" 2>/dev/null; then
      echo "  ERROR: libdir_unwritable: $pkg ($_libdir)"; return 1
    fi
    rm -f "$_libdir/.parasite-probe"
    # Never replace a library while the application can still execute its mapping.
    if [ -n "$(pidof "$pkg" 2>/dev/null)" ]; then
      am force-stop "$pkg" || { echo "  $pkg: stop failed"; return 1; }
    fi
    remove_deployed_layer "$_libdir" || { echo "  $pkg: cleanup failed"; return 1; }
    cp -f "$_so" "$_libdir/$_deploy_file" || { echo "  $pkg: copy failed"; return 1; }
    cmp -s "$_so" "$_libdir/$_deploy_file" || { echo "  $pkg: copied bytes differ"; return 1; }
    chown system:system "$_libdir/$_deploy_file" 2>/dev/null
    chmod 644 "$_libdir/$_deploy_file" 2>/dev/null
    chcon u:object_r:apk_data_file:s0 "$_libdir/$_deploy_file" 2>/dev/null
    # record disguise aliases (khronos / random) so removal finds them; the legacy
    # name pair is covered by remove_deployed_layer's fixed list
    if ! {
      printf 'hook_policy=%s\n' "$(if layer_has short_hook; then compat_value "$pkg" hook_policy; else echo auto; fi)"
      [ "$_deploy_file" = libVkLayer_Parasite.so ] ||
        [ "$_deploy_file" = libVkLayer_GLES_RenderDoc.so ] ||
        printf 'deployed_name=%s\n' "$_deploy_file"
    } > "$_libdir/parasite-compat.conf"; then
      remove_deployed_layer "$_libdir"
      echo "  $pkg: profile write failed"
      return 1
    fi
    layer_deployed_record > "$_libdir/parasite-layer.conf" || return 1
    chmod 644 "$_libdir/parasite-layer.conf"
    chcon u:object_r:apk_data_file:s0 "$_libdir/parasite-layer.conf" 2>/dev/null
    chmod 644 "$_libdir/parasite-compat.conf"
    chcon u:object_r:apk_data_file:s0 "$_libdir/parasite-compat.conf" 2>/dev/null
    if [ "$FRIDA" = 1 ]; then
      # bootstrap + gadget come from the module tools under rolled aliases (one hex per
      # arm shared by all names); the config is generated here because the gadget derives
      # its config path from its own deployed name
      for _fr_src in "$FRIDA_BOOTSTRAP:$FRIDA_ALIAS_BOOTSTRAP" "$FRIDA_GADGET:$FRIDA_ALIAS_GADGET"; do
        _fr_from=${_fr_src%%:*}; _fr_dst=$_libdir/${_fr_src#*:}
        cp -f "$MODDIR/tools/$_fr_from" "$_fr_dst" || { echo "  $pkg: frida copy failed"; daily_log frida "arm failed pkg=$pkg stage=copy file=$_fr_dst"; return 1; }
        cmp -s "$MODDIR/tools/$_fr_from" "$_fr_dst" || { echo "  $pkg: frida copied bytes differ"; daily_log frida "arm failed pkg=$pkg stage=verify file=$_fr_dst"; return 1; }
        chown system:system "$_fr_dst" 2>/dev/null
        chmod 644 "$_fr_dst" 2>/dev/null
        chcon u:object_r:apk_data_file:s0 "$_fr_dst" 2>/dev/null
      done
      printf '{"interaction":{"type":"listen","address":"127.0.0.1","port":%s,"on_port_conflict":"pick-next","on_load":"resume"},"runtime":"qjs"}\n' \
        "$FRIDA_ALIAS_PORT" > "$_libdir/$FRIDA_ALIAS_CONFIG" || return 1
      printf 'bootstrap=%s\ngadget=%s\nconfig=%s\nsha256=%s\nport=%s\nport_roll=%s\npreload=%s\nrename=%s\nunhook=%s\n' \
        "$FRIDA_ALIAS_BOOTSTRAP" "$FRIDA_ALIAS_GADGET" "$FRIDA_ALIAS_CONFIG" \
        "$(file_sha "$MODDIR/tools/$FRIDA_GADGET")" "$FRIDA_ALIAS_PORT" "$FRIDA_PORT_ROLL" \
        "$(compat_value "$pkg" frida_preload)" "$(compat_value "$pkg" frida_rename)" \
        "$(compat_value "$pkg" frida_unhook)" > "$_libdir/$FRIDA_CONF" || return 1
      chmod 644 "$_libdir/$FRIDA_ALIAS_CONFIG" "$_libdir/$FRIDA_CONF" 2>/dev/null
      chcon u:object_r:apk_data_file:s0 "$_libdir/$FRIDA_ALIAS_CONFIG" "$_libdir/$FRIDA_CONF" 2>/dev/null
      daily_log frida "armed pkg=$pkg bootstrap=$FRIDA_ALIAS_BOOTSTRAP gadget=$FRIDA_ALIAS_GADGET port=$FRIDA_ALIAS_PORT roll=$FRIDA_PORT_ROLL sha256=$(file_sha "$MODDIR/tools/$FRIDA_GADGET")"
    fi
    _state=$(ls -laZ "$_libdir/$_deploy_file" 2>/dev/null)
    case "$_state" in
      *apk_data_file*) echo "  $pkg: deployed ($_libdir)" ;;
      *) echo "  $pkg: deployed but unlabelled - loader may refuse: $_state" ;;
    esac
  done

  _rp=$(resetprop_tool)
  if [ "$FORCE_DEBUGGABLE" = 1 ]; then
    prop_set ro.force.debuggable 1 || return 1
  fi
  if [ "$SETTINGS_GATE" = 1 ]; then
    _list=$(echo "$_pkgs" | tr ' ' ',')
    settings put global enable_gpu_debug_layers 1 || return 1
    # older Android reads gpu_debug_app, 11+ also honours gpu_debug_layer_app; set both to be safe
    settings put global gpu_debug_app "$(echo "$_pkgs" | awk '{print $1}')" || return 1
    settings put global gpu_debug_layer_app "$_list" || return 1
    _vk=VK_LAYER_RENDERDOC_Capture
    if [ "$FRIDA" = 1 ]; then
      # the loader derives libVkLayer_<name>.so from this list entry
      _vk="$_vk,VK_LAYER_$(printf '%s' "$FRIDA_ALIAS_BOOTSTRAP" | sed 's/^libVkLayer_//; s/\.so$//')"
    fi
    settings put global gpu_debug_layers "$_vk" || return 1
    # The settings above only gate GLES layering; the EGL loader reads the library
    # list from this property, and while it is empty a GLES-only app renders without
    # the layer (no overlay, no captures) even though the Vulkan side still works.
    # Per-target compat can deploy under different names, so list every name this
    # arm produces. NOTE: egl_layers.cpp splits this list on ':' (a comma makes the
    # whole string one filename and the layer is skipped silently); the Vulkan
    # gpu_debug_layers list above is the opposite and takes commas.
    _gles=
    for _line in $_roll; do
      _n=${_line#*=}
      case ":$_gles:" in *":$_n:"*) ;; *) _gles="${_gles:+$_gles:}$_n" ;; esac
    done
    if [ "$FRIDA" = 1 ]; then
      case ":$_gles:" in *":$FRIDA_ALIAS_BOOTSTRAP:"*) ;; *) _gles="${_gles:+$_gles:}$FRIDA_ALIAS_BOOTSTRAP" ;; esac
    fi
    settings put global gpu_debug_layers_gles "$_gles" || return 1
    prop_set debug.gles.layers "$_gles" || return 1
  fi

  # a nonce left over from a previous session would otherwise capture the first frame of whatever
  # launches next, which is surprising if you did not ask for it
  prop_set debug.rdoc.capturenow "" || return 1
  case "$OVERLAY" in
    0|1)
      if layer_has overlay_control; then
        prop_set debug.rdoc.overlay "$OVERLAY" || return 1
        echo "  debug.rdoc.overlay=$OVERLAY"
      else
        echo '  当前捕获层不支持文字控制；已保留偏好，未应用'
      fi ;;
  esac

  set_card "$(card_text armed "${_pkgs%% *}")"
  echo "arm done. launch the app, then: rdoc.sh trigger  (mode: $TRIGGER_MODE)"
}

_cmd_disarm_impl() {
  _pkgs=$*
  [ -n "$_pkgs" ] || _pkgs=$TARGETS
  for pkg in $_pkgs; do
    pid=$(pidof "$pkg" 2>/dev/null | tr -d '\r')
    [ -n "$pid" ] && am force-stop "$pkg"
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    [ -n "$_libdir" ] && remove_deployed_layer "$_libdir" && echo "  $pkg: layer removed"
  done

  _clear_failed=0
  prop_set ro.force.debuggable 0 || _clear_failed=1
  settings put global enable_gpu_debug_layers 0 2>/dev/null || _clear_failed=1
  for _clear_key in gpu_debug_app gpu_debug_layer_app gpu_debug_layers gpu_debug_layers_gles; do
    settings delete global "$_clear_key" 2>/dev/null || _clear_failed=1
  done
  for p in debug.gles.layers debug.vulkan.layers debug.rdoc.IGNORE_LAYERS debug.rdoc.injectfrom debug.rdoc.foreigndestroy debug.rdoc.capturenow debug.rdoc.overlay; do
    prop_set "$p" "" || _clear_failed=1
  done
  [ "$_clear_failed" = 0 ] || { echo 'ERROR: properties/settings cleanup incomplete; retry disarm'; return 1; }
  set_card "$(card_text disarmed)"
  echo "disarm done."
}

cmd_trigger() {
  _frames=${1:-1}
  case "$_frames" in ''|*[!0-9]*) echo 'frames must be 1..10'; return 1 ;; esac
  [ "$_frames" -ge 1 ] && [ "$_frames" -le 10 ] || return 1
  if [ "${2:-}" = prop ] && ! layer_has prop_trigger; then echo '当前捕获层不支持属性截帧，请使用 socket'; return 1; fi
  if pid_record_alive "$TARGETDIR/worker.pid" rdoc-control; then
    _active_session=$(sed -n 's/.*"session":"\([^"]*\)".*/\1/p' "$TARGETDIR/status.json")
    release_broker_lock
    target_command trigger "$_active_session" "$_frames" "$TRIGGER_WAIT"; _session_rc=$?
    [ "$_session_rc" != 0 ] || echo '捕获已完成；产物收集在后台执行' >&2
    return "$_session_rc"
  fi
  _mode=${2:-$(layer_effective_mode)}
  if [ "$_mode" = prop ] && ! layer_has prop_trigger; then echo '当前捕获层不支持属性截帧，请使用 socket'; return 1; fi

  if [ -z "$(_first_target_pid)" ]; then
    echo "ERROR: $(first_target) is not running - start it first"
    return 1
  fi

  _rc=0
  case "$_mode" in
    socket) trigger_socket "$_frames" || _rc=$? ;;
    prop) trigger_prop "$_frames" "$TRIGGER_WAIT" || _rc=$? ;;
    auto)
      # socket is the default capture path - the same one the live floating window takes; the
      # property trigger exists mainly for manual adb debugging and only runs as a fallback
      # when the socket client cannot get the layer to capture
      if trigger_socket "$_frames"; then
        :
      elif ! layer_supports_prop; then
        echo "socket trigger produced no capture and the layer has no debug.rdoc.capturenow support"
        _rc=1
      elif ! reacquire_broker_lock; then
        # the socket attempt dropped operation.lock for the broker; without it two triggers
        # would clear each other's capture nonce, so skip the fallback instead of racing
        echo 'property fallback skipped: another operation holds the trigger lock'
        _rc=1
      elif pid_record_alive "$DATADIR/target-control/worker.pid" rdoc-control; then
        # the broker drops its admission lock right after queuing, so a request can already be
        # pending before status shows capturing; match the entry branch and never run property
        # work while any verified worker exists
        echo 'property fallback skipped: a socket capture may still be in progress'
        _rc=1
      else
        echo "socket trigger produced no capture - falling back to debug.rdoc.capturenow"
        # keep the property attempt short so a prop that never lands does not double the wait
        _pw=$([ "$TRIGGER_WAIT" -gt 30 ] && echo 30 || echo "$TRIGGER_WAIT")
        trigger_prop "$_frames" "$_pw" || _rc=$?
      fi
      ;;
    *) echo "unknown trigger_mode: $_mode (use socket|prop|auto)"; return 1 ;;
  esac
  # a short budget: the capture usually finished writing right before this; if it is still
  # growing, collection is left to the agent's periodic sweep instead of delaying the caller
  [ "$_rc" = 0 ] && collect_pending full 10
  return "$_rc"
}

# no socket, no helper binary: set a nonce the layer notices in its per-frame Tick(). The layer
# always writes the capture into the same folder, so success is "a .rdc appeared that was not
# there before" rather than a path from the protocol.
trigger_prop() {
  _frames=$1
  _budget=$2
  [ -n "$_budget" ] || _budget=$TRIGGER_WAIT

  _prop_pkg=$(first_target)
  _prop_before=$(property_capture_snapshot)
  _nonce="$(date +%s)$(printf '%03d' $(( ($$ + ${RANDOM:-0}) % 1000 )))"
  prop_set debug.rdoc.capturenow "${_nonce}:${_frames}"
  echo "set debug.rdoc.capturenow=${_nonce}:${_frames} - waiting up to ${_budget}s"

  _prop_last=; _prop_t=0; _prop_complete=0
  while [ "$_prop_t" -lt "$_budget" ]; do
    sleep 1; _prop_t=$((_prop_t+1))
    _prop_now=$(property_capture_snapshot)
    _prop_new=$(printf '%s\n' "$_prop_now" | while IFS= read -r _prop_line; do
      [ -n "$_prop_line" ] || continue
      printf '%s\n' "$_prop_before" | grep -Fxq "$_prop_line" || printf '%s\n' "$_prop_line"
    done)
    _prop_count=$(printf '%s\n' "$_prop_new" | grep -c .)
    if [ "$_prop_count" = "$_frames" ] && [ "$_prop_new" = "$_prop_last" ]; then _prop_complete=1; break; fi
    _prop_last=$_prop_new
  done
  # clear it again so the next launch does not capture a stray first frame
  prop_set debug.rdoc.capturenow ""

  if [ "$_prop_complete" = 1 ]; then
    # Keep the legacy textual completion marker for command-line consumers.
    _prop_latest=$(printf '%s\n' "$_prop_new" | tail -1 | cut -d: -f1 | base64 -d)
    printf 'CAPTURE %s\n' "$_prop_latest"
    _prop_id=${RDOC_REQUEST_ID:-$(cat /proc/sys/kernel/random/uuid)}
    printf '{"code":0,"message":"捕获完成","request_id":"%s","captures":[' "$_prop_id"
    _prop_sep=
    printf '%s\n' "$_prop_new" | while IFS=: read -r _prop_encoded _prop_size _prop_mtime _prop_inode _prop_ctime; do
      _prop_path=$(printf '%s' "$_prop_encoded" | base64 -d)
      _prop_origin=media; case "$_prop_path" in */Android/data/*) _prop_origin=data ;; esac
      printf '%s{"path":"%s","name":"%s","package":"%s","origin":"%s","size":%s,"mtime":%s}' \
        "$_prop_sep" "$(json_escape "$_prop_path")" "$(json_escape "$(basename "$_prop_path")")" "$_prop_pkg" "$_prop_origin" "$_prop_size" "$_prop_mtime"
      _prop_sep=,
    done
    printf ']}\n'
    return 0
  fi

  echo "NO_CAPTURE (property trigger)"
  return 1
}

property_capture_snapshot() {
  for _prop_dir in /sdcard/Android/media/"$_prop_pkg"/files/RenderDoc /sdcard/Android/data/"$_prop_pkg"/files/RenderDoc; do
    for _prop_file in "$_prop_dir"/*.rdc; do
      [ -f "$_prop_file" ] && [ ! -L "$_prop_file" ] || continue
      _prop_stat=$(stat -c '%s:%Y:%i:%Z' "$_prop_file" 2>/dev/null) || continue
      case "$_prop_stat" in 0:*) continue ;; esac
      printf '%s:%s\n' "$(printf '%s' "$_prop_file" | base64 | tr -d '\n')" "$_prop_stat"
    done
  done
}

trigger_socket() {
  _frames=$1
  _bin=$MODDIR/bin/rdoc-trigger
  if [ ! -f "$_bin" ]; then echo "ERROR: $_bin missing (rebuild module/src/rdoc_trigger.c)"; return 1; fi
  [ -x "$_bin" ] || chmod 755 "$_bin" 2>/dev/null

  release_broker_lock
  _socket_list=$(target_list)
  _socket_count=$(printf '%s' "$_socket_list" | grep -o '"pid"' | wc -l)
  [ "$_socket_count" = 1 ] || { echo '请选择唯一进程后连接，不能猜测 socket'; return 1; }
  _socket_pid=$(printf '%s' "$_socket_list" | sed -n 's/.*"pid":\([0-9]*\).*/\1/p')
  _socket_start=$(printf '%s' "$_socket_list" | sed -n 's/.*"start_time":"\([0-9]*\)".*/\1/p')
  _socket_port=$(printf '%s' "$_socket_list" | sed -n 's/.*"port":\([0-9]*\).*/\1/p')
  target_connect "$_socket_pid" "$_socket_start" "$_socket_port" manual 0 || return 1
  _socket_session=$(sed -n 's/.*"session":"\([^"]*\)".*/\1/p' "$TARGETDIR/status.json")
  target_command trigger "$_socket_session" "$_frames" "$TRIGGER_WAIT"; _socket_rc=$?
  target_command release "$_socket_session" >/dev/null
  return "$_socket_rc"
}

# the layer's own on-screen text ("Capturing Vulkan. ... Frame: N ..."). There is no target control
# packet for it, so the layer reads debug.rdoc.overlay on every present.
cmd_overlay() {
  case "$1" in
    on|1) _overlay=1 ;;
    off|0) _overlay=0 ;;
    unset|clear|"") _overlay=unset ;;
    *) echo "usage: rdoc.sh overlay <on|off|unset>"; return 1 ;;
  esac
  layer_has overlay_control || { echo '当前捕获层不支持文字开关，需要 bundled 扩展'; return 1; }
  cmd_set overlay "$_overlay" || return 1
  if [ "$_overlay" = unset ]; then prop_set debug.rdoc.overlay ""; else prop_set debug.rdoc.overlay "$_overlay"; fi
}

cmd_captures() {
  _n=${1:-20}
  _count=0
  for pkg in $TARGETS; do
    for d in /sdcard/Android/media/$pkg/files/RenderDoc /sdcard/Android/data/$pkg/files/RenderDoc; do
      [ -d "$d" ] || continue
      ls -lt "$d"/*.rdc 2>/dev/null | head -n "$_n"
      _count=1
    done
  done
  if [ -d "$COLLECT_DIR" ]; then
    ls -lt "$COLLECT_DIR"/*.rdc 2>/dev/null | head -n "$_n"
    _count=1
  fi
  [ "$_count" = 0 ] && echo "(no capture folders yet)"
  return 0
}

# the .rdc files are ~600MB each and live in the app's media folder, so the UI offers a delete
cmd_launch() {
  _pkg=$(first_target)
  _override=$(launch_override "$_pkg")
  _extras=""
  [ "$(launch_extras_enabled "$_pkg")" != 1 ] || _extras=$(launch_extras "$_pkg")
  _act=${_override:-$(launch_default "$_pkg")}
  if [ -n "$_act" ]; then
    launch_with_extras "$_act" "$_extras" || return 1
  elif [ -n "$_extras" ]; then
    echo '无法解析启动 Activity，请选择明确的入口后再使用额外启动参数'
    return 1
  else
    monkey -p "$_pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || return 1
  fi
  sleep 3
  _pid=$(_first_target_pid)
  if [ -n "$_pid" ]; then echo "  $_pkg running (pid $_pid)"; else echo "  launch failed"; return 1; fi
}

cmd_packages() {
  # full list with icons/labels comes from the WebUI (ksu.listPackages + ksu://icon), this is the
  # shell-side fallback and doubles as the "is it installed" check
  pm list packages -3 2>/dev/null | tr -d '\r' | sed 's/^package://' | sort
}

cmd_log() {
  _n=${1:-60}
  case "$_n" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_n" -le 2000 ] || _n=2000
  # A storage-unavailable window sends writers to the fallback dir, so a recovered
  # day can be split across both dirs: concatenate before tailing. The paths are
  # equal while the fallback is active, and cat would then duplicate every line.
  _cl_day=$(date +%Y-%m-%d)
  _cl_main="$(log_dir)/runtime-$_cl_day.log"
  _cl_fallback="$DATADIR/logs/runtime-$_cl_day.log"
  if [ "$_cl_main" != "$_cl_fallback" ] && [ -f "$_cl_main" ] && [ -f "$_cl_fallback" ]; then
    cat "$_cl_fallback" "$_cl_main" 2>/dev/null | tail -n "$_n"
  else
    tail -n "$_n" "$_cl_main" 2>/dev/null || tail -n "$_n" "$_cl_fallback" 2>/dev/null || true
  fi
}

cmd_set() {
  _k=$1
  _v=$2
  if [ "$_k" = launch_activity ]; then cmd_launch_set "$ACTIVE_TARGET" "$_v"; return $?; fi
  case "$_v" in *"'"*|*'`'*|*'$'*|*';'*|*'"'*|*'\\'*|*'\n'*) echo 'invalid config value'; return 1 ;; esac
  case "$_k" in
    targets|active_target|frida|frida_port_roll|frida_source) armed_any && { echo '请先解除附加'; return 1; } ;;
  esac
  case "$_k" in
    targets)
      [ -n "$_v" ] || { echo 'at least one target required'; return 1; }
      for _pkg in $_v; do valid_package "$_pkg" || return 1; done
      TARGETS=$_v
      case " $TARGETS " in *" $ACTIVE_TARGET "*) ;; *) ACTIVE_TARGET=$(echo "$TARGETS" | awk '{print $1}') ;; esac ;;
    active_target)
      case " $TARGETS " in *" $_v "*) ACTIVE_TARGET=$_v ;; *) echo 'target not configured'; return 1 ;; esac ;;
    settings_gate|force_debuggable)
      case "$_v" in 0|1) ;; *) echo 'value must be 0|1'; return 1 ;; esac
      [ "$_k" = settings_gate ] && SETTINGS_GATE=$_v || FORCE_DEBUGGABLE=$_v ;;
    trigger_wait)
      case "$_v" in ''|*[!0-9]*) echo 'wait must be an integer'; return 1 ;; esac
      [ "$_v" -ge 1 ] && [ "$_v" -le 600 ] || return 1
      _v=$(canon_number "$_v"); TRIGGER_WAIT=$_v ;;
    trigger_mode)
      [ "$_v" != prop ] || layer_has prop_trigger || { echo '当前捕获层不支持属性截帧'; return 1; }
      case "$_v" in
        socket|prop|auto) TRIGGER_MODE=$_v ;;
        *) echo "trigger_mode must be socket|prop|auto"; return 1 ;;
      esac
      ;;
    agent)
      case "$_v" in
        0|1) AGENT=$_v ;;
        *) echo "agent must be 0|1"; return 1 ;;
      esac
      ;;
    frida)
      case "$_v" in
        0|1) FRIDA=$_v ;;
        *) echo "frida must be 0|1"; return 1 ;;
      esac
      ;;
    frida_port_roll)
      case "$_v" in
        0|1) FRIDA_PORT_ROLL=$_v ;;
        *) echo "frida_port_roll must be 0|1"; return 1 ;;
      esac
      ;;
    frida_source)
      # TODO(frida_source): accept extended|official once a source scan/record flow exists
      case "$_v" in
        bundled) FRIDA_SOURCE=$_v ;;
        *) echo "frida_source must be bundled (TODO: extended|official)"; return 1 ;;
      esac
      ;;
    collect)
      case "$_v" in
        0|1) COLLECT=$_v ;;
        *) echo "collect must be 0|1"; return 1 ;;
      esac
      ;;
    layer_log_keep)
      case "$_v" in ''|*[!0-9]*) echo "layer_log_keep must be an integer"; return 1 ;; esac
      [ "$_v" -ge 0 ] && [ "$_v" -le 365 ] || { echo "layer_log_keep must be 0-365"; return 1; }
      _v=$(canon_number "$_v"); LAYER_LOG_KEEP=$_v ;;
    overlay)
      layer_has overlay_control || { echo '当前捕获层不支持文字开关'; return 1; }
      case "$_v" in
        0|1|unset) OVERLAY=$_v ;;
        *) echo "overlay must be 0|1|unset"; return 1 ;;
      esac
      ;;
    *) echo "unknown key: $_k"; return 1 ;;
  esac
  case "$_k" in targets|active_target) target_stop || return 1 ;; esac
  mkdir -p "$DATADIR"
  : > "$CONF.tmp"
  if [ -f "$CONF" ]; then
    grep -v "^$_k=" "$CONF" > "$CONF.tmp" 2>/dev/null
  fi
  printf "%s='%s'\n" "$_k" "$_v" >> "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"
  echo "$_k=$_v"
  case "$_k" in targets|active_target|agent) set_card "$(card_text)" ;; esac
}

# action.sh shows this in a dialog: keep it to a few lines and make it a toggle
cmd_action() {
  _libdir=$(app_libdir "$(first_target)" 2>/dev/null)
  if deployed_layer "$_libdir" >/dev/null; then
    cmd_disarm || return $?
    echo "状态：已解除"
  else
    cmd_arm || return $?
    echo "状态：已附加。启动目标应用后，可用 WebUI 的「截帧」或再点一次 action"
  fi
}

. "$MODDIR/bin/rdoc-compat.sh"
. "$MODDIR/bin/rdoc-logs.sh"
. "$MODDIR/bin/rdoc-layer.sh"
. "$MODDIR/bin/rdoc-files.sh"
. "$MODDIR/bin/rdoc-catalog.sh"
. "$MODDIR/bin/rdoc-about.sh"
. "$MODDIR/bin/rdoc-launch.sh"
. "$MODDIR/bin/rdoc-deploy.sh"
. "$MODDIR/bin/rdoc-repair.sh"
. "$MODDIR/bin/rdoc-target.sh"

# Locked commands recover deployment records before switching.
if [ "$_lock" = "$DATADIR/operation.lock" ]; then
  recover_deployment > "$DATADIR/deployment-recovery.log" 2>&1 || { cat "$DATADIR/deployment-recovery.log" >&2; exit 1; }
fi

cmd_help() {
  case "${1:-}" in
    '')
      cat <<'EOF'
usage: rdoc.sh COMMAND [ARGS]
  status|overview|health|about       read module and target state
  target use PACKAGE                 register if needed and select a target
  target list|status|connect|trigger|cycle|release
  arm [PKG...]|disarm [PKG...]       deploy or remove the capture layer
  launch|launch-info|launch-set      launch and configure the target
  trigger [1..10] [auto|socket|prop] capture frames
  capture list|show|path|sync|export manage captures
  capture delete|delete-all|thumbnail|export-start
  capture export-status|export-cancel|cleanup
  collect [full|quick] [SECONDS]     collect finished captures
  layer scan|status|select           manage the capture layer source
  compat-set PKG KEY VALUE           set per-target compatibility
  packages|overlay|agent|set         discovery and module settings
  set frida 0|1                      also deploy the frida gadget on arm (rolled names)
  set frida_port_roll 0|1            randomize the gadget port each arm (default 1)
  set frida_source bundled           gadget source (TODO: extended|official)
  log [N]|layer-logs|diagnostics     logs and diagnostics
  repair start|status|cancel|cleanup repair streamed installations
  card|action|control                manager and frontend integration
Use rdoc.sh help target or rdoc.sh help capture for command details.
EOF
      ;;
    target)
      cat <<'EOF'
usage: rdoc.sh target COMMAND [ARGS]
  use PACKAGE
  list
  status
  query REQUEST_UUID
  connect PID START_TIME PORT [OWNER] [TAKEOVER]
  trigger SESSION [1..10]
  cycle SESSION
  release SESSION
EOF
      ;;
    capture)
      cat <<'EOF'
usage: rdoc.sh capture COMMAND [ARGS]
  list
  show CAPTURE_ID
  path CAPTURE_ID
  sync | sync-start | sync-status REQUEST_UUID
  export CAPTURE_ID
  export-start CAPTURE_ID APP_PRIVATE_OUTPUT JOB_ID
  export-status JOB_ID | export-cancel JOB_ID
  thumbnail CAPTURE_ID APP_PRIVATE_OUTPUT
  delete CAPTURE_ID | delete-all --all | delete-all PACKAGE
  cleanup
EOF
      ;;
    *) echo "unknown help topic: $1 (use target or capture)"; return 1 ;;
  esac
}

case "$1" in
  help) shift; cmd_help "$@" ;;
  target) shift; cmd_target "$@" ;;
  overview) cmd_overview ;;
  launch-info) shift; cmd_launch_info "$@" ;;
  launch-set) shift; cmd_launch_set "$@" ;;
  compat-set) shift; cmd_compat_set "$@" ;;
  status) shift; cmd_status "$@" ;;
  health) cmd_health ;;
  card) cmd_card ;;
  about) shift; cmd_about "$@" ;;
  control) shift; cmd_control "$@" ;;
  arm) shift; cmd_arm "$@" ;;
  disarm) shift; cmd_disarm "$@" ;;
  trigger) shift; cmd_trigger "$@" ;;
  layer) shift; cmd_layer "$@" ;;
  captures) shift; cmd_captures "$@" ;;
  catalog-migrate)
    shift
    # service.sh passes --wait: storage may not be mounted yet at late_start, and both the
    # one-time field migration and the catalog cache warm-up need the real index directory.
    if [ "${1:-}" = --wait ]; then
      _cm_wait=0
      while [ ! -d "$COLLECT_DIR/.parasite-index" ] && [ "$_cm_wait" -lt 60 ]; do
        _cm_wait=$((_cm_wait+1)); sleep 2
      done
    fi
    catalog_migrate
    catalog_json >/dev/null
    ;;
  collect) shift; cmd_collect "$@" ;;
  layer-logs) shift; cmd_layer_logs "$@" ;;
  launch) shift; cmd_launch "$@" ;;
  packages) shift; cmd_packages "$@" ;;
  overlay) shift; cmd_overlay "$@" ;;
  agent) shift; cmd_agent "$@" ;;
  log) shift; cmd_log "$@" ;;
  set) shift; cmd_set "$@" ;;
  action) shift; cmd_action "$@" ;;
  select-target) shift; cmd_set active_target "$1" ;;
  target-add) shift; cmd_target_add "$@" ;;
  target-remove) shift; cmd_target_remove "$@" ;;
  capture) shift; cmd_capture "$@" ;;
  diagnostics) shift; cmd_diagnostics "$@" ;;
  repair) shift; cmd_repair "$@" ;;
  *) cmd_help; exit 1 ;;
esac
