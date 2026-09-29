# Deploy renderdoc layer into NTE (run on PC, device connected via adb, su granted)
# usage: powershell -File setup_nte.ps1 [-SoPath <path to libVkLayer_GLES_RenderDoc.so>]
param([string]$SoPath = "")

$ErrorActionPreference = "Stop"
$Pkg = "com.hottagames.yh.laohu"
$RP = "/data/adb/ksu/bin/resetprop"

function Su($c) { adb shell su -c "$c" }

if (-not $SoPath) { $SoPath = "$env:TEMP\rdoc0\rd146lib\libVkLayer_GLES_RenderDoc.so" }
if (-not (Test-Path $SoPath)) { throw "layer so not found: $SoPath" }

# size guard: a deployment build is stripped (~21MB). The unstripped build (~380MB, 90% debug info)
# is the one to use when debugging on-device crashes - but flag it, because pushing and loading it is
# slow and it is a much larger static signature for anti-cheat to see.
$SoMB = [math]::Round((Get-Item $SoPath).Length / 1MB, 1)
if ($SoMB -gt 100) {
  Write-Warning "layer so is $SoMB MB - looks unstripped. Fine for on-device debugging (a tombstone can be symbolized with the .so), but deployment should use the stripped build: STRIP_ANDROID_LIBRARY=On, see renderdic docs/CONTRIBUTING/Compiling.md."
} else {
  Write-Host "layer so: $SoMB MB"
}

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
# The copy lands with the directory's label (apk_data_file) and a readable mode, which is all the
# loader needs. chown/chmod/chcon are best-effort: on this device KSU's su is denied setattr/relabelto
# on apk_data_file, so they can print "Permission denied" and change nothing - the state check below
# is the real acceptance criterion, not their exit status.
Su "cp /data/local/tmp/rdc_stage.so $LibDir/libVkLayer_GLES_RenderDoc.so 2>&1; rm -f /data/local/tmp/rdc_stage.so; chown system:system $LibDir/libVkLayer_GLES_RenderDoc.so 2>/dev/null; chmod 644 $LibDir/libVkLayer_GLES_RenderDoc.so 2>/dev/null; chcon u:object_r:apk_data_file:s0 $LibDir/libVkLayer_GLES_RenderDoc.so 2>/dev/null; true"

# 3. verify the deployed state
$State = Su "ls -laZ $LibDir/libVkLayer_GLES_RenderDoc.so"
Write-Host $State
if ($State -match "No such file") { throw "layer so is not in place: $LibDir" }
if ($State -notmatch "apk_data_file") {
  Write-Warning "layer so is missing the apk_data_file label - the Vulkan loader may refuse to map it"
}
if ($State -notmatch "^.{7}r") { Write-Warning "layer so is not readable by other users (the app) - check the mode: $State" }
Write-Host "setup done. launch game, wait for start screen, tap 'Enter Game', then run capture_nte.py"
