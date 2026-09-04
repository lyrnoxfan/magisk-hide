#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
fh_bootstrap
case "$1" in
 status) fh_status ;;
 list) fh_list_rules ;;
 add) shift; fh_add_rule "$@" ;;
 update) shift; fh_update_rule "$@" ;;
 delete|remove) fh_delete_rule "$2" ;;
 enable) fh_set_enabled "$2" 1 ;;
 disable) fh_set_enabled "$2" 0 ;;
 reload) fh_reconcile all; fh_json_ok 'Rules reconciled' ;;
 logs) tail -n "${2:-200}" "$FH_LOG" 2>/dev/null | fh_json_lines ;;
 clear-logs) : > "$FH_LOG"; fh_json_ok 'Logs cleared' ;;
 export) cat "$FH_RULES_JSON" ;;
 import) fh_import "$2" ;;
 safe-on) : > "$FH_BASE/disable"; fh_unmount_all; fh_json_ok 'Safe mode enabled' ;;
 safe-off) rm -f "$FH_BASE/disable"; fh_json_ok 'Safe mode disabled' ;;
 *) fh_json_error INVALID_COMMAND 'Use: status|list|add|update|delete|remove|enable|disable|reload|logs|export|import|safe-on|safe-off'; exit 2 ;;
esac
