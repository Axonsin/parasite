# Deploy renderdoc layer into NTE (run on PC, device connected via adb, su granted)
# usage: powershell -File setup_nte.ps1 [-SoPath <path to libVkLayer_GLES_RenderDoc.so>]
param([string]$SoPath = "")

$ErrorActionPreference = "Stop"
$Pkg = "com.hottagames.yh.laohu"
$RP = "/data/adb/ksu/bin/resetprop"

function Su($c) { adb shell su -c "$c" }

if (-not $SoPath) { $SoPath = "$env:TEMP\rdoc0\rd146lib\libVkLayer_GLES_RenderDoc.so" }
if (-not (Test-Path $SoPath)) { throw "layer so not found: $SoPath" }

# 1. prop chain (minimal set)
Su "$RP ro.force.debuggable 1"
adb shell "settings put global enable_gpu_debug_layers 1"
adb shell "settings put global gpu_debug_app $Pkg"
adb shell "settings put global gpu_debug_layers_gles libVkLayer_GLES_RenderDoc.so"
adb shell "settings put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture"

# 2. locate game lib dir and push so
$ApkPath = (adb shell "pm path $Pkg") -replace "package:","" | Select-Object -First 1
$LibDir = ($ApkPath -replace "/base.apk","") + "/lib/arm64"
Write-Host "lib dir: $LibDir"

adb push $SoPath /data/local/tmp/rdc_stage.so | Out-Null
Su "cp /data/local/tmp/rdc_stage.so $LibDir/libVkLayer_GLES_RenderDoc.so; rm /data/local/tmp/rdc_stage.so; chown system:system $LibDir/libVkLayer_GLES_RenderDoc.so; chmod 644 $LibDir/libVkLayer_GLES_RenderDoc.so; chcon u:object_r:apk_data_file:s0 $LibDir/libVkLayer_GLES_RenderDoc.so"

# 3. verify
Su "ls -laZ $LibDir/ | grep VkLayer"
Write-Host "setup done. launch game, wait for start screen, tap 'Enter Game', then run capture_nte.py"
