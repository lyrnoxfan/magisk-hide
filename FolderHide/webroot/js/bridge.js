// Self-contained adapter for KernelSU's documented callback bridge. No bare npm
// imports or CDN dependencies: module WebViews do not resolve package specifiers.
let sequence = 0;
export function exec(command) {
  return new Promise((resolve, reject) => {
    if (!window.ksu || typeof window.ksu.exec !== 'function') {
      reject(new Error('请从 KernelSU 模块管理器打开 WebUI。普通浏览器和 Magisk 本身不提供此执行接口。'));
      return;
    }
    const callback = `__folderhide_${Date.now()}_${sequence++}`;
    const timer = setTimeout(() => {
      delete window[callback];
      reject(new Error('未收到执行结果；操作可能仍已生效，请刷新状态，勿重复添加。'));
    }, 30000);
    window[callback] = (errno, stdout, stderr) => {
      clearTimeout(timer);
      delete window[callback];
      resolve({ errno: Number(errno), stdout: String(stdout ?? ''), stderr: String(stderr ?? '') });
    };
    try { window.ksu.exec(command, '{}', callback); }
    catch (error) { clearTimeout(timer); delete window[callback]; reject(error); }
  });
}
export function shellQuote(value) {
  return `'${String(value).replace(/'/g, "'\"'\"'")}'`;
}
export async function run(action, ...args) {
  const allowed = ['status', 'list', 'add', 'update', 'delete', 'enable', 'disable', 'reload', 'logs', 'clear-logs', 'export', 'import', 'safe-on', 'safe-off'];
  if (!allowed.includes(action)) throw new Error('不支持的操作');
  const result = await exec(`sh ${shellQuote('/data/adb/modules/folderhide/action.sh')} ${shellQuote(action)} ${args.map(shellQuote).join(' ')}`);
  let response;
  if (action === 'export' && result.errno === 0) return result.stdout;
  try { response = JSON.parse(result.stdout); }
  catch { throw new Error(result.stderr || result.stdout || '模块没有返回有效数据，请检查安装与 root 权限'); }
  if (!response.success || result.errno !== 0) {
    throw new Error(response.error?.message || result.stderr || `执行失败（${result.errno}）`);
  }
  return response.data;
}
