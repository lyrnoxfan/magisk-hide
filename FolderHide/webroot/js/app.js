import { run } from './bridge.js';
const app = document.querySelector('#app');
let generation = 0;
const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);
function errorBox(error) { const box = document.querySelector('#error'); if (box) box.textContent = error.message; }
function frame(title, body) { app.innerHTML = `<h1>${title}</h1><p id="error" class="warning" role="alert"></p>${body}`; }
async function mutate(button, operation, page) {
  if (button.disabled) return;
  const token = generation; button.disabled = true;
  try { await operation(); if (token === generation) await show(page); }
  catch (error) { if (token === generation) { await show(page); errorBox(error); } }
}
async function dashboard(token) {
  const data = await run('status'); if (token !== generation) return;
  frame('概览', `<section class="grid">${[
    ['已启用规则', data.enabled_rules], ['系统命名空间已核对挂载', data.mounted_rules],
    ['总规则', data.total_rules], ['SELinux', data.selinux],
    ['上次观察到的应用命名空间', data.namespace_report.observed], ['已核对 / 失败 / 待路径就绪', `${data.namespace_report.verified} / ${data.namespace_report.failed} / ${data.namespace_report.pending}`],
    ['自动重试 / 过期监视', data.service_running ? '运行中' : '未运行'], ['安全模式', data.safe_mode ? '开启' : '关闭'],
  ].map(([label, value]) => `<article class="card"><small>${label}</small><h2>${esc(value)}</h2></article>`).join('')}</section>
  <article class="card warning"><p>本模块用空内容覆盖文件或目录，不删除原始数据，也不会让路径名消失。不隐藏 root，不绕过 Play Integrity。</p><p>系统挂载与应用命名空间分别核对；本地规则每 5 秒核对；应用与 Zygote 命名空间约每 30 秒扫描，新进程可能延后覆盖。临时到期在下一次 5 秒本地轮询触发跨命名空间恢复；停用、删除、安全模式操作立即尝试恢复。锁等待、扫描耗时或卸载失败仍可能延迟完成。不是应用启动前的原子拦截，新进程在扫描前、已打开文件、缓存和其他存储别名仍可能访问原内容；失败或待就绪不代表已覆盖。</p></article>
  <p class="meta">版本 ${esc(data.version)} · Android ${esc(data.android)}</p><button id="refresh">刷新</button><button id="reload">重新应用并启动监视</button>`);
  document.querySelector('#refresh').onclick = () => show('dashboard');
  document.querySelector('#reload').onclick = event => mutate(event.currentTarget, () => run('reload'), 'dashboard');
}
async function rules(token) {
  const data = await run('list'); if (token !== generation) return;
  frame('规则', `<form class="card add" id="add"><label>已存在的文件或目录<input name="path" placeholder="/storage/emulated/0/Download/example" required></label><label>模式<select name="mode"><option value="global">持续覆盖（系统与已观察应用命名空间）</option><option value="temporary">临时覆盖</option></select></label><label id="expiry" hidden>到期时间（本地时间）<input name="until" type="datetime-local"></label><button>添加并应用</button><small class="meta">仅支持用户存储下的子路径和 /data/local/tmp 下的测试路径。分应用隐藏请使用配套 FolderHide LSPosed APK；此处只管理 KSU 全局遮罩。</small></form><section id="list"></section>`);
  const list = document.querySelector('#list');
  for (const rule of data) {
    const node = document.querySelector('#rule').content.cloneNode(true);
    node.querySelector('.path').textContent = rule.path;
    node.querySelector('.meta').textContent = `${rule.type} · ${rule.mode} · ${rule.mounted ? '已核对内核挂载，应用可见性未验证' : '未挂载'}${rule.temporary_until ? ` · 到期 ${new Date(Number(rule.temporary_until) * 1000).toLocaleString()}` : ''}`;
    const toggle = node.querySelector('.toggle'); toggle.checked = Boolean(rule.enabled);
    toggle.onchange = event => mutate(event.currentTarget, () => run(toggle.checked ? 'enable' : 'disable', rule.id), 'rules');
    node.querySelector('.delete').onclick = event => mutate(event.currentTarget, () => run('delete', rule.id), 'rules');
    list.append(node);
  }
  const form = document.querySelector('#add');
  form.elements.mode.onchange = () => {
    const temporary = form.elements.mode.value === 'temporary';
    document.querySelector('#expiry').hidden = !temporary; form.elements.until.required = temporary;
  };
  form.onsubmit = event => {
    event.preventDefault(); const values = new FormData(form);
    const expiry = values.get('mode') === 'temporary' ? String(Math.floor(new Date(values.get('until')).getTime() / 1000)) : '';
    mutate(form.querySelector('button'), () => run('add', values.get('path'), values.get('mode'), '', expiry), 'rules');
  };
}
async function settings(token) {
  let status = { safe_mode: null }, statusError;
  try { status = await run('status'); } catch (error) { statusError = error; }
  if (token !== generation) return;
  frame('设置与恢复', `<article class="card"><strong>安全模式：${status.safe_mode === null ? '状态不可读取' : status.safe_mode ? '已开启' : '未开启'}</strong><p>开启会立即停止应用规则并卸载本模块已确认拥有的挂载。卸载失败会保留记录并明确报错；重启后仍保持安全模式。</p><button id="safe">${status.safe_mode ? '关闭安全模式并应用' : '开启安全模式并恢复原内容'}</button></article>
  <article class="card"><h2>LSPosed 分应用配置</h2><p>安装配套 APK 并在 LSPosed 勾选目标应用。这里可将已启用的 KSU 规则导出为指定应用的 JSON，在 APK 内导入并确认保存。两套配置分开存储；APK 不读取 root 私有目录，也不接管全局挂载。</p><label>目标应用包名<input id="target-package" placeholder="com.example.app"></label><button id="app-export">生成分应用导入 JSON</button><p class="warning">生成配置不会改变现有挂载！要验证分应用差异，必须先在本页面停用相关全局规则，再保存 APK 配置并彻底重启目标应用。此处安全模式只停止 KSU 规则，不会清除 APK 规则。</p></article>
  <article class="card"><h2>备份与日志</h2><button id="export">导出规则文本</button><button id="logs">读取日志</button><textarea id="output" readonly rows="10" aria-label="导出或日志内容"></textarea><p class="meta">可复制导出的文本另存为 .db。导入会替换全部规则并先备份旧数据库；路径必须在当前设备存在。</p><label>设备上的 .db 文件绝对路径<input id="import-path" placeholder="/storage/emulated/0/Download/folderhide.db"></label><button id="import">校验并导入（替换全部规则）</button></article>`);
  if (statusError) errorBox(statusError);
  document.querySelector('#safe').onclick = event => mutate(event.currentTarget, () => run(status.safe_mode ? 'safe-off' : 'safe-on'), 'settings');
  for (const action of ['export', 'logs']) document.querySelector(`#${action}`).onclick = async event => {
    const button = event.currentTarget; button.disabled = true;
    try { const output = await run(action); if (token === generation) document.querySelector('#output').value = output; }
    catch (error) { errorBox(error); } finally { button.disabled = false; }
  };
  document.querySelector('#app-export').onclick = async () => {
    try {
      const pkg = document.querySelector('#target-package').value.trim();
      if (!/^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$/.test(pkg) || pkg === 'io.github.lyrnoxfan.folderhide') throw new Error('请输入目标应用的有效包名');
      const rules = await run('list');
      document.querySelector('#output').value = JSON.stringify({version: 1, rules: rules.filter(r => r.enabled).map(r => ({package: pkg, path: r.path, directory: r.type === 'directory'}))}, null, 2);
    } catch (error) { errorBox(error); }
  };
  document.querySelector('#import').onclick = event => mutate(event.currentTarget, () => run('import', document.querySelector('#import-path').value), 'settings');
}
const pages = { dashboard, rules, settings };
async function show(page) {
  const token = ++generation; frame('FolderHide', '<p>正在读取模块状态…</p>');
  try { await pages[page](token); }
  catch (error) { if (token === generation) { frame('FolderHide', '<button id="retry">重新读取状态</button>'); errorBox(error); document.querySelector('#retry').onclick = () => show(page); } }
}
document.querySelectorAll('[data-page]').forEach(button => { button.onclick = () => show(button.dataset.page); });
show('dashboard');
