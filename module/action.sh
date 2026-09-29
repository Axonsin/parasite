#!/system/bin/sh
# KernelSU shows an "action" button on the module card that runs this and shows its output.
# Keep it short: it toggles arm/disarm for the configured target.
MODDIR=${0%/*}
exec sh "$MODDIR/bin/rdoc.sh" action
