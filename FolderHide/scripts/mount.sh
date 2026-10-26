#!/system/bin/sh
# All callers hold the same process-wide lock and run in PID 1's mount namespace.
# Ledger records include the kernel mount ID AND source identity; kernel IDs can
# be recycled within one boot and alone must never authorize an unmount.
fh_mount_id(){
  FH_TARGET=$1 awk '$5!=""{p=$5;gsub(/\\040/," ",p);gsub(/\\011/,"\t",p);gsub(/\\134/,"\\",p);if(p==ENVIRON["FH_TARGET"])id=$1}END{if(id!="")print id;else exit 1}' /proc/self/mountinfo
}
fh_is_mounted(){
  fh_entry=$(awk -F'|' -v id="$1" '$1==id{print;exit}' "$FH_MOUNTS")
  [ -n "$fh_entry" ] || return 1
  fh_target=$(printf '%s\n' "$fh_entry" | cut -d'|' -f2)
  fh_ledger_boot=$(printf '%s\n' "$fh_entry" | cut -d'|' -f5)
  [ "$fh_ledger_boot" = "$FH_BOOT_ID" ] || return 1
  fh_kernel_id=$(printf '%s\n' "$fh_entry" | cut -d'|' -f4)
  [ -n "$fh_kernel_id" ] && [ "$(fh_mount_id "$fh_target")" = "$fh_kernel_id" ] &&
    fh_inherited_mask "$1" "$fh_target" "$([ -d "$fh_target" ] && echo directory || echo file)"
}
fh_unmount_id(){
  fh_remove_id=$1; fh_unmount_failed=0
  : > "$FH_MOUNTS.tmp"
  while IFS='|' read -r fh_mid fh_target fh_kind fh_kernel_id fh_ledger_boot; do
    [ -n "$fh_mid" ] || continue
    if [ "$fh_mid" != "$fh_remove_id" ]; then
      printf '%s|%s|%s|%s|%s\n' "$fh_mid" "$fh_target" "$fh_kind" "$fh_kernel_id" "$fh_ledger_boot" >> "$FH_MOUNTS.tmp"
      continue
    fi
    fh_current_id=$(fh_mount_id "$fh_target")
    if [ "$fh_ledger_boot" != "$FH_BOOT_ID" ] || [ -z "$fh_kernel_id" ] || [ "$fh_current_id" != "$fh_kernel_id" ] ||
       ! fh_inherited_mask "$fh_mid" "$fh_target" "$([ -d "$fh_target" ] && echo directory || echo file)"; then
      # Never unmount somebody else's replacement or a legacy/unverified ledger entry.
      fh_log WARN "Discarded stale mount record $fh_mid; no foreign mount was removed"
      continue
    fi
    if ! umount "$fh_target" 2>> "$FH_LOG"; then
      fh_log ERROR "Unmount failed for rule $fh_mid: $fh_target"
      printf '%s|%s|%s|%s|%s\n' "$fh_mid" "$fh_target" "$fh_kind" "$fh_kernel_id" "$fh_ledger_boot" >> "$FH_MOUNTS.tmp"
      fh_unmount_failed=1
    else
      : # Keep empty-file inodes for safe recognition of inherited clones.
    fi
  done < "$FH_MOUNTS"
  mv "$FH_MOUNTS.tmp" "$FH_MOUNTS" || return 1
  [ "$fh_unmount_failed" = 0 ]
}
fh_unmount_all(){
  fh_all_failed=0
  # Unmount through ID copies; no pipeline subshell can swallow failures.
  fh_ids=$(cut -d'|' -f1 "$FH_MOUNTS")
  for fh_each_id in $fh_ids; do fh_unmount_id "$fh_each_id" || fh_all_failed=1; done
  [ "$fh_all_failed" = 0 ]
}
fh_expired(){ [ -n "$1" ] && [ "$(date +%s)" -ge "$1" ] 2>/dev/null; }
fh_apply_rule(){
  # Function variables have unique prefixes because POSIX shell has no portable local.
  fh_apply_id=$1; fh_apply_path=$2; fh_apply_type=$3; fh_apply_enabled=$4; fh_apply_mode=$5; fh_apply_until=$9
  if [ "$fh_apply_enabled" != 1 ] || [ -e "$FH_BASE/disable" ] || { [ "$fh_apply_mode" = temporary ] && fh_expired "$fh_apply_until"; }; then
    fh_unmount_id "$fh_apply_id"; return $?
  fi
  case "$fh_apply_mode" in global|temporary) ;; *)
    fh_log ERROR "Rule $fh_apply_id unsupported mode: $fh_apply_mode"; return 1;; esac
  if [ "${FH_NAMESPACE_WORKER:-}" = 1 ] && [ ! -e "$fh_apply_path" ]; then return 3; fi
  # Reject corrupt/legacy rule paths at the final privileged boundary too.
  fh_valid_path "$fh_apply_path" || { fh_log ERROR "Rule $fh_apply_id unsafe or unavailable path"; return 1; }
  [ "$FH_RESOLVED" = "$fh_apply_path" ] || { fh_log ERROR "Rule $fh_apply_id path now resolves elsewhere"; return 1; }
  if fh_is_mounted "$fh_apply_id"; then
    fh_existing_path=$(awk -F'|' -v id="$fh_apply_id" '$1==id{print $2;exit}' "$FH_MOUNTS")
    [ "$fh_existing_path" = "$fh_apply_path" ] && return 0
  fi
  # Drop stale entries (without touching external mounts).
  fh_unmount_id "$fh_apply_id" || return 1
  if fh_mount_id "$fh_apply_path" >/dev/null; then
    # A freshly forked namespace may inherit an existing module mask with a new
    # kernel mount ID. Adopt only a provable module mask, never an arbitrary mount.
    if [ "${FH_NAMESPACE_WORKER:-}" = 1 ] && fh_inherited_mask "$fh_apply_id" "$fh_apply_path" "$fh_apply_type"; then
      fh_apply_kernel_id=$(fh_mount_id "$fh_apply_path")
      printf '%s|%s|inherited|%s|%s\n' "$fh_apply_id" "$fh_apply_path" "$fh_apply_kernel_id" "$FH_BOOT_ID" >> "$FH_MOUNTS"
      return $?
    fi
    fh_log ERROR "Rule $fh_apply_id target already has an unowned mount"; return 1
  fi
  if [ "$fh_apply_type" = directory ] && [ -d "$fh_apply_path" ]; then
    fh_record_ownership "$fh_apply_id" "$fh_apply_path" directory || return 1
    mount -t tmpfs -o size=4k,mode=0555,nosuid,nodev,noexec,ro "folderhide-$fh_apply_id-$FH_BOOT_ID" "$fh_apply_path" 2>> "$FH_LOG" || { fh_log ERROR "Directory mask failed for rule $fh_apply_id"; return 1; }
    fh_apply_kind=tmpfs
  elif [ "$fh_apply_type" = file ] && [ -f "$fh_apply_path" ]; then
    fh_placeholder=$FH_RUNTIME/empty-$fh_apply_id
    : > "$fh_placeholder" && chmod 0444 "$fh_placeholder" || return 1
    fh_record_ownership "$fh_apply_id" "$fh_apply_path" file || return 1
    mount -o bind "$fh_placeholder" "$fh_apply_path" 2>> "$FH_LOG" || { fh_log ERROR "File mask failed for rule $fh_apply_id"; return 1; }
    fh_apply_kind=bind
  else
    fh_log ERROR "Rule $fh_apply_id path type changed"; return 1
  fi
  fh_apply_kernel_id=$(fh_mount_id "$fh_apply_path")
  if [ -z "$fh_apply_kernel_id" ]; then
    fh_log ERROR "Rule $fh_apply_id mount returned success but kernel mountinfo has no matching entry"
    return 1
  fi
  printf '%s|%s|%s|%s|%s\n' "$fh_apply_id" "$fh_apply_path" "$fh_apply_kind" "$fh_apply_kernel_id" "$FH_BOOT_ID" >> "$FH_MOUNTS" || return 1
  if [ "$fh_apply_kind" = bind ]; then
    if ! mount -o remount,bind,ro "$fh_apply_path" 2>> "$FH_LOG"; then
      fh_log ERROR "Rule $fh_apply_id file mask is not read-only; restoring"
      fh_unmount_id "$fh_apply_id"
      return 1
    fi
  fi
  fh_log INFO "Rule $fh_apply_id mask mounted (mount ID $fh_apply_kernel_id); app visibility is not verified"
}
fh_reconcile(){
  fh_requested=$1; fh_reconcile_failed=0; fh_reconcile_pending=0
  fh_adopt_inherited_masks
  # Restore orphaned/retargeted records, including namespaces forked after delete.
  fh_prune_ids=$(cut -d'|' -f1 "$FH_MOUNTS" | sort -u)
  for fh_prune_id in $fh_prune_ids; do
    fh_prune_expected=$(awk -F'|' -v id="$fh_prune_id" '$1==id{print $2;exit}' "$FH_RULES")
    if [ "${FH_NAMESPACE_WORKER:-}" = 1 ]; then
      case "$fh_prune_expected" in /data/media/*) fh_prune_expected=/storage/emulated/${fh_prune_expected#/data/media/};; esac
    fi
    if [ -z "$fh_prune_expected" ] || FH_EXPECTED=$fh_prune_expected awk -F'|' -v id="$fh_prune_id" '$1==id && $2!=ENVIRON["FH_EXPECTED"]{bad=1}END{exit !bad}' "$FH_MOUNTS"; then fh_unmount_id "$fh_prune_id" || fh_reconcile_failed=1; fi
  done
  while IFS='|' read -r rid path type enabled mode packages created updated until; do
    case "$rid" in ''|\#*) continue;; esac
    [ "$fh_requested" = all ] || [ "$rid" = "$fh_requested" ] || continue
    if [ "${FH_NAMESPACE_WORKER:-}" = 1 ]; then case "$path" in /data/media/*) path=/storage/emulated/${path#/data/media/};; esac; fi
    fh_apply_rule "$rid" "$path" "$type" "$enabled" "$mode" "$packages" "$created" "$updated" "$until"
    fh_reconcile_rc=$?
    case "$fh_reconcile_rc" in 0) ;; 3) fh_reconcile_pending=1;; *) fh_reconcile_failed=1;; esac
  done < "$FH_RULES"
  if [ "${FH_NAMESPACE_WORKER:-}" != 1 ] && [ "${FH_SKIP_NAMESPACE_SCAN:-0}" != 1 ]; then fh_sync_namespaces reconcile || fh_reconcile_failed=1; fi
  [ "$fh_reconcile_failed" = 0 ] || return 1
  [ "$fh_reconcile_pending" = 0 ] || return 3
  return 0
}

fh_record_ownership(){
  FH_OWN_ID=$1 FH_OWN_PATH=$2 FH_OWN_BOOT=$FH_BOOT_ID awk -F'|' '$1==ENVIRON["FH_OWN_ID"] && $2==ENVIRON["FH_OWN_PATH"] && $4==ENVIRON["FH_OWN_BOOT"]{found=1}END{exit !found}' "$FH_RUNTIME/ownership.db" && return 0
  printf '%s|%s|%s|%s\n' "$1" "$2" "$3" "$FH_BOOT_ID" >> "$FH_RUNTIME/ownership.db"
}
fh_inherited_mask(){
  # A current-boot origin manifest survives ledger loss and parent unmount, so
  # clones can still be restored. Files preserve their empty-source inode.
  FH_OWN_ID=$1 FH_OWN_PATH=$2 FH_OWN_BOOT=$FH_BOOT_ID awk -F'|' '$1==ENVIRON["FH_OWN_ID"] && $2==ENVIRON["FH_OWN_PATH"] && $4==ENVIRON["FH_OWN_BOOT"]{found=1}END{exit !found}' "$FH_RUNTIME/ownership.db" || return 1
  if [ "$3" = directory ]; then
    FH_OWN_SOURCE=folderhide-$1-$FH_BOOT_ID FH_OWN_MOUNT=$(fh_mount_id "$2") awk '$1==ENVIRON["FH_OWN_MOUNT"]{for(i=7;i<=NF;i++)if($i=="-" && $(i+1)=="tmpfs" && $(i+2)==ENVIRON["FH_OWN_SOURCE"])ok=1}END{exit !ok}' /proc/self/mountinfo
  else
    fh_own_inode=$(stat -c '%d:%i' "$FH_RUNTIME/empty-$1" 2>/dev/null) || return 1
    [ "$(stat -c '%d:%i' "$2" 2>/dev/null)" = "$fh_own_inode" ]
  fi
}
fh_adopt_inherited_masks(){
  # One mountinfo read per pass, not one whole-table scan per historical rule.
  FH_OWN_BOOT=$FH_BOOT_ID awk -F'|' 'FILENAME==ARGV[1]{if($4==ENVIRON["FH_OWN_BOOT"]){id[$2]=$1;kind[$2]=$3}next}
    {n=split($0,a," ");p=a[5];gsub(/\\040/," ",p);gsub(/\\011/,"\t",p);gsub(/\\134/,"\\",p);if(p in id)print id[p] "|" p "|" kind[p] "|" a[1]}' "$FH_RUNTIME/ownership.db" /proc/self/mountinfo > "$FH_RUNTIME/adopt-candidates.tmp"
  while IFS='|' read -r fh_origin_id fh_origin_target fh_origin_type fh_origin_mount; do
    fh_inherited_mask "$fh_origin_id" "$fh_origin_target" "$fh_origin_type" || continue
    FH_OWN_MOUNT=$fh_origin_mount awk -F'|' '$4==ENVIRON["FH_OWN_MOUNT"]{found=1}END{exit !found}' "$FH_MOUNTS" && continue
    printf '%s|%s|inherited|%s|%s\n' "$fh_origin_id" "$fh_origin_target" "$fh_origin_mount" "$FH_BOOT_ID" >> "$FH_MOUNTS"
  done < "$FH_RUNTIME/adopt-candidates.tmp"
}
