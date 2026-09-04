#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
fh_bootstrap
[ -e "$FH_BASE/disable" ] && { fh_log WARN 'Safe mode is enabled; rules skipped'; exit 0; }
# Avoid blocking boot. Android framework/storage are allowed to settle before mounts.
(sleep 15; fh_reconcile all) >/dev/null 2>&1 &
