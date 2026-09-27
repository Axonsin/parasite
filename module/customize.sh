#!/system/bin/sh
# KSU/SukiSU compatible installer (no Magisk util_functions dependency)
SKIPUNZIP=0

ui_print "- Installing RenderDoc Hider (KSU)"
ui_print "- Setting permissions"
set_perm_recursive $MODPATH 0 0 0755 0644

# config lives here so manager/scripts can update it
if [ ! -f $MODPATH/config.json ]; then
  cat > $MODPATH/config.json <<EOF
{
  "enabled": true,
  "target_package": "com.hottagames.yh.laohu",
  "so_name": "libVkLayer_GLES_RenderDoc.so",
  "so_pattern": "libVkLayer_GLES_RenderDoc",
  "reset_props_after_capture": true
}
EOF
fi

ui_print "- Done. Use scripts/setup_nte.ps1 (PC) to arm a capture session."
