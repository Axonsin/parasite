# Restore device to pre-capture state (props/settings cleared, layer so removed)
$ErrorActionPreference = "Continue"
$Pkg = "com.hottagames.yh.laohu"
$RP = "/data/adb/ksu/bin/resetprop"
function Su($c) { adb shell su -c "$c" }

adb shell "am force-stop $Pkg"

Su "$RP ro.force.debuggable 0"
adb shell "settings put global enable_gpu_debug_layers 0"
adb shell "settings delete global gpu_debug_app"
adb shell "settings delete global gpu_debug_layers"
adb shell "settings delete global gpu_debug_layers_gles"
adb shell "settings delete global gpu_debug_layer_app"
# 2>/dev/null: these props may not exist at all (e.g. wrap.* is not used by the current flow) and
# KSU's resetprop prints "Failed to set property" for a property that was never set. The post-state
# printout below is the real check.
Su "setprop debug.gles.layers '' 2>/dev/null; setprop debug.vulkan.layers '' 2>/dev/null; setprop debug.rdoc.IGNORE_LAYERS '' 2>/dev/null; setprop debug.rdoc.injectfrom '' 2>/dev/null; setprop wrap.$Pkg '' 2>/dev/null; true"

$ApkPath = (adb shell "pm path $Pkg") -replace "package:","" | Select-Object -First 1
$LibDir = ($ApkPath -replace "/base.apk","") + "/lib/arm64"
Su "rm -f $LibDir/libVkLayer_GLES_RenderDoc.so"

Write-Host "== post-state =="
adb shell "getprop ro.force.debuggable; getprop debug.gles.layers; getprop debug.vulkan.layers; getprop debug.rdoc.injectfrom; getprop wrap.$Pkg"
adb shell "settings list global" | Select-String "gpu_debug"
Su "ls $LibDir/ | grep -c VkLayer_GLES"
Write-Host "cleanup done (expect 0/empty/null everywhere)"
