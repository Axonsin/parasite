#!/system/bin/sh
# KernelSU runs this at boot (late_start service). The module is otherwise inert: this prunes
# expired layer session logs once (disarm is the other trigger; this one covers setups that
# stay attached), and starts the root-side agent that the console app talks to when enabled.
#
# Turn it off with:  sh /data/adb/modules/parasite/bin/rdoc.sh set agent 0
# (and stop a running one with:  ... rdoc.sh agent stop)
MODDIR=${0%/*}
CONF=/data/adb/parasite/config.sh
[ -f "$CONF" ] && . "$CONF"

# Storage may still be coming up: the prune no-ops on missing dirs and the next disarm
# catches up, so there is no boot-time wait here either.
sh "$MODDIR/bin/rdoc.sh" layer-logs >/dev/null 2>&1

# One-time upgrade step plus cache warm-up: rewrite legacy base64 catalog fields and render
# the catalog cache in the background. Status enumerates every capture; decoding each field
# with a process per field used to cost ~14s, and the warm-up keeps the first app refresh
# after boot from paying the cold pass either.
sh "$MODDIR/bin/rdoc.sh" catalog-migrate --wait >/dev/null 2>&1 &

if [ "$agent" = "1" ]; then
  # The agent itself tolerates a missing app dir and picks the token up on its
  # next loop, so there is no boot-time wait here.
  sh "$MODDIR/bin/rdoc.sh" agent start >/dev/null 2>&1
fi

# cmd_agent start refreshes the card; this also covers agent=0 and start failures.
sh "$MODDIR/bin/rdoc.sh" card >/dev/null 2>&1
