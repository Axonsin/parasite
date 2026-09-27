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
Su "setprop debug.gles.layers ''; setprop debug.rdoc.IGNORE_LAYERS ''; setprop wrap.$Pkg ''"

$ApkPath = (adb shell "pm path $Pkg") -replace "package:","" | Select-Object -First 1
$LibDir = ($ApkPath -replace "/base.apk","") + "/lib/arm64"
Su "rm -f $LibDir/libVkLayer_GLES_RenderDoc.so"

Write-Host "== post-state =="
adb shell "getprop ro.force.debuggable; getprop debug.gles.layers; getprop wrap.$Pkg"
adb shell "settings list global" | Select-String "gpu_debug"
Su "ls $LibDir/ | grep -c VkLayer_GLES"
Write-Host "cleanup done (expect 0/empty/null everywhere)"
