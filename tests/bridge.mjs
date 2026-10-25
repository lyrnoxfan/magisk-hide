import assert from 'node:assert/strict';
import fs from 'node:fs';
import { spawnSync } from 'node:child_process';
const source = fs.readFileSync(new URL('../FolderHide/webroot/js/bridge.js', import.meta.url), 'utf8');
globalThis.window = {};
const { exec, run, shellQuote } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
let checks = 0;
const check = (condition, message) => { assert(condition, message); checks++; };
await assert.rejects(exec('x'), /KernelSU/); checks++;
const callbacks = [];
window.ksu = { exec(command, options, callback) { callbacks.push({ command, options, callback }); } };
const a = run('list'), b = run('status');
check(callbacks.length === 2, 'commands queued asynchronously');
window[callbacks[1].callback](0, '{"success":true,"data":{"mounted_rules":0}}', '');
window[callbacks[0].callback](0, '{"success":true,"data":[]}', '');
assert.deepEqual(await a, []); assert.deepEqual(await b, { mounted_rules: 0 }); checks += 2;
check(!window[callbacks[0].callback], 'callback removed');
for (const [errno, out, err, pattern] of [[1, '{"success":false,"error":{"message":"saved, apply failed"}}', '', /saved/], [1, '{"success":true,"data":null}', 'denied', /denied/], [0, 'garbage', 'bad response', /bad response/]]) {
  const p = run('reload'); const c = callbacks.at(-1); window[c.callback](errno, out, err); await assert.rejects(p, pattern); checks++;
}
const exported = run('export');window[callbacks.at(-1).callback](0, '#folderhide-v1\n', '');check(await exported === '#folderhide-v1\n', 'export raw bytes');
await assert.rejects(run('list; touch /tmp/PWN'), /不支持/);checks++;
window.ksu.exec = () => { throw new Error('native failure'); };await assert.rejects(exec('x'), /native failure/);checks++;
// Do not retry an unknown native outcome. Timeout says inspect state first.
const realTimeout = globalThis.setTimeout, realClear = globalThis.clearTimeout;let timeout;
globalThis.setTimeout = callback => { timeout = callback; return 1; };globalThis.clearTimeout = () => {};
window.ksu.exec = () => {}; const pending = exec('x');timeout();await assert.rejects(pending, /可能仍已生效/);checks++;
globalThis.setTimeout = realTimeout;globalThis.clearTimeout = realClear;
let seed=20261025;
const random=()=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed;};
const alphabet = "a Z中文'\";$`|&()\\\n\t*?";
for(let i=0;i<256;i++) {
  const value=Array.from({length:random()%40},()=>alphabet[random()%alphabet.length]).join('');
  const result=spawnSync('sh',['-c',`printf '%s' ${shellQuote(value)}`],{encoding:'utf8'});
  check(result.status===0 && result.stdout===value,`shell quotation roundtrip ${i}`);
}
console.log(`PASS: ${checks} bridge assertions including 256 deterministic shell-quoting cases`);
