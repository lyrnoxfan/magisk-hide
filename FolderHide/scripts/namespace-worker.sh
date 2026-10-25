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
# Internal helper: parent has the global lock; never invoke this from WebUI.
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$MODDIR/scripts/core.sh"
[ "$(id -u)" = 0 ] || exit 1
[ -n "${1:-}" ] && [ "$(readlink /proc/self/ns/mnt)" = "$1" ] || exit 1
# A child inherits the parent's kernel lock; reject direct unlocked invocation.
[ -e /proc/self/fd/9 ] || exit 1
fh_ns_number=$(printf %s "$1" | tr -cd '0-9'); [ -n "$fh_ns_number" ] || exit 1
FH_NAMESPACE_WORKER=1
FH_MOUNTS=$FH_RUNTIME/ns-$fh_ns_number.db
touch "$FH_MOUNTS" || exit 1
fh_adopt_inherited_masks
case "${2:-}" in
  cleanup) fh_unmount_all; exit $?;;
  unmount) fh_valid_id "${3:-}" || exit 1; fh_unmount_id "$3"; exit $?;;
  reconcile) ;;
  *) exit 1;;
esac
fh_reconcile all
exit $?
