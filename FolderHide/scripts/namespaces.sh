#!/system/bin/sh
# Eventual coverage, NOT an atomic pre-app hook: apps can read before the next
# pass or keep open descriptors. Never force-stop apps or relax SELinux.
fh_unmount_rule_scopes(){
  fh_scope_failed=0
  fh_unmount_id "$1" || fh_scope_failed=1
  fh_sync_namespaces unmount "$1" || fh_scope_failed=1
  [ "$fh_scope_failed" = 0 ]
}
fh_unmount_all_scopes(){
  fh_scope_failed=0
  fh_unmount_all || fh_scope_failed=1
  fh_sync_namespaces cleanup || fh_scope_failed=1
  [ "$fh_scope_failed" = 0 ]
}
fh_sync_namespaces(){
  # The caller holds the shared flock across enumeration and worker completion.
  # Scan zygotes and Android application UIDs; do not enter arbitrary daemons.
  # Existing ledger namespaces are also visited to restore mounts after disable.
  fh_ns_operation=$1; fh_ns_rule=${2:-}; fh_ns_seen=" $(readlink /proc/self/ns/mnt) "
  fh_ns_observed=0; fh_ns_verified=0; fh_ns_failed=0; fh_ns_pending=0
  for fh_proc in /proc/[0-9]*; do
    [ -r "$fh_proc/status" ] || continue
    fh_uid=''
    while read -r fh_key fh_value fh_rest; do
      if [ "$fh_key" = Uid: ]; then fh_uid=$fh_value; break; fi
    done < "$fh_proc/status" 2>/dev/null
    case "$fh_uid" in ''|*[!0-9]*) continue;; esac
    fh_comm=$(cat "$fh_proc/comm" 2>/dev/null)
    fh_app_id=$((fh_uid % 100000))
    fh_ns=$(readlink "$fh_proc/ns/mnt" 2>/dev/null) || continue
    fh_ns_number=$(printf %s "$fh_ns" | tr -cd '0-9')
    case "$fh_ns_number" in '') continue;; esac
    if [ "$fh_app_id" -lt 10000 ] && [ "$fh_comm" != zygote ] && [ "$fh_comm" != zygote64 ] && [ "$fh_comm" != webview_zygote ] && [ ! -s "$FH_RUNTIME/ns-$fh_ns_number.db" ]; then continue; fi
    case "$fh_ns_seen" in *" $fh_ns "*) continue;; esac
    fh_ns_seen="$fh_ns_seen$fh_ns "
    fh_ns_observed=$((fh_ns_observed+1))
    fh_pid=${fh_proc##*/}
    # Verify namespace identity again INSIDE the entered namespace, eliminating
    # PID reuse between enumeration and nsenter as an accidental wrong target.
    nsenter -t "$fh_pid" -m -- sh "$MODDIR/scripts/namespace-worker.sh" "$fh_ns" "$fh_ns_operation" "$fh_ns_rule" >/dev/null 2>> "$FH_LOG"
    fh_ns_rc=$?
    case "$fh_ns_rc" in
      0) fh_ns_verified=$((fh_ns_verified+1));;
      3) fh_ns_pending=$((fh_ns_pending+1));;
      *) fh_ns_failed=$((fh_ns_failed+1)); fh_log ERROR "Namespace $fh_ns (PID $fh_pid) $fh_ns_operation failed; app view is not verified";;
    esac
  done
  printf '{"observed":%s,"verified":%s,"failed":%s,"pending":%s}\n' "$fh_ns_observed" "$fh_ns_verified" "$fh_ns_failed" "$fh_ns_pending" > "$FH_RUNTIME/namespaces.json.tmp" && mv "$FH_RUNTIME/namespaces.json.tmp" "$FH_RUNTIME/namespaces.json"
  [ "$fh_ns_failed" = 0 ]
}
