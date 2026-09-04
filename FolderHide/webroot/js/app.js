import { exec } from 'kernelsu';

// KernelSU executes this file inside the module WebUI, not a normal browser.
// Keep all privileged work in action.sh; this UI only supplies validated arguments.
const MODDIR = '/data/adb/modules/folderhide';
const app = document.querySelector('#app');

function shellQuote(value) {
  return `'${String(value).replace(/'/g, "'\\\"'\\\"'")}'`;
}

function run(action, ...args) {
  const result = exec(`sh ${shellQuote(`${MODDIR}/action.sh`)} ${action} ${args.map(shellQuote).join(' ')}`);
  if (result.errno !== 0) throw new Error(result.stderr || `命令执行失败（${result.errno}）`);
  try {
    const response = JSON.parse(result.stdout);
    if (!response.success) throw new Error(response.error?.message || '模块操作失败');
    return response.data;
  } catch (error) {
    if (error instanceof SyntaxError) throw new Error(result.stdout || result.stderr || '模块返回了无效数据');
    throw error;
  }
}

function esc(value) {
  return String(value).replace(/[&<>"']/g, char => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[char]);
}

function showError(title, error) {
  app.innerHTML = `<h1>${title}</h1><article class="card warning">${esc(error.message)}</article>`;
}

function dashboard() {
  try {
    const data = run('status');
    app.innerHTML = `<h1>概览</h1><section class="grid">${[
      ['启用规则', data.enabled_rules], ['已挂载', data.mounted_rules],
      ['总规则', data.total_rules], ['SELinux', data.selinux],
    ].map(([label, value]) => `<article class="card"><small>${label}</small><h2>${esc(value)}</h2></article>`).join('')}</section>`;
  } catch (error) { showError('FolderHide', error); }
}

function rules() {
  try {
    const data = run('list');
    app.innerHTML = '<h1>规则</h1><form class="card add" id="add"><input name="path" placeholder="/storage/emulated/0/Download/example" required><select name="mode"><option value="global">全局隐藏</option><option value="app_specific">指定应用（需 Zygisk 伴侣）</option><option value="temporary">临时隐藏</option></select><button>添加规则</button></form><section id="list"></section>';
    const list = document.querySelector('#list');
    data.forEach(rule => {
      const node = document.querySelector('#rule').content.cloneNode(true);
      node.querySelector('.path').textContent = rule.path;
      node.querySelector('.meta').textContent = `${rule.type} · ${rule.mode}`;
      const toggle = node.querySelector('.toggle');
      toggle.checked = rule.enabled;
      toggle.onchange = () => { try { run(toggle.checked ? 'enable' : 'disable', rule.id); rules(); } catch (error) { showError('规则', error); } };
      node.querySelector('.delete').onclick = () => { try { run('delete', rule.id); rules(); } catch (error) { showError('规则', error); } };
      list.append(node);
    });
    document.querySelector('#add').onsubmit = event => {
      event.preventDefault();
      const form = new FormData(event.currentTarget);
      try { run('add', form.get('path'), form.get('mode')); rules(); } catch (error) { showError('规则', error); }
    };
  } catch (error) { showError('规则', error); }
}

function settings() {
  app.innerHTML = '<h1>设置</h1><article class="card"><strong>安全模式</strong><p class="meta">创建 <code>/data/adb/folderhide/disable</code> 后重启，可跳过全部规则。</p><strong>主题</strong><p class="meta">界面遵循系统深浅色模式。</p></article>';
}

document.querySelectorAll('[data-page]').forEach(button => {
  button.onclick = () => ({ dashboard, rules, settings })[button.dataset.page]();
});
dashboard();
