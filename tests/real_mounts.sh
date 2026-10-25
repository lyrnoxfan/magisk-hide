#!/bin/bash
# HOST LINUX ONLY. Real kernel mounts in an isolated, private namespace. No Android
# device, SELinux policy, FUSE stack, or KernelSU behavior is simulated as proven.
set -euo pipefail
[[ $(uname -s) == Linux ]] || exit 1
if [[ ${1:-} != --isolated ]]; then
  exec sudo env TEST_REAL_CASES="${TEST_REAL_CASES:-32}" unshare --mount --propagation private bash "$0" --isolated
fi
root=$(mktemp -d /tmp/folderhide-real-XXXXXX)
trap 'fh_unmount_all >/dev/null 2>&1 || :; rm -rf "$root"' EXIT
repo=$(cd "$(dirname "$0")/.." && pwd)
cp -r "$repo/FolderHide" "$root/module"
# Only the sandbox's data/allowed target prefix is changed. The mount backend and
# /proc/self/mountinfo are real. All mounts disappear with this private namespace.
sed -i "s@FH_BASE=/data/adb/folderhide@FH_BASE=$root/private@;s@/data/local/tmp@${root}/storage@g" "$root/module/scripts/core.sh"
mkdir "$root/storage"
export MODDIR=$root/module
. "$MODDIR/scripts/core.sh"
fh_bootstrap
fh_lock
cases=0
for n in $(seq 1 "${TEST_REAL_CASES:-32}"); do
  target="$root/storage/test $n 中文"
  if (( n % 2 )); then
    mkdir "$target"; printf 'original-%s' "$n" > "$target/sentinel"
  else
    printf 'original-%s' "$n" > "$target"
  fi
  fh_add_rule "$target" global '' '' >/dev/null
  id=$(fh_next_id); id=$((id-1))
  fh_is_mounted "$id"
  before=$(fh_mount_id "$target")
  fh_reconcile all
  [[ $(fh_mount_id "$target") == "$before" ]] # no re-mount churn
  if (( n % 2 )); then
    [[ ! -e "$target/sentinel" ]]
    [[ -z $(ls -A "$target") ]]
    if touch "$target/new" 2>/dev/null; then echo 'FAIL: directory mask writable'; exit 1; fi
  else
    [[ ! -s "$target" ]]
    if { echo bad > "$target"; } 2>/dev/null; then echo "FAIL: file mask writable"; exit 1; fi
  fi
  fh_set_enabled "$id" 0 >/dev/null
  ! fh_is_mounted "$id"
  if (( n % 2 )); then
    [[ $(cat "$target/sentinel") == "original-$n" ]]
  else
    [[ $(cat "$target") == "original-$n" ]]
  fi
  fh_set_enabled "$id" 1 >/dev/null
  fh_delete_rule "$id" >/dev/null
  if (( n % 2 )); then [[ $(cat "$target/sentinel") == "original-$n" ]]; else [[ $(cat "$target") == "original-$n" ]]; fi
  cases=$((cases+1))
done
# A separate pre-existing private namespace can retain the old view. Demonstrate
# this limitation, not merely print a disclaimer. The worker unshares before mask.
target="$root/storage/namespace-case";mkdir "$target";echo original > "$target/sentinel"
unshare --mount --propagation private bash -c 'touch "$1/ready"; while [[ ! -f "$1/go" ]]; do sleep .01; done; cat "$2/sentinel" > "$1/observed"' _ "$root" "$target" &
worker=$!
for wait_n in $(seq 1 500); do [[ -f "$root/ready" ]] && break; kill -0 "$worker"; sleep .01; done
[[ -f "$root/ready" ]]
fh_add_rule "$target" global '' '' >/dev/null
[[ ! -e "$target/sentinel" ]]
touch "$root/go";wait "$worker"
[[ $(cat "$root/observed") == original ]]
id=$(fh_next_id); id=$((id-1)); fh_delete_rule "$id" >/dev/null
# A pre-existing Android-like namespace is now deliberately covered by the
# namespace scanner. prctl changes only this test process's comm to zygote.
cat > "$root/observer.py" <<'PYOBSERVER'
import ctypes,os,pathlib,sys,time
ctypes.CDLL(None).prctl(15,b'zygote',0,0,0)
root=pathlib.Path(sys.argv[1]); target=pathlib.Path(sys.argv[2]); label=sys.argv[3]
(root/(label+'-ready')).touch()
for stage in ['masked','restored']:
    deadline=time.monotonic()+30
    while not (root/(label+'-'+stage)).exists():
        if time.monotonic()>deadline: sys.exit(124)
        time.sleep(.01)
    (root/(label+'-'+stage+'-result')).write_text('original' if (target/'sentinel').exists() else 'empty')
PYOBSERVER
for timing in before after; do
  target="$root/storage/coverage-$timing"; mkdir "$target"; echo original > "$target/sentinel"
  if [[ $timing == after ]]; then fh_add_rule "$target" global '' '' >/dev/null; fi
  unshare --mount --propagation private python3 "$root/observer.py" "$root" "$target" "$timing" &
  observer=$!
  for wait_n in $(seq 1 1000); do [[ -e "$root/$timing-ready" ]] && break; kill -0 "$observer"; sleep .01; done
  [[ -e "$root/$timing-ready" ]]
  if [[ $timing == before ]]; then fh_add_rule "$target" global '' '' >/dev/null; else fh_reconcile all; fi
  touch "$root/$timing-masked"
  for wait_n in $(seq 1 1000); do [[ -e "$root/$timing-masked-result" ]] && break; kill -0 "$observer"; sleep .01; done
  [[ -e "$root/$timing-masked-result" ]]
  [[ $(cat "$root/$timing-masked-result") == empty ]]
  # parent unmount precedes worker cleanup: the origin manifest must survive.
  id=$(fh_next_id);id=$((id-1));fh_set_enabled "$id" 0 >/dev/null
  touch "$root/$timing-restored"
  wait "$observer"
  [[ $(cat "$root/$timing-restored-result") == original ]]
  fh_delete_rule "$id" >/dev/null
 done
fh_unlock
echo "PASS: $cases real mount/restore lifecycle cases (alternating directories/files) and pre-existing namespace divergence reproduced; 2 namespace mask/restore cases passed"
