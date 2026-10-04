#!/system/bin/sh
# Runs when the module is uninstalled. Standalone on purpose: the module directory may already be
# gone by the time this runs, so nothing here sources the module's scripts - the config in
# /data/adb/parasite is read directly and the layer is removed with the same rules rdoc.sh uses.
DATADIR=/data/adb/parasite
CONF=$DATADIR/config.sh
TARGETS=com.hottagames.yh.laohu
SO_FILE=libVkLayer_GLES_RenderDoc.so
[ -f "$CONF" ] && . "$CONF"
[ -n "$targets" ] && TARGETS=$targets
[ -n "$so_file" ] && SO_FILE=$so_file
DEPLOY_FILE=$SO_FILE
[ "$SO_FILE" != libVkLayer_GLES_RenderDoc.so ] || DEPLOY_FILE=libVkLayer_Parasite.so

echo "rdoc-hider: removing the deployed layer and restoring props"

for pkg in $TARGETS; do
  pid=$(pidof "$pkg" 2>/dev/null | tr -d '\r')
  [ -n "$pid" ] && am force-stop "$pkg"
  apk=$(pm path "$pkg" 2>/dev/null | tr -d '\r' | head -1 | sed 's/^package://')
  [ -n "$apk" ] || continue
  libdir="$(dirname "$apk")/lib/arm64"
  # disguise aliases (khronos / random per arm) are recorded in the profile
  dn=$(sed -n 's/^deployed_name=//p' "$libdir/parasite-compat.conf" 2>/dev/null | tail -1)
  for name in libVkLayer_Parasite.so "$SO_FILE" "$dn" parasite-compat.conf; do
    [ -n "$name" ] && [ -f "$libdir/$name" ] && rm -f "$libdir/$name" && echo "  removed $libdir/$name"
  done
done

rp=""
for t in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop resetprop; do
  [ -x "$t" ] && { rp=$t; break; }
done
[ -n "$rp" ] && "$rp" ro.force.debuggable 0 2>/dev/null
settings put global enable_gpu_debug_layers 0 2>/dev/null
settings delete global gpu_debug_app 2>/dev/null
settings delete global gpu_debug_layer_app 2>/dev/null
settings delete global gpu_debug_layers 2>/dev/null
settings delete global gpu_debug_layers_gles 2>/dev/null
for p in debug.gles.layers debug.vulkan.layers debug.rdoc.IGNORE_LAYERS debug.rdoc.injectfrom debug.rdoc.foreigndestroy; do
  [ -n "$rp" ] && "$rp" "$p" '' 2>/dev/null
done

rm -rf "$DATADIR"
echo "rdoc-hider: done"
