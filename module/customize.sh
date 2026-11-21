#!/system/bin/sh
# KernelSU / SukiSU installer for Parasite.
# KernelSU sets $MODPATH to the extracted module dir and provides ui_print.
SKIPUNZIP=0

ui_print "- Parasite"
ui_print "- 层文件: tools/libVkLayer_GLES_RenderDoc.so"
ui_print "- Frida 载荷: tools/libVkLayer_ParasiteFrida.so + libfrida_gadget.so (set frida 1 启用)"
ui_print "- 配置/状态: /data/adb/parasite (升级模块不会重置)"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/bin/rdoc.sh" 0 0 0755
set_perm "$MODPATH/bin/rdoc-layer" 0 0 0755
set_perm "$MODPATH/bin/rdoc-trigger" 0 0 0755
set_perm "$MODPATH/bin/rdoc-agent.sh" 0 0 0755
set_perm "$MODPATH/bin/rdoc-files.sh" 0 0 0755
set_perm "$MODPATH/bin/rdoc-capture" 0 0 0755
set_perm "$MODPATH/bin/rdoc-control" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

# user config lives outside the module dir so reinstalling/updating keeps it
DATADIR=/data/adb/parasite
mkdir -p "$DATADIR"
if [ ! -f "$DATADIR/config.sh" ]; then
  cat > "$DATADIR/config.sh" <<'EOF'
# rdoc-hider config - edited by the WebUI, the console app, or: sh rdoc.sh set <key> <value>
# targets: space separated package names the layer is copied into
targets=com.hottagames.yh.laohu
# settings_gate: also set the gpu_debug_* global settings (needed by apps that honour them)
settings_gate=1
# force_debuggable: set ro.force.debuggable=1 while armed (opens the layer load gate)
force_debuggable=1
layer_source=bundled
layer_package=
# trigger_wait: seconds a trigger waits for a capture to be written
trigger_wait=90
# trigger_mode: auto (property when the layer supports it, else socket) | socket | prop
trigger_mode=auto
# overlay: debug.rdoc.overlay applied on arm - unset (leave the layer default) | 1 shown | 0 hidden
overlay=unset
# launch_activity: optional explicit activity, empty = ask the package manager
launch_activity=
# agent: run the root-side agent the console app talks to (1 = yes). Needed because on this ROM an
# app cannot exec su at all (susfs try_umount hides the KSU mount from app namespaces).
agent=1
# collect: move finished captures out of each game's RenderDoc folder into the console app's own
# media folder (1 = yes), so every game's output shows in one place. Game folders stay scanned
# either way, so a capture that failed to move is never lost.
collect=1
# layer_log_keep: prune each game's leftover RenderDoc_app_*.log session logs older than this many
# days when you disarm (and once at boot); the newest log is always kept. 0 disables pruning.
layer_log_keep=7
# frida: also deploy the bundled Florida frida-gadget with the capture layer (1 = yes). A
# pass-through bootstrap layer loads it in-process; each arm rolls random file names, so
# read the listen port from rdoc.sh status before adb forward.
frida=0
# frida_port_roll: randomize the gadget listen port on every arm, 27000-27999 (1 = yes)
frida_port_roll=1
# frida_source: where the gadget comes from; only bundled (Florida 17.6.0) is built today
# (TODO: extended - external gadget so; official - unpatched upstream gadget)
frida_source=bundled
EOF
fi

# Boot only starts the configured agent; layer deployment remains an explicit action.
ui_print "- 安装完成。打开模块 WebUI（或点 action）选择目标应用并附加。"
