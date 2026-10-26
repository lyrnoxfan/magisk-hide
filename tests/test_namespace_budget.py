#!/usr/bin/env python3
"""Namespace scanner regression on a synthetic proc tree, never enters real namespaces."""
import pathlib, subprocess, tempfile, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
class NamespaceBudget(unittest.TestCase):
 def test_idle_never_enumerates_proc(self):
  with tempfile.TemporaryDirectory() as tmp:
   p=pathlib.Path(tmp);(p/'rules').write_text('# empty\n');(p/'mounts').touch();(p/'ownership.db').touch()
   script=f'''. "{ROOT}/FolderHide/scripts/namespaces.sh"
FH_RUNTIME="{p}"; FH_RULES="{p}/rules"; FH_MOUNTS="{p}/mounts"
readlink() {{ echo unexpected-enumeration >&2; return 99; }}
fh_sync_namespaces reconcile
'''
   result=subprocess.run(['sh','-c',script],capture_output=True,text=True)
   self.assertEqual(result.returncode,0,result.stderr);self.assertEqual(result.stderr,'')
   self.assertIn('"observed":0',(p/'namespaces.json').read_text())
 def test_ineligible_process_does_not_hide_eligible_shared_namespace(self):
  with tempfile.TemporaryDirectory() as tmp:
   p=pathlib.Path(tmp);proc=p/'proc';proc.mkdir()
   for pid,uid in [(100,1000),(101,10001),(102,10002)]:
    d=proc/str(pid);(d/'ns').mkdir(parents=True);(d/'ns/mnt').symlink_to('mnt:[123]')
    (d/'status').write_text(f'Name:\tapp\nUid:\t{uid} {uid} {uid} {uid}\n');(d/'comm').write_text('app\n')
   (proc/'self/ns').mkdir(parents=True);(proc/'self/ns/mnt').symlink_to('mnt:[1]')
   source=(ROOT/'FolderHide/scripts/namespaces.sh').read_text().replace('/proc/',str(proc)+'/')
   (p/'scanner').write_text(source);(p/'rules').write_text('1|/data/local/tmp/test/file|file|1\n');(p/'mounts').touch();(p/'ownership.db').touch()
   result=subprocess.run(['sh','-c',f'''. "{p}/scanner"
FH_RUNTIME="{p}"; FH_RULES="{p}/rules"; FH_MOUNTS="{p}/mounts"; FH_LOG="{p}/log"; MODDIR="{ROOT}/FolderHide"
nsenter() {{ echo called >> "{p}/calls"; }}
fh_log() {{ :; }}
fh_sync_namespaces reconcile
'''],capture_output=True,text=True)
   self.assertEqual(result.returncode,0,result.stderr);self.assertEqual((p/'calls').read_text(),'called\n')
   self.assertIn('"verified":1',(p/'namespaces.json').read_text())
 def test_service_full_scan_once_per_six_local_checks(self):
  source=(ROOT/'FolderHide/service.sh').read_text();loop=source[source.index('fh_scope_tick=0'):]
  with tempfile.TemporaryDirectory() as tmp:
   script=f'''MODDIR="{tmp}"; FH_RULES="/dev/null"
fh_lock() {{ return 0; }}; fh_unlock() {{ :; }}
fh_reconcile() {{ echo "$FH_SKIP_NAMESPACE_SCAN"; }}
sleep() {{ ticks=$(( ${{ticks:-0}}+1 )); [ "$ticks" -lt 12 ] || exit 0; }}
{loop}'''
   result=subprocess.run(['sh','-c',script],capture_output=True,text=True)
   self.assertEqual(result.returncode,0,result.stderr)
   self.assertEqual(result.stdout.splitlines(),['0','1','1','1','1','1']*2)
 def test_expiry_bypasses_throttle_and_retries_failures(self):
  source=(ROOT/'FolderHide/service.sh').read_text();loop=source[source.index('fh_scope_tick=0'):]
  with tempfile.TemporaryDirectory() as tmp:
   p=pathlib.Path(tmp);rules=p/'rules';rules.write_text('1|/test|file|1|temporary||1|1|9999999999\n')
   script=f'''MODDIR="{tmp}"; FH_RULES="{rules}"; clock=1; calls=0
fh_lock() {{ return 0; }}; fh_unlock() {{ :; }}
date() {{ echo "$clock"; }}
fh_reconcile() {{ calls=$((calls+1)); echo "$FH_SKIP_NAMESPACE_SCAN"; [ "$calls" != 2 ]; }}
sleep() {{ clock=$((clock+1)); [ "$clock" -lt 5 ] || exit 0; if [ "$clock" = 2 ]; then echo '1|/test|file|1|temporary||1|1|2' > "$FH_RULES"; fi; }}
{loop}'''
   result=subprocess.run(['sh','-c',script],capture_output=True,text=True)
   self.assertEqual(result.returncode,0,result.stderr)
   self.assertEqual(result.stdout.splitlines(),['0','0','0','1'])
 def test_manual_restoration_does_not_use_service_throttle(self):
  # Execute real disable/delete functions with a recording sync primitive.
  with tempfile.TemporaryDirectory() as tmp:
   p=pathlib.Path(tmp);(p/'rules').write_text('1|/test|file|1|global||1|1|\n')
   script=f'''MODDIR="{ROOT}/FolderHide"
. "{ROOT}/FolderHide/scripts/core.sh"
FH_RULES="{p}/rules"; FH_MOUNTS="{p}/mounts"; FH_RUNTIME="{p}"
fh_require_id() {{ :; }}; fh_now() {{ echo 1; }}; fh_result() {{ [ "$1" = 0 ]; }}; fh_json_ok() {{ :; }}
fh_unmount_id() {{ echo local; }}
fh_sync_namespaces() {{ echo "$1:${{FH_SKIP_NAMESPACE_SCAN:-0}}"; }}
fh_reconcile() {{ fh_sync_namespaces reconcile; }}
fh_set_enabled 1 0
fh_delete_rule 1
fh_unmount_all() {{ echo all-local; }}
fh_unmount_all_scopes
'''
   result=subprocess.run(['sh','-c',script],capture_output=True,text=True)
   self.assertEqual(result.returncode,0,result.stderr)
   self.assertEqual(result.stdout.splitlines(),['reconcile:0','local','unmount:0','all-local','cleanup:0'])
if __name__=='__main__':unittest.main()
