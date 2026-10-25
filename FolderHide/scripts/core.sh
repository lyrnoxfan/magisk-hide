#!/system/bin/sh
# POSIX/BusyBox ash. Rule storage is a strict, versioned pipe-delimited database.
MODDIR=${MODDIR:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
FH_BASE=/data/adb/folderhide
FH_CONFIG=$FH_BASE/config
FH_RUNTIME=$FH_BASE/runtime
FH_LOGDIR=$FH_BASE/logs
FH_RULES=$FH_CONFIG/rules.db
FH_LOG=$FH_LOGDIR/module.log
FH_MOUNTS=$FH_RUNTIME/mounts.db
FH_LOCK=$FH_RUNTIME/operation.flock
FH_BOOT_ID=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
FH_HEADER='#folderhide-v1|id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until'

fh_now(){ date -u '+%Y-%m-%dT%H:%M:%SZ'; }
fh_log(){
  printf '%s [%s] %s\n' "$(fh_now)" "$1" "$2" >> "$FH_LOG"
  if [ "$(wc -c < "$FH_LOG")" -gt 262144 ]; then
    tail -n 1200 "$FH_LOG" > "$FH_LOG.tmp" && mv "$FH_LOG.tmp" "$FH_LOG"
  fi
  return 0
}
fh_escape(){
  # Read arbitrary UTF-8 as lines, escaping every JSON control character.
  LC_ALL=C awk 'BEGIN{ORS="";for(i=1;i<32;i++)c[sprintf("%c",i)]=sprintf("\\u%04x",i)}
    {if(NR>1)printf "\\n";for(i=1;i<=length($0);i++){x=substr($0,i,1);if(x=="\\")printf "\\\\";else if(x=="\"")printf "\\\"";else if(x in c)printf "%s",c[x];else printf "%s",x}}'
}
fh_json_ok(){ fh_json_data=${2:-'{}'}; printf '{"success":true,"message":"%s","data":%s}\n' "$(printf %s "$1" | fh_escape)" "$fh_json_data"; }
fh_json_error(){ printf '{"success":false,"error":{"code":"%s","message":"%s"}}\n' "$1" "$(printf %s "$2" | fh_escape)"; return 1; }
fh_bootstrap(){
  umask 077
  mkdir -p "$FH_CONFIG" "$FH_RUNTIME" "$FH_LOGDIR" "$FH_BASE/backup" || return 1
  [ -f "$FH_RULES" ] || printf '%s\n' "$FH_HEADER" > "$FH_RULES"
  touch "$FH_MOUNTS" "$FH_LOG" "$FH_RUNTIME/ownership.db"
  chmod 0700 "$FH_BASE" "$FH_CONFIG" "$FH_RUNTIME" "$FH_LOGDIR" "$FH_BASE/backup" || return 1
  chmod 0600 "$FH_RULES" "$FH_MOUNTS" "$FH_LOG" "$FH_RUNTIME/ownership.db" || return 1
  [ -n "$FH_BOOT_ID" ] || return 1
  # Recovery must remain available even if the rule database is corrupt.
  case "${1:-}" in safe-on|logs|clear-logs|export|import) return 0;; esac
  fh_database_shape "$FH_RULES"
}
fh_database_shape(){
  awk -F'|' 'NR==1{if($0!="#folderhide-v1|id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until" && $0!="#id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until")exit 1;next}
    NF!=9 || $1!~/^[0-9]+$/ || length($1)>15 || $4!~/^[01]$/ || ($3!="file" && $3!="directory") || ($5!="global" && $5!="temporary" && $5!="app_specific") || $6!~/^[A-Za-z0-9_.,]*$/ || $7!~/^[0-9TZ:-]+$/ || $8!~/^[0-9TZ:-]+$/ || ($9!="" && ($9!~/^[0-9]+$/ || length($9)>10)) {exit 1}
    seen[$1]++ {exit 1} END{if(NR==0)exit 1}' "$1"
}
fh_lock(){
  # Kernel flock is atomic, crash-safe and released on reboot; shell PID/dir locks
  # cannot safely compare-and-delete stale owners when multiple waiters race.
  command -v flock >/dev/null 2>&1 || return 1
  exec 9> "$FH_LOCK" || return 1
  fh_lock_wait=0
  while ! flock -x -n 9; do
    fh_lock_wait=$((fh_lock_wait+1))
    [ "$fh_lock_wait" -lt 100 ] || { exec 9>&-; return 1; }
    sleep 0.1
  done
  trap 'fh_unlock' 0
  trap 'exit 130' INT
  trap 'exit 143' TERM
}
fh_unlock(){ flock -u 9; exec 9>&-; trap - 0 INT TERM; }

fh_valid_id(){ case "$1" in ''|*[!0-9]*) return 1;; esac; [ "${#1}" -le 15 ]; }
fh_valid_path(){
  # Only mask descendants of user storage / test scratch, never a storage root.
  # Resolve symlinks to prevent redirecting a seemingly safe path onto /data/adb.
  case "$1" in ''|*'|'*|*'
'*|*'\'*|*/../*|*/./*|*/..|*/.|*//*|*/) return 1;; esac
  printf %s "$1" | LC_ALL=C grep -q '[[:cntrl:]]' && return 1
  FH_RESOLVED=$(readlink -f "$1" 2>/dev/null) || return 1
  case "$FH_RESOLVED" in
    /storage/emulated/*/*)
      fh_relative=${FH_RESOLVED#/storage/emulated/}; fh_user=${fh_relative%%/*}
      case "$fh_user" in ''|*[!0-9]*) return 1;; esac;;
    /data/media/*/*)
      fh_relative=${FH_RESOLVED#/data/media/}; fh_user=${fh_relative%%/*}
      case "$fh_user" in ''|*[!0-9]*) return 1;; esac;;
    /data/local/tmp/*) ;;
    *) return 1;;
  esac
  [ -f "$FH_RESOLVED" ] || [ -d "$FH_RESOLVED" ] || return 1
  [ ! -L "$FH_RESOLVED" ]
}
fh_validate_rule(){
  fh_valid_path "$1" || { fh_json_error INVALID_PATH 'Only existing files/directories below user storage or /data/local/tmp are supported; roots, control characters and unsafe symlinks are rejected'; return 1; }
  case "$2" in global) [ -z "$3" ] || { fh_json_error INVALID_EXPIRY 'Global rules cannot have an expiry'; return 1; };;
    temporary)
      case "$3" in ''|*[!0-9]*) fh_json_error INVALID_EXPIRY 'Temporary rules require a future Unix timestamp'; return 1;; esac
      [ "${#3}" -le 10 ] && [ "$3" -gt "$(date +%s)" ] || { fh_json_error INVALID_EXPIRY 'Expiry must be in the future'; return 1; };;
    app_specific) fh_json_error UNSUPPORTED_MODE 'KSU does not apply per-app rules; use the FolderHide LSPosed companion APK and disable overlapping global rules'; return 1;;
    *) fh_json_error INVALID_MODE 'Use global or temporary'; return 1;;
  esac
}
fh_find(){ awk -F'|' -v id="$1" '$1==id {found=1;print;exit} END{if(!found)exit 1}' "$FH_RULES"; }
fh_require_id(){ fh_valid_id "$1" && fh_find "$1" >/dev/null || { fh_json_error NOT_FOUND 'Rule does not exist'; return 1; }; }
fh_next_id(){ awk -F'|' 'BEGIN{n=0} $1!~/^#/ && $1+0>n {n=$1+0} END{printf "%.0f\n",n+1}' "$FH_RULES"; }
fh_list_rules(){
  printf '{"success":true,"data":['; fh_first=1
  while IFS='|' read -r fh_id fh_path fh_type fh_enabled fh_mode fh_packages fh_created fh_updated fh_until; do
    case "$fh_id" in ''|\#*) continue;; esac
    [ "$fh_first" = 1 ] || printf ','; fh_first=0
    printf '{"id":"%s","path":"%s","type":"%s","enabled":%s,"mode":"%s","packages":[],"created_at":"%s","updated_at":"%s","temporary_until":"%s","mounted":%s}' \
      "$fh_id" "$(printf %s "$fh_path" | fh_escape)" "$fh_type" "$fh_enabled" "$fh_mode" "$fh_created" "$fh_updated" "$fh_until" "$(fh_is_mounted "$fh_id" && echo true || echo false)"
  done < "$FH_RULES"
  printf ']}\n'
}
fh_result(){
  if [ "$1" = 0 ]; then
    fh_json_ok "$2" "{\"id\":\"${3:-}\",\"safe_mode\":$([ -e "$FH_BASE/disable" ] && echo true || echo false)}"
  else
    printf '{"success":false,"error":{"code":"APPLY_FAILED","message":"Configuration was saved, but a mount/unmount failed. Check logs; do not add the rule again."},"data":{"saved":true,"id":"%s"}}\n' "${3:-}"
    return 1
  fi
}
fh_add_rule(){
  fh_path=$1; fh_mode=${2:-global}; fh_packages=${3:-}; fh_until=${4:-}
  [ -z "$fh_packages" ] || { fh_json_error UNSUPPORTED_MODE 'Package lists are not supported'; return 1; }
  fh_validate_rule "$fh_path" "$fh_mode" "$fh_until" || return 1
  fh_path=$FH_RESOLVED
  awk -F'|' -v p="$fh_path" '$2==p {found=1} END{exit !found}' "$FH_RULES" && { fh_json_error DUPLICATE_RULE 'Path already has a rule'; return 1; }
  # Parent/child masks interfere with restoration and ownership. Reject both orders.
  fh_overlap "$fh_path" '' && { fh_json_error OVERLAPPING_RULE 'Parent or child path already has a rule'; return 1; }
  fh_id=$(fh_next_id); fh_valid_id "$fh_id" || { fh_json_error ID_EXHAUSTED 'Rule ID space exhausted'; return 1; }; fh_time=$(fh_now); fh_type=directory; [ -f "$fh_path" ] && fh_type=file
  cp "$FH_RULES" "$FH_RULES.tmp" && printf '%s|%s|%s|1|%s||%s|%s|%s\n' "$fh_id" "$fh_path" "$fh_type" "$fh_mode" "$fh_time" "$fh_time" "$fh_until" >> "$FH_RULES.tmp" && mv "$FH_RULES.tmp" "$FH_RULES" || return 1
  fh_reconcile "$fh_id"; fh_rc=$?; fh_result "$fh_rc" 'Rule saved' "$fh_id"
}
fh_overlap(){ awk -F'|' -v p="$1" -v id="$2" '$1!~/^#/ && $1!=id && (index($2,p"/")==1 || index(p,$2"/")==1){found=1} END{exit !found}' "$FH_RULES"; }
fh_set_enabled(){
  fh_require_id "$1" || return 1
  awk -F'|' -v OFS='|' -v id="$1" -v val="$2" -v now="$(fh_now)" '$1==id{$4=val;$8=now}{print}' "$FH_RULES" > "$FH_RULES.tmp" && mv "$FH_RULES.tmp" "$FH_RULES" || return 1
  fh_reconcile "$1"; fh_rc=$?; fh_result "$fh_rc" 'Rule updated' "$1"
}
fh_delete_rule(){
  fh_require_id "$1" || return 1
  fh_unmount_rule_scopes "$1" || { fh_json_error UNMOUNT_FAILED 'Rule retained because its mount could not be removed'; return 1; }
  awk -F'|' -v id="$1" '$1!=id{print}' "$FH_RULES" > "$FH_RULES.tmp" && mv "$FH_RULES.tmp" "$FH_RULES" || return 1
  fh_json_ok 'Rule deleted'
}
fh_update_rule(){
  fh_require_id "$1" || return 1
  [ -z "${4:-}" ] || { fh_json_error UNSUPPORTED_MODE 'Package lists are not supported'; return 1; }
  fh_validate_rule "$2" "${3:-global}" "${5:-}" || return 1
  fh_new_path=$FH_RESOLVED
  awk -F'|' -v id="$1" -v p="$fh_new_path" '$1!=id && $2==p{found=1} END{exit !found}' "$FH_RULES" && { fh_json_error DUPLICATE_RULE 'Path already has a rule'; return 1; }
  fh_overlap "$fh_new_path" "$1" && { fh_json_error OVERLAPPING_RULE 'Parent or child path already has a rule'; return 1; }
  fh_unmount_rule_scopes "$1" || { fh_json_error UNMOUNT_FAILED 'Rule was not changed because unmount failed'; return 1; }
  fh_new_type=directory; [ -f "$fh_new_path" ] && fh_new_type=file
  # Pass path via ENVIRON: awk -v would interpret backslash escapes in user data.
  FH_NEW_PATH=$fh_new_path awk -F'|' -v OFS='|' -v id="$1" -v t="$fh_new_type" -v m="${3:-global}" -v u="${5:-}" -v now="$(fh_now)" '$1==id{$2=ENVIRON["FH_NEW_PATH"];$3=t;$5=m;$6="";$8=now;$9=u}{print}' "$FH_RULES" > "$FH_RULES.tmp" && mv "$FH_RULES.tmp" "$FH_RULES" || return 1
  fh_reconcile "$1"; fh_rc=$?; fh_result "$fh_rc" 'Rule updated' "$1"
}
fh_import(){
  # Import the same .db format that export emits, never copy unchecked input into live state.
  [ -f "$1" ] && [ "$(wc -c < "$1")" -le 1048576 ] || { fh_json_error INVALID_IMPORT 'Import requires a database file up to 1 MiB'; return 1; }
  cp "$1" "$FH_RUNTIME/import.db" || return 1
  if ! awk -F'|' 'NR==1{if($0!="#folderhide-v1|id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until" && $0!="#id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until")exit 1;next}
    NF!=9 || $1!~/^[0-9]+$/ || length($1)>15 || $4!~/^[01]$/ || ($3!="file" && $3!="directory") || ($5!="global" && $5!="temporary") || $6!="" || ($5=="global" && $9!="") || ($5=="temporary" && ($9!~/^[0-9]+$/ || length($9)>10)) || $7!~/^[0-9TZ:-]+$/ || $8!~/^[0-9TZ:-]+$/ {exit 1}
    seen[$1]++ || paths[$2]++ {exit 1}
    {for(p in paths)if(p!=$2 && (index(p,$2"/")==1 || index($2,p"/")==1))exit 1} END{if(NR==0)exit 1}' "$FH_RUNTIME/import.db"; then
    fh_json_error INVALID_IMPORT 'Invalid, duplicate, overlapping or unsupported database entries'; return 1
  fi
  while IFS='|' read -r i p t e m pk c u x; do
    case "$i" in \#*) continue;; esac
    fh_valid_path "$p" && [ "$p" = "$FH_RESOLVED" ] || { fh_json_error INVALID_IMPORT 'Import contains an unsafe or missing path'; return 1; }
    actual=directory; [ -f "$p" ] && actual=file
    [ "$t" = "$actual" ] || { fh_json_error INVALID_IMPORT 'Stored type does not match path'; return 1; }
  done < "$FH_RUNTIME/import.db"
  cp "$FH_RULES" "$FH_BASE/backup/rules-$(date +%s)-$$.db" || return 1
  fh_unmount_all_scopes || { fh_json_error UNMOUNT_FAILED 'Import not committed because unmount failed'; return 1; }
  mv "$FH_RUNTIME/import.db" "$FH_RULES" || return 1
  fh_reconcile all; fh_rc=$?; fh_result "$fh_rc" 'Rules imported'
}
. "$MODDIR/scripts/mount.sh"
. "$MODDIR/scripts/namespaces.sh"
fh_status(){
  fh_count=0; fh_mounted=0
  while IFS='|' read -r i p t e rest; do
    case "$i" in ''|\#*) continue;; esac
    fh_count=$((fh_count+1)); fh_is_mounted "$i" && fh_mounted=$((fh_mounted+1))
  done < "$FH_RULES"
  fh_enabled=$(awk -F'|' '$1!~/^#/ && $4==1{n++}END{print n+0}' "$FH_RULES")
  fh_version=$(sed -n 's/^version=//p' "$MODDIR/module.prop")
  printf '{"success":true,"data":{"enabled_rules":%s,"total_rules":%s,"mounted_rules":%s,"version":"%s","android":"%s","selinux":"%s","safe_mode":%s,"app_specific_supported":false,"visibility_scope":"system_and_observed_app_namespaces","service_running":%s,"namespace_report":%s}}\n' \
    "$fh_enabled" "$fh_count" "$fh_mounted" "$fh_version" "$(getprop ro.build.version.release 2>/dev/null | fh_escape)" "$( (getenforce 2>/dev/null || echo unknown) | fh_escape)" "$([ -e "$FH_BASE/disable" ] && echo true || echo false)" "$(fh_service_alive && echo true || echo false)" "$(cat "$FH_RUNTIME/namespaces.json" 2>/dev/null || printf '{"observed":0,"verified":0,"failed":0,"pending":0}')"
}
fh_service_alive(){
  fh_service_pid=$(cat "$FH_RUNTIME/service.pid" 2>/dev/null)
  case "$fh_service_pid" in ''|*[!0-9]*) return 1;; esac
  kill -0 "$fh_service_pid" 2>/dev/null && tr '\000' ' ' < "/proc/$fh_service_pid/cmdline" 2>/dev/null | grep -Fq "$MODDIR/service.sh"
}
