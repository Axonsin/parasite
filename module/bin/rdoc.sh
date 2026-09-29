#!/system/bin/sh
# RenderDoc Hider (KSU) - on-device control script.
#
# Everything the WebUI, action.sh and the PC-side scripts do goes through here, so there is one
# implementation of "what does armed mean". Runs as root (KSU WebUI exec / action.sh / su).
#
#   rdoc.sh status              print a JSON snapshot (the WebUI renders this)
#   rdoc.sh arm [pkg ...]       deploy the layer into the target app's native lib dir + set props
#   rdoc.sh disarm [pkg ...]    remove the layer and restore props/settings
#   rdoc.sh trigger [frames]    ask the in-process layer for a capture (on-device, no PC)
#   rdoc.sh captures [n]        list capture files in the app's RenderDoc folder
#   rdoc.sh log [n]             tail the layer's logcat lines
#   rdoc.sh set <key> <value>   update config (targets|settings_gate|force_debuggable|so_file)
#
# Config lives in /data/adb/rdoc_hider/config.sh (not in the module dir, so a module update does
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
DATADIR=/data/adb/rdoc_hider
CONF=$DATADIR/config.sh

# ---- defaults, overridden by config.sh -------------------------------------------------------
# config.sh uses lowercase keys (they are what the WebUI writes); the rest of the script works with
# the uppercase names. Keep both spellings in sync in cmd_set/status.
TARGETS="com.hottagames.yh.laohu"
SETTINGS_GATE=1
FORCE_DEBUGGABLE=1
SO_FILE=libVkLayer_GLES_RenderDoc.so
TRIGGER_WAIT=90
LAUNCH_ACTIVITY=""
[ -f "$CONF" ] && . "$CONF"
[ -n "$targets" ] && TARGETS=$targets
[ -n "$settings_gate" ] && SETTINGS_GATE=$settings_gate
[ -n "$force_debuggable" ] && FORCE_DEBUGGABLE=$force_debuggable
[ -n "$so_file" ] && SO_FILE=$so_file
[ -n "$trigger_wait" ] && TRIGGER_WAIT=$trigger_wait
[ -n "$launch_activity" ] && LAUNCH_ACTIVITY=$launch_activity

resetprop_tool() {
  for t in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop resetprop; do
    [ -x "$t" ] && { echo "$t"; return 0; }
  done
  command -v resetprop 2>/dev/null || echo ""
}

first_target() { echo "$TARGETS" | awk '{print $1}'; }

_first_target_pid() { pidof "$(first_target)" 2>/dev/null | tr -d '\r' | awk '{print $1}'; }

# app native lib dir: pm path -> /data/app/~~hash/pkg-hash/base.apk -> .../lib/arm64
app_libdir() {
  _p=$(pm path "$1" 2>/dev/null | tr -d '\r' | head -1 | sed 's/^package://')
  [ -n "$_p" ] || return 1
  echo "$(dirname "$_p")/lib/arm64"
}

so_path() { echo "$MODDIR/tools/$SO_FILE"; }

file_sha() { [ -f "$1" ] && sha256sum "$1" 2>/dev/null | cut -d' ' -f1 || echo ""; }

json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# The layer listens on an abstract unix socket ("renderdoc_<port>"), not a TCP port, so the trigger
# goes through bin/rdoc-trigger. See module/src/rdoc_trigger.c for the wire format and the two
# framing rules that make a hand-written client fail silently.
find_port() {
  _p=$(logcat -d -s renderdoc:V 2>/dev/null | grep -a "Listening for target control on" | tail -1 |
       sed 's/.*on //' | tr -cd '0-9')
  [ -n "$_p" ] && { echo "$_p"; return; }
  echo 38920
}

# ---- module.prop description: the module card in the manager is the cheapest status view ------
set_card() {
  _prop=$MODDIR/module.prop
  [ -f "$_prop" ] || return 0
  _desc=$1
  if grep -q '^description=' "$_prop"; then
    if ! sed -i "s|^description=.*|description=$_desc|" "$_prop" 2>/dev/null; then
      # no sed -i on some toybox builds: rewrite through a temp file
      sed "s|^description=.*|description=$_desc|" "$_prop" > "$_prop.tmp" && mv "$_prop.tmp" "$_prop"
    fi
  else
    echo "description=$_desc" >> "$_prop"
  fi
}

card_text() {
  _state=$1
  if [ "$_state" = "armed" ]; then
    printf '%s: 已武装 %s · %s' "RenderDoc 层寄生" "$TARGETS" "$(basename "$SO_FILE")"
  else
    printf 'RenderDoc 层寄生：未武装（点 action 或 WebUI 武装，目标 %s）' "$TARGETS"
  fi
}

# ---- commands ---------------------------------------------------------------------------------
cmd_status() {
  _so=$(so_path)
  _sosha=$(file_sha "$_so")
  _sosize=$( [ -f "$_so" ] && stat -c %s "$_so" 2>/dev/null || echo 0 )
  _armed=0
  _targets_json=""
  for pkg in $TARGETS; do
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    _installed=false; _deployed=false; _dsha=""; _pid=""
    if [ -n "$_libdir" ]; then
      _installed=true
      if [ -f "$_libdir/$SO_FILE" ]; then
        _deployed=true
        _armed=1
        _dsha=$(file_sha "$_libdir/$SO_FILE")
      fi
    fi
    _pid=$(pidof "$pkg" 2>/dev/null | tr -d '\r')
    [ -n "$_targets_json" ] && _targets_json="$_targets_json,"
    _targets_json="$_targets_json{\"package\":\"$(json_escape "$pkg")\",\"installed\":$_installed,\"libdir\":\"$(json_escape "$_libdir")\",\"deployed\":$_deployed,\"deployed_sha\":\"$_dsha\",\"pid\":\"$_pid\"}"
  done

  _caps=""
  for pkg in $TARGETS; do
    for d in /sdcard/Android/media/$pkg/files/RenderDoc /sdcard/Android/data/$pkg/files/RenderDoc; do
      [ -d "$d" ] || continue
      for f in "$d"/*.rdc; do
        [ -f "$f" ] || continue
        [ -n "$_caps" ] && _caps="$_caps,"
        _caps="$_caps{\"name\":\"$(json_escape "$(basename "$f")")\",\"size\":$(stat -c %s "$f" 2>/dev/null || echo 0),\"mtime\":$(stat -c %Y "$f" 2>/dev/null || echo 0)}"
      done
    done
  done

  cat <<EOF
{"module":{"dir":"$(json_escape "$MODDIR")","version":"$(grep -a '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)"},
"config":{"targets":"$(json_escape "$TARGETS")","settings_gate":$SETTINGS_GATE,"force_debuggable":$FORCE_DEBUGGABLE,"so_file":"$(json_escape "$SO_FILE")"},
"layer":{"path":"$(json_escape "$_so")","size":${_sosize:-0},"sha256":"$_sosha"},
"armed":$([ "$_armed" = 1 ] && echo true || echo false),
"props":{"force_debuggable":"$(getprop ro.force.debuggable | tr -d '\r')","enable_gpu_debug_layers":"$(settings get global enable_gpu_debug_layers 2>/dev/null | tr -d '\r')","gpu_debug_app":"$(settings get global gpu_debug_app 2>/dev/null | tr -d '\r')"},
"port":$(find_port),
"targets":[$_targets_json],
"captures":[$_caps]}
EOF
}

cmd_arm() {
  _pkgs=$*
  [ -n "$_pkgs" ] || _pkgs=$TARGETS
  _so=$(so_path)
  if [ ! -f "$_so" ]; then echo "ERROR: layer not found: $_so"; return 1; fi

  _rp=$(resetprop_tool)
  if [ "$FORCE_DEBUGGABLE" = 1 ]; then
    if [ -n "$_rp" ]; then "$_rp" ro.force.debuggable 1; else setprop ro.force.debuggable 1; fi
  fi
  if [ "$SETTINGS_GATE" = 1 ]; then
    _list=$(echo "$_pkgs" | tr ' ' ',')
    settings put global enable_gpu_debug_layers 1
    # older Android reads gpu_debug_app, 11+ also honours gpu_debug_layer_app; set both to be safe
    settings put global gpu_debug_app "$(echo "$_pkgs" | awk '{print $1}')"
    settings put global gpu_debug_layer_app "$_list"
    settings put global gpu_debug_layers_gles "$SO_FILE"
    settings put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture
  fi

  _ok=0
  for pkg in $_pkgs; do
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    if [ -z "$_libdir" ]; then echo "  $pkg: not installed"; continue; fi
    if [ ! -d "$_libdir" ]; then echo "  $pkg: no arm64 lib dir ($_libdir)"; continue; fi
    cp -f "$_so" "$_libdir/$SO_FILE" || { echo "  $pkg: copy failed"; continue; }
    chown system:system "$_libdir/$SO_FILE" 2>/dev/null
    chmod 644 "$_libdir/$SO_FILE" 2>/dev/null
    chcon u:object_r:apk_data_file:s0 "$_libdir/$SO_FILE" 2>/dev/null
    _state=$(ls -laZ "$_libdir/$SO_FILE" 2>/dev/null)
    case "$_state" in
      *apk_data_file*) echo "  $pkg: deployed ($_libdir)" ;;
      *) echo "  $pkg: deployed but unlabelled - loader may refuse: $_state" ;;
    esac
    _ok=1
  done
  [ "$_ok" = 1 ] && set_card "$(card_text armed)"
  echo "arm done. launch the app, then: rdoc.sh trigger"
}

cmd_disarm() {
  _pkgs=$*
  [ -n "$_pkgs" ] || _pkgs=$TARGETS
  for pkg in $_pkgs; do
    pid=$(pidof "$pkg" 2>/dev/null | tr -d '\r')
    [ -n "$pid" ] && am force-stop "$pkg"
    _libdir=$(app_libdir "$pkg" 2>/dev/null)
    [ -n "$_libdir" ] && rm -f "$_libdir/$SO_FILE" && echo "  $pkg: layer removed"
  done

  _rp=$(resetprop_tool)
  if [ -n "$_rp" ]; then "$_rp" ro.force.debuggable 0 2>/dev/null; else setprop ro.force.debuggable 0; fi
  settings put global enable_gpu_debug_layers 0 2>/dev/null
  settings delete global gpu_debug_app 2>/dev/null
  settings delete global gpu_debug_layer_app 2>/dev/null
  settings delete global gpu_debug_layers 2>/dev/null
  settings delete global gpu_debug_layers_gles 2>/dev/null
  for p in debug.gles.layers debug.vulkan.layers debug.rdoc.IGNORE_LAYERS debug.rdoc.injectfrom debug.rdoc.foreigndestroy; do
    [ -n "$_rp" ] && "$_rp" "$p" '' 2>/dev/null || setprop "$p" '' 2>/dev/null
  done
  set_card "$(card_text disarmed)"
  echo "disarm done."
}

cmd_trigger() {
  _frames=${1:-1}
  _bin=$MODDIR/bin/rdoc-trigger
  if [ ! -f "$_bin" ]; then echo "ERROR: $_bin missing (rebuild module/src/rdoc_trigger.c)"; return 1; fi
  [ -x "$_bin" ] || chmod 755 "$_bin" 2>/dev/null

  _running=$(_first_target_pid)
  if [ -z "$_running" ]; then
    echo "ERROR: $(echo "$TARGETS" | awk '{print $1}') is not running - start it first"
    return 1
  fi

  _port=$(find_port)
  _out=$("$_bin" -p "$_port" -n "$_frames" -w "$TRIGGER_WAIT" 2>&1)
  echo "$_out"
  case "$_out" in
    *CAPTURE*) return 0 ;;
    *NO_CAPTURE*) echo "no capture completed - the app must be drawing frames"; return 1 ;;
  esac
  return 1
}

cmd_captures() {
  _n=${1:-20}
  _count=0
  for pkg in $TARGETS; do
    for d in /sdcard/Android/media/$pkg/files/RenderDoc /sdcard/Android/data/$pkg/files/RenderDoc; do
      [ -d "$d" ] || continue
      ls -lt "$d"/*.rdc 2>/dev/null | head -"$_n" | while read -r line; do echo "$line"; done
      _count=1
    done
  done
  [ "$_count" = 0 ] && echo "(no capture folders yet)"
  return 0
}

# the .rdc files are ~600MB each and live in the app's media folder, so the UI offers a delete
cmd_delete() {
  _what=$1
  [ -n "$_what" ] || { echo "usage: rdoc.sh delete <name|all>"; return 1; }
  for pkg in $TARGETS; do
    for d in /sdcard/Android/media/$pkg/files/RenderDoc /sdcard/Android/data/$pkg/files/RenderDoc; do
      [ -d "$d" ] || continue
      if [ "$_what" = "all" ]; then
        _n=$(ls "$d"/*.rdc 2>/dev/null | wc -l)
        rm -f "$d"/*.rdc
        echo "  deleted $_n capture(s) from $d"
      else
        case "$_what" in
          */*|*..*) echo "  refusing path: $_what"; continue ;;
        esac
        if [ -f "$d/$_what" ]; then
          rm -f "$d/$_what" && echo "  deleted $_what"
        fi
      fi
    done
  done
}

cmd_launch() {
  _pkg=$(first_target)
  if [ -n "$LAUNCH_ACTIVITY" ]; then
    am start -n "$_pkg/$LAUNCH_ACTIVITY" >/dev/null 2>&1
  else
    # resolves the launcher activity from the package manager, works for any app
    monkey -p "$_pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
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
  logcat -d -t 40000 2>/dev/null | grep -aE "RenderDoc|VKINJECT|HANDLE-GUARD|Listening for target control|capture|Compressed from|Written to disk" | tail -"$_n"
}

cmd_set() {
  _k=$1
  _v=$2
  case "$_k" in
    targets) TARGETS=$_v ;;
    settings_gate) SETTINGS_GATE=$_v ;;
    force_debuggable) FORCE_DEBUGGABLE=$_v ;;
    so_file) SO_FILE=$_v ;;
    trigger_wait) TRIGGER_WAIT=$_v ;;
    launch_activity) LAUNCH_ACTIVITY=$_v ;;
    *) echo "unknown key: $_k"; return 1 ;;
  esac
  mkdir -p "$DATADIR"
  if [ -f "$CONF" ]; then
    grep -v "^$_k=" "$CONF" > "$CONF.tmp" 2>/dev/null
    mv "$CONF.tmp" "$CONF"
  fi
  echo "$_k=$_v" >> "$CONF"
  echo "$_k=$_v"
}

# action.sh shows this in a dialog: keep it to a few lines and make it a toggle
cmd_action() {
  _libdir=$(app_libdir "$(first_target)" 2>/dev/null)
  if [ -n "$_libdir" ] && [ -f "$_libdir/$SO_FILE" ]; then
    cmd_disarm
    echo "状态：已解除"
  else
    cmd_arm
    echo "状态：已武装。启动目标应用后，可用 WebUI 的「截帧」或再点一次 action"
  fi
}

case "$1" in
  status) shift; cmd_status "$@" ;;
  arm) shift; cmd_arm "$@" ;;
  disarm) shift; cmd_disarm "$@" ;;
  trigger) shift; cmd_trigger "$@" ;;
  captures) shift; cmd_captures "$@" ;;
  delete) shift; cmd_delete "$@" ;;
  launch) shift; cmd_launch "$@" ;;
  packages) shift; cmd_packages "$@" ;;
  log) shift; cmd_log "$@" ;;
  set) shift; cmd_set "$@" ;;
  action) shift; cmd_action "$@" ;;
  *)
    echo "usage: rdoc.sh {status|arm|disarm|trigger|captures|delete|launch|packages|log|set|action} [args]"
    exit 1
    ;;
esac
