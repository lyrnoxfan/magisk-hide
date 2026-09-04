#!/system/bin/sh
# Mount actions are isolated per rule: a failure never aborts later rules.
fh_is_mounted(){ grep -Fq "^$1|" "$FH_MOUNTS" 2>/dev/null; }
fh_record_mount(){ printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$FH_MOUNTS"; }
fh_unmount_id(){ id=$1; [ -f "$FH_MOUNTS" ] || return 0; grep "^$id|" "$FH_MOUNTS" 2>/dev/null | while IFS='|' read -r _ target _; do mountpoint -q "$target" 2>/dev/null && umount "$target" 2>/dev/null || true; done; awk -F'|' -v id="$id" '$1!=id' "$FH_MOUNTS" > "$FH_MOUNTS.tmp" && mv "$FH_MOUNTS.tmp" "$FH_MOUNTS"; }
fh_unmount_all(){ [ -f "$FH_MOUNTS" ] || return 0; tac "$FH_MOUNTS" 2>/dev/null | while IFS='|' read -r id target kind; do mountpoint -q "$target" 2>/dev/null && umount "$target" 2>/dev/null || true; done; : > "$FH_MOUNTS"; }
fh_expired(){ [ -z "$1" ] && return 1; [ "$(date +%s)" -ge "$1" ] 2>/dev/null; }
fh_apply_rule(){ id=$1 path=$2 type=$3 enabled=$4 mode=$5 packages=$6 created=$7 updated=$8 until=$9
 [ "$enabled" = 1 ] || return 0
 [ "$mode" != app_specific ] || { fh_log WARN "Rule $id skipped: app-specific hiding needs the optional Zygisk companion"; return 0; }
 [ "$mode" != temporary ] || { fh_expired "$until" && { fh_log INFO "Rule $id expired"; return 0; }; }
 [ -e "$path" ] || { fh_log WARN "Rule $id skipped: path disappeared"; return 0; }
 fh_is_mounted "$id" && return 0
 if [ "$type" = directory ]; then
   mount -t tmpfs -o mode=0755,nosuid,nodev tmpfs "$path" 2>/dev/null && fh_record_mount "$id" "$path" tmpfs && fh_log INFO "Mounted empty directory for $path" || fh_log ERROR "Rule $id mount failed: $path"
 else
   placeholder=$FH_RUNTIME/empty-$id; : > "$placeholder"; chmod 000 "$placeholder"
   mount -o bind "$placeholder" "$path" 2>/dev/null && fh_record_mount "$id" "$path" bind && fh_log INFO "Mounted empty file for $path" || fh_log ERROR "Rule $id mount failed: $path"
 fi
}
fh_reconcile(){ requested=$1; [ "$requested" = all ] && fh_unmount_all || fh_unmount_id "$requested"; while IFS='|' read -r id path type enabled mode packages created updated until; do [ "${id#\#}" != "$id" ] && continue; [ "$requested" = all ] || [ "$id" = "$requested" ] || continue; fh_apply_rule "$id" "$path" "$type" "$enabled" "$mode" "$packages" "$created" "$updated" "$until"; done < "$FH_RULES"; }
