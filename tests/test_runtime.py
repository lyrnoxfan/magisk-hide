#!/usr/bin/env python3
"""Host-only sandbox: production shell, mocked Android/mount commands, no real mounts.
Every invocation copies the module and rewrites its private data/proc/test-root paths.
This validates control-plane behavior, never Android or app visibility.
"""
import json, os, pathlib, random, shutil, subprocess, tempfile, unittest
ROOT = pathlib.Path(__file__).resolve().parents[1]
class RuntimeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='folderhide-tests-')
        self.root = pathlib.Path(self.tmp.name)
        self.mod = self.root / 'module'; shutil.copytree(ROOT / 'FolderHide', self.mod)
        self.base = self.root / 'private'; self.storage = self.root / 'storage'; self.storage.mkdir()
        self.info = self.root / 'mountinfo'; self.info.write_text('')
        self.bin = self.root / 'bin'; self.bin.mkdir()
        for path in self.mod.rglob('*.sh'):
            text = path.read_text().replace('FH_BASE=/data/adb/folderhide', f'FH_BASE={self.base}').replace('/data/local/tmp', str(self.storage)).replace('/proc/self/mountinfo', str(self.info))
            # Never spawn long-lived services in host unit tests.
            text = text.replace('sh "$MODDIR/service.sh" >/dev/null 2>&1', ':')
            path.write_text(text)
        self.stub('id', '#!/bin/sh\necho 0\n')
        self.stub('readlink', '#!/bin/sh\ncase "$1" in /proc/self/ns/mnt|/proc/1/ns/mnt) echo "mnt:[mock]";; *) exec /usr/bin/readlink "$@";; esac\n')
        self.stub('getprop', '#!/bin/sh\necho 17\n'); self.stub('getenforce', '#!/bin/sh\necho Enforcing\n')
        self.stub('mount', '''#!/usr/bin/env python3
import os,pathlib,sys
p=pathlib.Path(os.environ['TEST_INFO']); root=p.parent
if (root/'fail-mount').exists(): sys.exit(1)
if (root/'fake-success').exists(): sys.exit(0)
if any('remount' in a for a in sys.argv): sys.exit(0)
q=sys.argv[-1].replace('\\\\','\\\\134').replace(' ','\\\\040')
number=root/'nextid'; n=int(number.read_text())+1 if number.exists() else 100
number.write_text(str(n)); p.write_text(p.read_text()+f'{n} 1 0:1 / {q} rw - tmpfs {sys.argv[-2]} rw\\n')
''')
        self.stub('umount', '''#!/usr/bin/env python3
import os,pathlib,sys
p=pathlib.Path(os.environ['TEST_INFO'])
if (p.parent/'fail-unmount').exists(): sys.exit(1)
q=sys.argv[-1].replace('\\\\','\\\\134').replace(' ','\\\\040')
p.write_text(''.join(x+'\\n' for x in p.read_text().splitlines() if x.split()[4]!=q))
''')
        (self.mod/'scripts/namespaces.sh').write_text('fh_sync_namespaces(){ return 0; }\nfh_unmount_rule_scopes(){ fh_unmount_id "$1"; }\nfh_unmount_all_scopes(){ fh_unmount_all; }\n')
        self.env = dict(os.environ, PATH=f'{self.bin}:'+os.environ['PATH'], TEST_INFO=str(self.info))
    def tearDown(self):
        pidfile=self.base/'runtime/service.pid'
        if pidfile.exists():
            try:
                pid=int(pidfile.read_text());cmd=pathlib.Path(f'/proc/{pid}/cmdline').read_bytes()
                if str(self.mod).encode() in cmd: os.kill(pid,15)
            except (OSError,ValueError):pass
        self.tmp.cleanup()
    def stub(self,name,text):
        p=self.bin/name;p.write_text(text);p.chmod(0o755)
    def command(self, *args):
        return subprocess.run(['busybox','ash',str(self.mod/'action.sh'),*map(str,args)],capture_output=True,text=True,env=self.env,timeout=20)
    def call(self,*args,ok=True):
        p=self.command(*args)
        try: data=json.loads(p.stdout)
        except Exception: self.fail(f'Invalid JSON for {args}: {p.returncode} {p.stdout!r} {p.stderr!r}')
        self.assertEqual(data['success'],ok,(args,data,p.stderr))
        self.assertEqual(p.returncode==0,ok,(args,data,p.stderr))
        return data
    def folder(self,name='example'): p=self.storage/name;p.mkdir(parents=True);return p
    def test_lifecycle(self):
        p=self.folder('a space 中文 \'$`"'); i=self.call('add',p)['data']['id']
        self.assertEqual(self.call('status')['data']['mounted_rules'],1)
        self.assertTrue(self.call('list')['data'][0]['mounted'])
        self.call('disable',i);self.assertEqual(self.call('status')['data']['mounted_rules'],0)
        self.call('enable',i);self.call('delete',i)
        self.assertEqual(self.call('list')['data'],[])
    def test_failure_is_saved_not_success(self):
        (self.root/'fail-mount').touch();r=self.call('add',self.folder(),ok=False)
        self.assertEqual(r['error']['code'],'APPLY_FAILED');self.assertTrue(r['data']['saved'])
        self.assertEqual(self.call('status')['data']['mounted_rules'],0)
        (self.root/'fail-mount').unlink();self.call('reload')
        self.assertEqual(self.call('status')['data']['mounted_rules'],1)
    def test_fake_success_not_mounted(self):
        (self.root/'fake-success').touch();self.call('add',self.folder(),ok=False)
        self.assertEqual(self.call('status')['data']['mounted_rules'],0)
    def test_failed_unmount_preserves_rule_and_ledger(self):
        i=self.call('add',self.folder())['data']['id'];(self.root/'fail-unmount').touch()
        self.call('delete',i,ok=False);self.assertTrue(self.call('list')['data'][0]['mounted'])
        self.call('safe-on',ok=False);self.assertTrue(self.call('status')['data']['safe_mode'])
        (self.root/'fail-unmount').unlink();self.call('reload');self.call('delete',i)
    def test_no_foreign_unmount(self):
        i=self.call('add',self.folder())['data']['id'];text=self.info.read_text();self.info.write_text(text.replace('100 ','999 ',1).replace('folderhide-', 'foreign-'))
        self.assertEqual(self.call('status')['data']['mounted_rules'],0)
        self.call('delete',i);self.assertIn('999 ',self.info.read_text())
    def test_recycled_mount_id_foreign_source(self):
        i=self.call('add',self.folder())['data']['id']
        text=self.info.read_text();self.info.write_text(text.replace('folderhide-', 'foreign-'))
        self.assertEqual(self.call('status')['data']['mounted_rules'],0)
        self.call('delete',i);self.assertEqual(self.info.read_text(),text.replace('folderhide-', 'foreign-'))
    def test_expiry(self):
        import time
        i=self.call('add',self.folder(),'temporary','',str(int(time.time())+60))['data']['id']
        db=self.base/'config/rules.db';rows=db.read_text().splitlines();cols=rows[1].split('|');cols[-1]='1';rows[1]='|'.join(cols);db.write_text('\n'.join(rows)+'\n')
        self.call('reload');self.assertFalse(self.call('list')['data'][0]['mounted']);self.call('delete',i)
    def test_reject_unsafe_and_unsupported(self):
        folder=self.folder();link=self.storage/'unsafe';link.symlink_to('/etc')
        for path in ['/','/data','/data/adb','/proc',self.storage,link,folder/'..',str(folder)+'/',str(folder)+'\n',self.storage/'missing',self.storage/'a|b']:
            with self.subTest(path=path): self.call('add',path,ok=False)
        self.call('add',folder,'app_specific','com.example',ok=False)
        self.call('add',folder,'temporary','','0',ok=False)
        self.call('add',folder,'temporary','','9'*20,ok=False)
        self.call('add',folder,'unknown',ok=False)
        self.call('delete','999',ok=False)
    def test_android_storage_user_paths(self):
        # Relocate both production Android prefixes into a private host sandbox.
        # Keep the actual case matching / UID extraction logic unchanged.
        android = self.root/'android'; android.mkdir()
        core=self.mod/'scripts/core.sh'
        text=core.read_text()
        prefixes=['/storage/emulated/','/data/media/']
        for prefix in prefixes:
            text=text.replace(prefix,str(android/prefix.strip('/'))+'/')
        core.write_text(text)
        for prefix in prefixes:
            base=android/prefix.strip('/');base.mkdir(parents=True)
            for uid in ['0','10','999']:
                home=base/uid;home.mkdir()
                folder=home/'Download'/'测试 folder';folder.mkdir(parents=True)
                i=self.call('add',folder)['data']['id']
                self.call('delete',i)
                self.call('add',home,ok=False)
            bad=base/'not-a-user'/'Download';bad.mkdir(parents=True)
            self.call('add',bad,ok=False)
            self.call('add',base,ok=False)
            unsafe=base/'0'/'unsafe';unsafe.symlink_to('/etc')
            self.call('add',unsafe,ok=False)
            safe=base/'0'/'safe';safe.symlink_to(base/'10'/'Download'/'测试 folder')
            i=self.call('add',safe)['data']['id']
            self.assertEqual(self.call('list')['data'][0]['path'],str(safe.resolve()))
            self.call('delete',i)

    def test_overlap_and_update(self):
        p=self.folder();c=p/'child';c.mkdir();i=self.call('add',p)['data']['id']
        self.call('add',p,ok=False);self.call('add',c,ok=False)
        q=self.folder('second');self.call('update',i,q);self.assertEqual(self.call('list')['data'][0]['path'],str(q))
        self.call('add',c);self.call('update',i,p,ok=False)
    def test_export_import(self):
        p=self.folder();self.call('add',p);export=self.command('export');self.assertEqual(export.returncode,0)
        saved=self.root/'backup.db';saved.write_text(export.stdout);self.call('safe-on');self.call('import',saved)
        self.assertEqual(len(self.call('list')['data']),1)
        self.call('safe-off');self.assertEqual(self.call('status')['data']['mounted_rules'],1)
        for bad in ['[]','',export.stdout+'bogus\n',export.stdout+export.stdout.splitlines()[1]+'\n',export.stdout.replace('|global|','|app_specific|'),export.stdout.replace(str(p),'/data/adb')]:
            with self.subTest(bad=bad): saved.write_text(bad);self.call('import',saved,ok=False)
        self.assertEqual(len(self.call('list')['data']),1)
    def test_corruption_fails_closed(self):
        self.call('add',self.folder());backup=self.root/'valid.db';backup.write_text(self.command('export').stdout)
        (self.base/'config/rules.db').write_text('[]\n')
        self.call('reload',ok=False);self.call('safe-on');self.assertEqual(self.info.read_text(),'')
        self.call('logs');self.call('import',backup);self.assertEqual(len(self.call('list')['data']),1)
    def test_mount_id_escaping(self):
        p=self.folder('two words');i=self.call('add',p)['data']['id'];self.assertTrue(self.call('list')['data'][0]['mounted']);self.call('delete',i)
    def test_lock_recovery_and_serialization(self):
        self.call('status');lock=self.base/'runtime/operation.flock'
        # A killed holder releases the kernel lock without deleting any lock file.
        holder=subprocess.Popen(['flock','--no-fork',str(lock),'sleep','30']);__import__('time').sleep(.1);holder.kill();holder.wait()
        self.call('status')
        ps=[subprocess.Popen(['busybox','ash',str(self.mod/'action.sh'),'add',str(self.folder(f'parallel{i}'))],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,env=self.env) for i in range(8)]
        ids=[]
        for p in ps:
            out,err=p.communicate(timeout=30);self.assertEqual(p.returncode,0,(out,err));ids.append(json.loads(out)['data']['id'])
        self.assertEqual(len(set(ids)),8);self.assertEqual(self.call('status')['data']['mounted_rules'],8)
    def test_service_expiry_retry_and_singleton(self):
        import time
        p=self.folder();expiry=str(int(time.time())+2)
        self.call('add',p,'temporary','',expiry)
        # Reintroduce a missing target after a failed application, as after unlock.
        retry=self.folder('after-unlock');(self.root/'fail-mount').touch()
        self.call('add',retry,ok=False);(self.root/'fail-mount').unlink()
        retry.rmdir()
        subprocess.run(['busybox','ash',str(self.mod/'service.sh')],env=self.env,check=True,timeout=10)
        deadline=time.monotonic()+5
        while not self.call('status')['data']['service_running'] and time.monotonic()<deadline:time.sleep(.05)
        self.assertTrue(self.call('status')['data']['service_running'])
        pid=(self.base/'runtime/service.pid').read_text()
        subprocess.run(['busybox','ash',str(self.mod/'service.sh')],env=self.env,check=True,timeout=10)
        self.assertEqual((self.base/'runtime/service.pid').read_text(),pid)
        retry.mkdir();deadline=time.monotonic()+10
        while time.monotonic()<deadline:
            rows=self.call('list')['data']
            if not rows[0]['mounted'] and rows[1]['mounted']:break
            time.sleep(.1)
        self.assertFalse(rows[0]['mounted']);self.assertTrue(rows[1]['mounted'])
        self.call('safe-on');self.assertEqual(self.call('status')['data']['mounted_rules'],0)
    def test_previous_boot_ledger_is_not_trusted(self):
        self.call('add',self.folder());ledger=self.base/'runtime/mounts.db'
        fields=ledger.read_text().strip().split('|');fields[-1]='old-boot';ledger.write_text('|'.join(fields)+'\n')
        self.assertEqual(self.call('status')['data']['mounted_rules'],0)
        self.call('delete','1');self.assertNotEqual(self.info.read_text(),'')
    def test_namespace_and_root_errors(self):
        self.stub('id','#!/bin/sh\necho 2000\n');self.call('reload',ok=False)
        self.stub('id','#!/bin/sh\necho 0\n')
        self.stub('readlink','#!/bin/sh\ncase "$1" in /proc/self/ns/mnt|/proc/1/ns/mnt) exit 1;; *) exec /usr/bin/readlink "$@";; esac\n')
        self.assertEqual(self.call('add',self.folder(),ok=False)['error']['code'],'NAMESPACE_UNAVAILABLE')
    def test_randomized_state_machine(self):
        # Reproducible randomized transitions, not hundreds of identical smoke runs.
        rng=random.Random(int(os.environ.get("TEST_SEED","20261025")));paths=[self.folder(f'path{i} 中文') for i in range(12)];rules={};safe=False
        for step in range(int(os.environ.get("TEST_STEPS","320"))):
            action=rng.choice(['add','disable','enable','delete','safe','reload','external-loss'])
            if action=='add':
                available=[p for p in paths if str(p) not in [r[0] for r in rules.values()]]
                if available:
                    p=rng.choice(available);i=self.call('add',p)['data']['id'];rules[i]=[str(p),True]
            elif action in ['disable','enable','delete'] and rules:
                i=rng.choice(list(rules));self.call(action,i)
                if action=='delete':del rules[i]
                else:rules[i][1]=action=='enable'
            elif action=='safe':
                safe=not safe;self.call('safe-on' if safe else 'safe-off')
            elif action=='external-loss':self.info.write_text('');self.call('reload')
            else:self.call('reload')
            actual=self.call('list')['data'];self.assertEqual(len(actual),len(rules),step)
            for row in actual:self.assertEqual(row['mounted'],rules[row['id']][1] and not safe,(step,row))
            self.assertEqual(self.call('status')['data']['mounted_rules'],sum(v[1] for v in rules.values()) if not safe else 0,step)
if __name__=='__main__': unittest.main(verbosity=2)
