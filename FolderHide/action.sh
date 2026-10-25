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
# A manager's private namespace is not evidence of system-wide effects.
[ "$(id -u)" = 0 ] || { fh_json_error ROOT_REQUIRED 'Run from a root module manager or root shell'; exit 1; }
fh_self_ns=$(readlink /proc/self/ns/mnt)
fh_init_ns=$(readlink /proc/1/ns/mnt)
[ -n "$fh_self_ns" ] && [ -n "$fh_init_ns" ] || { fh_json_error NAMESPACE_UNAVAILABLE 'Cannot inspect mount namespace'; exit 1; }
if [ "$fh_self_ns" != "$fh_init_ns" ]; then
  command -v nsenter >/dev/null 2>&1 || { fh_json_error NAMESPACE_UNAVAILABLE 'nsenter is required to enter the system mount namespace'; exit 1; }
  # Loop guard is not an authority check: both the UID and namespace are checked again.
  [ "${FH_NAMESPACE_ATTEMPT:-}" != 1 ] || { fh_json_error NAMESPACE_UNAVAILABLE 'Could not enter PID 1 mount namespace'; exit 1; }
  export FH_NAMESPACE_ATTEMPT=1
  exec nsenter -t 1 -m -- sh "$MODDIR/action.sh" "$@"
fi
fh_action=${1:-status}
fh_bootstrap "$fh_action" || { fh_json_error STORAGE_FAILED 'Cannot initialize storage or database is corrupt; keep a backup and inspect rules.db'; exit 1; }
fh_lock || { fh_json_error BUSY 'Module is busy or flock is unavailable; retry later and check shell dependencies'; exit 1; }
fh_adopt_inherited_masks
case "$fh_action" in
 status) fh_status ;;
 list) fh_list_rules ;;
 add) shift; fh_add_rule "$@" ;;
 update) shift; fh_update_rule "$@" ;;
 delete|remove) fh_delete_rule "${2:-}" ;;
 enable) fh_set_enabled "${2:-}" 1 ;;
 disable) fh_set_enabled "${2:-}" 0 ;;
 reload) fh_reconcile all; fh_result "$?" 'Rules reconciled' ;;
 logs)
   fh_lines=${2:-200}
   case "$fh_lines" in ''|*[!0-9]*) fh_json_error INVALID_COUNT 'Log count must be 1-2000'; exit 1;; esac
   [ "${#fh_lines}" -le 4 ] && [ "$fh_lines" -ge 1 ] && [ "$fh_lines" -le 2000 ] || { fh_json_error INVALID_COUNT 'Log count must be 1-2000'; exit 1; }
   printf '{"success":true,"data":"'; tail -n "$fh_lines" "$FH_LOG" | fh_escape; printf '"}\n';;
 clear-logs) : > "$FH_LOG"; fh_json_ok 'Logs cleared' ;;
 export) cat "$FH_RULES" ;;
 import) fh_import "${2:-}" ;;
 safe-on)
   : > "$FH_BASE/disable"
   if fh_unmount_all_scopes; then fh_json_ok 'Safe mode enabled; owned mounts removed'; else fh_json_error UNMOUNT_FAILED 'Safe mode enabled, but some mounts remain. Check logs or reboot with safe mode enabled.'; fi;;
 safe-off) rm -f "$FH_BASE/disable"; fh_reconcile all; fh_result "$?" 'Safe mode disabled' ;;
 *) fh_json_error INVALID_COMMAND 'Use status|list|add|update|delete|remove|enable|disable|reload|logs|clear-logs|export|import|safe-on|safe-off'; exit 2;;
esac
fh_action_rc=$?
fh_unlock
case "$fh_action" in add|update|enable|disable|delete|remove|import|reload|safe-off)
  # Start the expiry/storage monitor after releasing the configuration lock.
  sh "$MODDIR/service.sh" >/dev/null 2>&1;;
esac
exit "$fh_action_rc"
