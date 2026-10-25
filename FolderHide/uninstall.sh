#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
# Keep state if unmount fails, so failures never discard the only recovery ledger.
if sh "$MODDIR/action.sh" safe-on >/dev/null; then
  if fh_service_alive; then kill "$fh_service_pid" 2>/dev/null; fi
  # Preserve configuration and recovery evidence across reinstalls.
  # Runtime kernel mounts vanish on reboot; no user data is ever deleted here.
  :
fi
