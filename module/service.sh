#!/system/bin/sh
# KernelSU runs this at boot (late_start service). The module is otherwise inert: this only starts
# the root-side agent that the console app talks to, and only when it is enabled in the config.
#
# Turn it off with:  sh /data/adb/modules/parasite/bin/rdoc.sh set agent 0
# (and stop a running one with:  ... rdoc.sh agent stop)
MODDIR=${0%/*}
CONF=/data/adb/parasite/config.sh
[ -f "$CONF" ] && . "$CONF"

[ "$agent" = "1" ] || exit 0

# The agent itself tolerates a missing app dir and picks the token up on its
# next loop, so there is no boot-time wait here.
sh "$MODDIR/bin/rdoc.sh" agent start >/dev/null 2>&1
