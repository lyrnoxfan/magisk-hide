#!/system/bin/sh
# WebUI/CLI calls may not inherit the manager's standalone BusyBox shell.
# Use only the manager's installed root-owned binary; never download binaries.
if [ "${FH_BUSYBOX_ACTIVE:-}" != "$(readlink /proc/$$/exe 2>/dev/null)" ] || [ "${ASH_STANDALONE:-}" != 1 ]; then
  for fh_busybox in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
    if [ -x "$fh_busybox" ]; then
      fh_busybox=$(readlink -f "$fh_busybox") || exit 1
      export FH_BUSYBOX_ACTIVE="$fh_busybox" ASH_STANDALONE=1
      exec "$fh_busybox" sh "$0" "$@"
    fi
  done
fi
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
[ "$(id -u)" = 0 ] || exit 1
if [ "$(readlink /proc/self/ns/mnt)" != "$(readlink /proc/1/ns/mnt)" ]; then
  [ "${FH_NAMESPACE_ATTEMPT:-}" != 1 ] || exit 1
  export FH_NAMESPACE_ATTEMPT=1
  exec nsenter -t 1 -m -- sh "$MODDIR/service.sh" "$@"
fi
fh_bootstrap || exit 1
if [ "${1:-}" != --worker ]; then
  fh_service_alive && exit 0
  (sh "$MODDIR/service.sh" --worker </dev/null >/dev/null 2>&1 &)
  exit 0
fi
# Serialize singleton creation with actions; a second worker exits harmlessly.
fh_lock || exit 1
if fh_service_alive; then fh_unlock; exit 0; fi
printf '%s\n' "$$" > "$FH_RUNTIME/service.pid"
fh_unlock
trap 'rm -f "$FH_RUNTIME/service.pid"; exit 0' INT TERM
# Storage can be credential encrypted. Missing paths are retried after unlock,
# not silently abandoned after an arbitrary one-shot 15-second boot delay.
# The local mount/expiry check remains 5 seconds. Cross-namespace discovery is
# explicitly eventual (up to ~30 seconds plus scan time), and runs immediately
# on configuration actions. Avoid a full /proc walk every 5 seconds.
fh_scope_tick=0
fh_expiry_ack=''
while :; do
  if [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; then
    if fh_lock; then fh_unmount_all_scopes; fh_unlock; fi
    rm -f "$FH_RUNTIME/service.pid"; exit 0
  fi
  if fh_lock; then
    # Reconciliation is idempotent: healthy mounts are never unmounted/remounted.
    FH_SKIP_NAMESPACE_SCAN=1
    if [ "$fh_scope_tick" = 0 ]; then FH_SKIP_NAMESPACE_SCAN=0; fi
    # Expiry restoration must not wait for routine discovery throttling. Retry
    # every local tick until a full reconciliation reports success.
    fh_expiry_due=$(awk -F'|' -v now="$(date +%s)" '$4==1 && $5=="temporary" && $9!="" && $9+0<=now {print $1 "|" $9}' "$FH_RULES")
    if [ "$fh_expiry_due" != "$fh_expiry_ack" ]; then FH_SKIP_NAMESPACE_SCAN=0; fi
    fh_reconcile all
    fh_tick_rc=$?
    if [ "$fh_tick_rc" = 0 ]; then fh_expiry_ack=$fh_expiry_due; fi
    unset FH_SKIP_NAMESPACE_SCAN
    fh_scope_tick=$(( (fh_scope_tick+1) % 6 ))
    fh_unlock
  fi
  sleep 5
done
