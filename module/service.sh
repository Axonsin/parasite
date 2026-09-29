#!/system/bin/sh
# KernelSU runs this at boot (late_start service). The module is otherwise inert: this only starts
# the root-side agent that the console app talks to, and only when it is enabled in the config.
#
# Turn it off with:  sh /data/adb/modules/KSU_renderdochider/bin/rdoc.sh set agent 0
# (and stop a running one with:  ... rdoc.sh agent stop)
MODDIR=${0%/*}
CONF=/data/adb/rdoc_hider/config.sh
[ -f "$CONF" ] && . "$CONF"

[ "$agent" = "1" ] || exit 0

# wait for the app's private dir to exist (the app may not have run yet on a fresh install; the
# agent tolerates a missing dir and picks the token up later)
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -d /data/data/com.renderdochider.console/files ] && break
  sleep 2
done

sh "$MODDIR/bin/rdoc-agent.sh" >/dev/null 2>&1 &
