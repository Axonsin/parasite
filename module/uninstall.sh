#!/system/bin/sh
# Stop accepting work, then quiesce every owned process before touching deployment/state.
DATADIR=/data/adb/parasite
MODDIR=$(cd "$(dirname "$0")" && pwd)
CONF=$DATADIR/config.sh
TARGETS=com.hottagames.yh.laohu
[ -f "$CONF" ] && . "$CONF"
[ -z "$targets" ] || TARGETS=$targets
if [ ! -f "$MODDIR/bin/rdoc-locks.sh" ]; then
  echo 'Uninstall cannot locate lifecycle helpers; recovery state retained'; exit 1
fi
. "$MODDIR/bin/rdoc-locks.sh"
. "$MODDIR/bin/rdoc-platform.sh"
mkdir -p "$DATADIR" || exit 1
touch "$DATADIR/stopping" || exit 1
if ! sh "$MODDIR/bin/rdoc-agent.sh" --stop; then
  echo 'Agent still running; recovery state retained'; exit 1
fi
for rjob in "$DATADIR/repair-jobs"/*/worker.pid; do
  [ -f "$rjob" ] || continue
  if pid_record_alive "$rjob" rdoc-repair-worker.sh; then
    echo 'Install repair still running; recovery state retained'; exit 1
  fi
done
for job in "$DATADIR/export-jobs"/*; do
  [ -d "$job" ] || continue
  touch "$job/cancel" || exit 1
  if pid_record_alive "$job/worker.pid" rdoc-export-worker.sh; then
    worker_pid=$_rp_pid; worker_start=$_rp_start
    count=0
    while process_matches "$worker_pid" "$worker_start" rdoc-export-worker.sh; do
      count=$((count + 1))
      if [ "$count" -ge 100 ]; then stop_process_tree "$worker_pid" "$worker_start"; break; fi
      sleep 0.1
    done
    count=0
    while process_matches "$worker_pid" "$worker_start" rdoc-export-worker.sh; do
      count=$((count + 1)); [ "$count" -lt 50 ] || { echo 'Worker still running; recovery state retained'; exit 1; }
      sleep 0.1
    done
  fi
  if pid_record_alive "$job/copy.pid" rdoc-capture; then
    copy_pid=$_rp_pid; copy_start=$_rp_start
    stop_process_tree "$copy_pid" "$copy_start"
    count=0
    while process_matches "$copy_pid" "$copy_start" rdoc-capture; do
      count=$((count + 1)); [ "$count" -lt 50 ] || { echo 'Copy helper still running; recovery state retained'; exit 1; }
      sleep 0.1
    done
  fi
done
operation_lock || { echo 'Operation still running; recovery state retained'; exit 1; }
failed=0
for pkg in $TARGETS; do
  if [ -n "$(package_pids "$pkg")" ]; then
    am force-stop "$pkg" && [ -z "$(package_pids "$pkg")" ] || { failed=1; continue; }
  fi
  apk=$(pm path "$pkg" 2>/dev/null | tr -d '\r' | head -1 | sed 's/^package://')
  [ -n "$apk" ] || continue
  libdir="$(dirname "$apk")/lib/arm64"
  dn=$(sed -n 's/^deployed_name=//p' "$libdir/parasite-compat.conf" 2>/dev/null | tail -1)
  case "$dn" in ''|libVkLayer_*.so) ;; *) echo 'Invalid deployment alias; recovery state retained'; failed=1; continue ;; esac
  # frida payload: rolled aliases recorded in parasite-frida.conf; fixed names cover v0.14
  fb=$(sed -n 's/^bootstrap=//p' "$libdir/parasite-frida.conf" 2>/dev/null | tail -1)
  fg=$(sed -n 's/^gadget=//p' "$libdir/parasite-frida.conf" 2>/dev/null | tail -1)
  fc=$(sed -n 's/^config=//p' "$libdir/parasite-frida.conf" 2>/dev/null | tail -1)
  for fname in "$fb" "$fg" "$fc"; do
    case "$fname" in ''|libVkLayer_*.so|librs*.so|librs*.config.so) ;;
      *) echo 'Invalid frida alias; recovery state retained'; failed=1; continue 2 ;;
    esac
  done
  for name in libVkLayer_Parasite.so libVkLayer_GLES_RenderDoc.so "$dn" parasite-compat.conf parasite-layer.conf \
    libVkLayer_ParasiteFrida.so libfrida_gadget.so libfrida_gadget.config.so parasite-frida.conf "$fb" "$fg" "$fc"; do
    [ -n "$name" ] || continue
    rm -f "$libdir/$name" && [ ! -e "$libdir/$name" ] || failed=1
  done
done
[ "$failed" = 0 ] || { echo 'Deployment cleanup incomplete; recovery state retained'; exit 1; }
rp=$(resetprop_tool)
if [ -n "$rp" ]; then "$rp" ro.force.debuggable 0 || failed=1; else setprop ro.force.debuggable 0 || failed=1; fi
settings put global enable_gpu_debug_layers 0 || failed=1
for key in gpu_debug_app gpu_debug_layer_app gpu_debug_layers gpu_debug_layers_gles; do settings delete global "$key" || failed=1; done
for prop in debug.gles.layers debug.vulkan.layers debug.rdoc.IGNORE_LAYERS debug.rdoc.injectfrom debug.rdoc.foreigndestroy debug.rdoc.capturenow debug.rdoc.overlay; do
  if [ -n "$rp" ]; then "$rp" "$prop" '' || failed=1; else setprop "$prop" '' || failed=1; fi
done
[ "$failed" = 0 ] || { echo 'Settings cleanup incomplete; recovery state retained'; exit 1; }
rm -rf "$DATADIR" || exit 1
echo 'Parasite uninstalled; captures and published exports retained'