// The window that you type into, with a stand-in for Claude's program (this same file, started with --claude). The tools are the real ones in dry-run mode: they
// only write down what they would do. Nothing of your plan is used.   node windows/test/launcher-test.js
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), { spawn } = require('child_process');

if (process.argv.includes('--print')) { // ---- the stand-in: a task is a list of calls, such as [["open_app",{"name":"Notepad"}]], or plain words
  const arg = n => process.argv[process.argv.indexOf(n) + 1], cfg = JSON.parse(fs.readFileSync(arg('--mcp-config'), 'utf8')).mcpServers.mac, D = process.env.TEST_DIR, out = o => process.stdout.write(JSON.stringify(o) + '\n');
  fs.appendFileSync(D + '/started', JSON.stringify({ resume: process.argv.includes('--resume') ? arg('--resume') : '', model: arg('--model'), effort: arg('--effort'), key: !!process.env.ANTHROPIC_API_KEY, prompt: fs.readFileSync(arg('--system-prompt-file'), 'utf8').length }) + '\n');
  const server = spawn(cfg.command, cfg.args, { env: Object.assign({}, process.env, cfg.env), stdio: ['pipe', 'pipe', 'inherit'] }); let id = 0, wait = {}, buf = '', input = '', chain = Promise.resolve();
  server.stdout.on('data', d => { buf += d; for (let i; (i = buf.indexOf('\n')) >= 0;) { const m = JSON.parse(buf.slice(0, i)); buf = buf.slice(i + 1); if (wait[m.id]) wait[m.id](m.result); } }); const rpc = (method, params) => new Promise(r => { wait[++id] = r; server.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n'); });
  async function task(text, pics) {
    fs.appendFileSync(D + '/tasks', JSON.stringify({ text, pics }) + '\n'); out({ type: 'system', subtype: 'init', session_id: 'session-1', mcp_servers: [{ name: 'mac', status: 'connected' }] }); let calls = null; try { calls = JSON.parse(text.slice(text.indexOf('['))); } catch (e) {} let said = 'I heard: ' + text;
    if (/not signed in/.test(text)) { out({ type: 'result', is_error: true, result: 'Invalid API key \u00b7 Please run /login' }); return; } if (/long talk/.test(text)) out({ type: 'assistant', message: { usage: { input_tokens: 90000 }, content: [] } }); if (/take your time/.test(text)) await new Promise(r => setTimeout(r, 6000));
    for (const [name, args] of calls || []) {
      const t = 't' + Math.random(); out({ type: 'stream_event', event: { type: 'message_start' } }); out({ type: 'stream_event', event: { type: 'content_block_start', content_block: { type: 'tool_use', id: t, name: 'mcp__mac__' + name } } }); out({ type: 'assistant', message: { content: [{ type: 'tool_use', id: t, name: 'mcp__mac__' + name, input: args }] } });
      const r = await rpc('tools/call', { name, arguments: args }); said = r.content[0].text; out({ type: 'user', message: { role: 'user', content: [{ type: 'tool_result', tool_use_id: t, is_error: !!r.isError, content: r.content }] } });
    }
    out({ type: 'assistant', message: { content: [{ type: 'text', text: said }] } }); out({ type: 'result', is_error: false, result: said });
  }
  rpc('initialize', {}).then(() => rpc('tools/list', {})).then(r => fs.writeFileSync(D + '/tools', r.tools.map(t => t.name).join(' ')));
  process.stdin.on('data', d => { input += d; for (let i; (i = input.indexOf('\n')) >= 0;) { const m = JSON.parse(input.slice(0, i)).message.content; input = input.slice(i + 1); const text = typeof m === 'string' ? m : m[0].text; if (/^\(I say this while/.test(text)) fs.appendFileSync(D + '/meanwhile', text + '\n'); else chain = chain.then(() => task(text, typeof m === 'string' ? 0 : m.length - 1)); } }); process.stdin.on('end', () => { server.stdin.end(); setTimeout(() => process.exit(0), 200); });
} else (async () => {
  let ok = 0, bad = 0; const check = (name, good, what) => { if (good) { ok++; console.log('ok    ' + name); } else { bad++; console.log('FAIL  ' + name + (what === undefined ? '' : '\n        ' + String(what).replace(/\n/g, ' / ').slice(-500))); } }, sleep = ms => new Promise(r => setTimeout(r, ms));
  const D = fs.mkdtempSync(path.join(os.tmpdir(), 'offhand-launcher-')), read = f => { try { return fs.readFileSync(path.join(D, f), 'utf8'); } catch (e) { return ''; } };
  if (process.env.OFFHAND_STATE) { fs.mkdirSync(D + '/state'); try { fs.cpSync(process.env.OFFHAND_STATE + '/programs', D + '/state/programs', { recursive: true }); } catch (e) {} }
  const env = Object.assign({}, process.env, { OFFHAND_CLAUDE_JS: __filename, OFFHAND_STATE: D + '/state', OFFHAND_DRY_RUN: '1', TEST_DIR: D, ANTHROPIC_API_KEY: 'must-not-arrive' });
  const start = (...a) => { const c = spawn(process.execPath, [path.join(__dirname, '../offhand.js'), ...a], { env }); c.out = ''; c.stdout.on('data', d => { c.out += d; }); c.stderr.on('data', d => { c.out += d; }); c.done = new Promise(r => c.on('exit', code => { c.code = code; r(code); })); c.type = s => c.stdin.write(s + '\n'); c.until = async (re, ms) => { for (let i = 0; i < (ms || 15000) / 50; i++) { if (re.test(c.out)) return true; await sleep(50); } return false; }; return c; };
  const runs = () => fs.readdirSync(D + '/state').filter(n => /^run-/.test(n));

  let c = start('[["open_app",{"name":"Notepad"}],["press_key",{"keys":"ctrl+n"}]]'); c.stdin.end(); await c.done; check('one task from the command line', c.code === 0 && /open Notepad/.test(c.out) && /press ctrl\+n/.test(c.out) && /Done/.test(c.out), c.out);
  const s0 = JSON.parse(read('started').split('\n')[0]); check('Claude gets the instructions, and runs on your plan: no API key', s0.prompt > 5000 && !s0.key && s0.model === 'claude-sonnet-5-6' && s0.effort === 'low', read('started')); check('and the tools', ['click', 'type_text', 'do_plan', 'open_app', 'ask_user'].every(n => read('tools').split(' ').includes(n)), read('tools')); check('it leaves nothing behind', !runs().length, runs().join());

  c = start(); check('it starts, and waits for you', await c.until(/Tell me what to do/), c.out); c.type('hello there'); check('it answers', await c.until(/I heard: hello there[\s\S]*Done/), c.out);
  c.type('and again'); await c.until(/I heard: and again/); check('the next task goes on in the same conversation', /"resume":"session-1"/.test(read('started')), read('started'));
  c.type('[["ask_user",{"question":"Can I send it to Kim?"}]]'); check('a question appears here', await c.until(/\u2753 Can I send it to Kim\?/), c.out); c.type('yes'); check('and your answer goes to it', await c.until(/said: Yes|answered: Yes|Yes/), c.out); await sleep(300);
  c.out = ''; c.type('take your time'); await sleep(900); c.type('and do it on the left'); await c.until(/Done/); check('what you say meanwhile gets there', /and do it on the left/.test(read('meanwhile')), read('meanwhile'));
  c.out = ''; c.type('take your time'); await sleep(900); let t = Date.now(); c.type('stop'); check('"stop" ends it at once', await c.until(/Stopped/, 2000) && Date.now() - t < 1500, c.out); c.out = ''; c.type('something else'); await c.until(/Done/); check('and then it goes on with the next one', /The stop is over/.test(read('tasks')), read('tasks').slice(-300));
  const press = () => require('child_process').spawnSync(require('../compile.js').key(D + '/state'), [D + '/state', '--press'], { encoding: 'utf8', env: Object.assign({}, env, { OFFHAND_KEY_START: D + '/none.cmd' }) }).stdout.trim();   // what Alt + the Copilot key does, without the key
  c.out = ''; c.type('take your time'); await sleep(900); let k = press(); check('Alt + the Copilot key stops it while it works', k === 'stopped' && await c.until(/Stopped: you pressed Alt and the Copilot key/, 2000), k + c.out); await sleep(300); k = press(); check('and stops nothing when it doesn\'t', k !== 'stopped', k);
  c.out = ''; c.type('hello again'); check('after that, the next task runs', await c.until(/Done/), c.out);
  c.out = ''; c.type('not signed in'); check('if Claude isn\'t signed in, it says what to do', await c.until(/claude auth login/), c.out);
  c.out = ''; c.type('long talk'); await c.until(/Done/); c.out = ''; c.type('after that'); await c.until(/Done/); check('a long conversation starts afresh, with the words', /starts afresh/.test(read('tasks').split('\n').slice(-2)[0]) && /I said: long talk/.test(read('tasks')), read('tasks').slice(-400));
  c.type('/new'); check('/new', await c.until(/A new conversation/), c.out); c.type('/quit'); await c.done; await sleep(400); check('/quit ends it, and nothing stays', c.code === 0 && !runs().length, c.code + runs().join());
  await sleep(500); try { fs.rmSync(D, { recursive: true, force: true }); } catch (e) {}
  console.log((bad ? 'FAIL: ' : 'PASS: ') + ok + ' checks' + (bad ? ', ' + bad + ' failed' : '')); process.exit(bad ? 1 : 0);
})();
