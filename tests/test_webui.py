#!/usr/bin/env python3
"""Real Chromium + local module files, simulated KernelSU callback transport.
No Android/root execution; validates rendered UI, command quoting and async state.
"""
import contextlib,http.server,json,pathlib,shlex,threading,unittest
from playwright.sync_api import sync_playwright
ROOT=pathlib.Path(__file__).resolve().parents[1]
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self,*args,**kw):super().__init__(*args,directory=str(ROOT/'FolderHide/webroot'),**kw)
    def log_message(self,*args):pass
class WebUITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server=http.server.ThreadingHTTPServer(('127.0.0.1',0),QuietHandler)
        threading.Thread(target=cls.server.serve_forever,daemon=True).start()
        cls.pw=sync_playwright().start();cls.browser=cls.pw.chromium.launch(headless=True,args=['--no-sandbox'])
    @classmethod
    def tearDownClass(cls):cls.browser.close();cls.pw.stop();cls.server.shutdown()
    def setUp(self):
        self.page=self.browser.new_page(viewport={'width':412,'height':915});self.rules=[];self.calls=[];self.safe=False;self.badstatus=False
        self.page.expose_function('mockExec',self.backend)
        self.page.add_init_script('''window.ksu={exec:(cmd,opts,cb)=>{
          const action=cmd.includes("'add'")?'add':'';
          setTimeout(()=>window.mockExec(cmd).then(r=>window[cb]?.(r.errno,r.stdout,'')),action?(window.delayAdd||0):0);
        }};''')
    def tearDown(self):self.page.close()
    def backend(self,cmd):
        parts=shlex.split(cmd);self.assertEqual(parts[:2],['sh','/data/adb/modules/folderhide/action.sh']);a=parts[2];args=parts[3:];self.calls.append((a,args))
        data=None;message='';error=None
        if a=='status':data={'enabled_rules':len(self.rules),'mounted_rules':len(self.rules),'total_rules':len(self.rules),'selinux':'Enforcing','service_running':True,'safe_mode':self.safe,'version':'1.1.0','android':'17','namespace_report':{'observed':2,'verified':1,'failed':1,'pending':0}}
        elif a=='list':data=self.rules
        elif a=='add':
            data={'id':str(len(self.rules)+1),'path':args[0],'type':'directory','mode':args[1],'enabled':1,'mounted':True,'temporary_until':args[3]}
            self.rules.append(data)
            if 'saved-but-failed' in args[0]:error={'code':'APPLY_FAILED','message':'Configuration was saved, but a mount/unmount failed.'}
        elif a in ('enable','disable'):
            for r in self.rules:
                if r['id']==args[0]:r['enabled']=int(a=='enable');r['mounted']=a=='enable'
        elif a=='delete':self.rules[:]=[r for r in self.rules if r['id']!=args[0]]
        elif a=='safe-on':self.safe=True
        elif a=='safe-off':self.safe=False
        elif a=='logs':data='log 中文\nmount failed <tag>'
        elif a=='export':return {'errno':0,'stdout':'#folderhide-v1|id|path|type|enabled|mode|packages|created_at|updated_at|temporary_until\n'}
        elif a in ('import','reload'):pass
        else:raise AssertionError(a)
        if a=='status' and self.badstatus:error={'code':'STORAGE_FAILED','message':'database corrupt'}
        return {'errno':1 if error else 0,'stdout':json.dumps({'success':not bool(error),'data':data,'message':message,'error':error})}
    def open(self):self.page.goto(f'http://127.0.0.1:{self.server.server_port}');self.page.get_by_role('heading',name='概览',exact=True).wait_for()
    def nav(self,name):self.page.locator(f'nav button[data-page="{name}"]').click()
    def add(self,path):
        self.page.locator('[name=path]').fill(path);self.page.locator('#add button').click();self.page.locator('.path').filter(has_text=path).wait_for()
    def test_dashboard_and_scope(self):
        self.open();self.assertIn('1 / 1 / 0',self.page.inner_text('#app'));self.assertIn('不是应用启动前',self.page.inner_text('#app'))
        self.page.screenshot(path=str(ROOT/'test-results/webui-dashboard.png'),full_page=True)
    def test_real_dom_quoting_xss_and_lifecycle(self):
        self.open();self.nav('rules')
        names=['中文',"a'b",'a"b','$HOME `id` ; &','<img src=x onerror=window.pwned=1>','emoji-☁','[abc]*?','a space']
        for n in range(32):
            path=f'/storage/emulated/0/test-{n}-{names[n%len(names)]}'
            self.add(path);self.assertEqual(self.calls[-3][0] if False else [c for c in self.calls if c[0]=='add'][-1][1][0],path)
            self.assertIsNone(self.page.evaluate('window.pwned'))
            self.page.locator('.toggle').uncheck();self.page.locator('.toggle:not(:checked)').wait_for()
            self.page.locator('.toggle').check();self.page.locator('.toggle:checked').wait_for()
            self.page.locator('.delete').click();self.page.wait_for_function("!document.querySelector('.path')")
    def test_temporary_rule(self):
        self.open();self.nav('rules');self.page.locator('[name=mode]').select_option('temporary');self.page.locator('[name=until]').fill('2030-01-02T10:30')
        self.add('/storage/emulated/0/temp');a=[c for c in self.calls if c[0]=='add'][-1][1];self.assertEqual(a[1],'temporary');self.assertTrue(a[3].isdigit())
    def test_settings_export_import_logs_and_safe_mode(self):
        self.open();self.nav('settings');self.page.locator('#export').click();self.page.wait_for_function("document.querySelector('#output').value.startsWith('#folderhide-v1')")
        self.page.locator('#logs').click();self.page.wait_for_function("document.querySelector('#output').value.startsWith('log 中文')")
        self.page.locator('#import-path').fill('/storage/emulated/0/a\'b.db');self.page.locator('#import').click();self.page.wait_for_function("!document.querySelector('#import').disabled")
        self.assertIn(('import',["/storage/emulated/0/a'b.db"]),self.calls)
        self.page.locator('#safe').click();self.page.get_by_text('安全模式：已开启',exact=True).wait_for();self.assertTrue(self.safe)
    def test_companion_export_is_read_only_and_explicit(self):
        self.rules=[{'id':'1','path':'/storage/emulated/0/Download/private','type':'directory','enabled':1,'mounted':True,'mode':'global'}, {'id':'2','path':'/storage/emulated/0/Download/off','type':'file','enabled':0,'mounted':False,'mode':'global'}]
        self.open();self.nav('settings');before=len(self.calls)
        self.page.locator('#target-package').fill('com.fixture.selected');self.page.locator('#app-export').click()
        self.page.wait_for_function("document.querySelector('#output').value.includes('com.fixture.selected')")
        obj=json.loads(self.page.locator('#output').input_value());self.assertEqual(obj,{'version':1,'rules':[{'package':'com.fixture.selected','path':'/storage/emulated/0/Download/private','directory':True}]})
        # The settings page may still finish its read-only status request.
        observed=self.calls[before:];self.assertEqual(observed.count(('list',[])),1)
        self.assertTrue(all(a in ('status','list') and not args for a,args in observed),observed)
        self.assertTrue(self.rules[0]['mounted'])
        self.page.locator('#target-package').fill('com.app; id');self.page.locator('#app-export').click();self.page.get_by_text('请输入目标应用的有效包名',exact=True).wait_for()
    def test_saved_failure_refreshes_without_duplicate(self):
        self.open();self.nav('rules');self.add('/storage/emulated/0/saved-but-failed');self.page.get_by_text('Configuration was saved, but a mount/unmount failed.',exact=True).wait_for();self.assertEqual(sum(a=='add' for a,b in self.calls),1)
    def test_late_mutation_does_not_override_navigation(self):
        self.open();self.nav('rules');self.page.evaluate('window.delayAdd=350');self.page.locator('[name=path]').fill('/storage/emulated/0/late');self.page.locator('#add button').click();self.nav('settings');self.page.get_by_role('heading',name='设置与恢复').wait_for();self.page.wait_for_timeout(600);self.assertEqual(self.page.locator('h1').inner_text(),'设置与恢复')
    def test_recovery_when_status_fails(self):
        self.badstatus=True;self.open_error();self.nav('settings')
        self.page.get_by_text('安全模式：状态不可读取',exact=True).wait_for()
        self.page.locator('#safe').click();self.page.wait_for_function("!document.querySelector('#safe').disabled")
        self.assertTrue(self.safe);self.assertIn(('safe-on',[]),self.calls)
    def open_error(self):
        self.page.goto(f'http://127.0.0.1:{self.server.server_port}');self.page.get_by_text('database corrupt',exact=True).wait_for()
    def test_missing_bridge_no_fake_success(self):
        self.page.add_init_script('delete window.ksu;');self.page.goto(f'http://127.0.0.1:{self.server.server_port}');self.page.get_by_text('请从 KernelSU 模块管理器打开 WebUI。普通浏览器和 Magisk 本身不提供此执行接口。',exact=True).wait_for();self.assertEqual(self.calls,[])
if __name__=='__main__':unittest.main(verbosity=2)
