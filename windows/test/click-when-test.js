// The instant click, without a screen: a picture in memory and a pretend mouse (click-when.cs), but the real loop, the real pipe and the real checks before each click.
//   node windows/test/click-when-test.js      about 25 seconds. Nothing is looked at, moved or clicked
'use strict';
const fs = require('fs'), os = require('os'), path = require('path'), { spawn, spawnSync } = require('child_process'), pipe = require('../pipe.js'), { helper } = require('../compile.js'), { load } = require('../server.js');
let ok = 0, bad = 0; const check = (name, good, what) => { if (good) { ok++; console.log('ok    ' + name); } else { bad++; console.log('FAIL  ' + name + (what === undefined ? '' : '\n        ' + String(what).replace(/\n/g, ' / ').slice(0, 400))); } };
const D = fs.mkdtempSync(path.join(os.tmpdir(), 'offhand-click-')).replace(/\\/g, '/'), exe = helper(process.env.OFFHAND_STATE, path.join(__dirname, 'click-when.cs'));
const unit = spawnSync(exe, [], { encoding: 'utf8', windowsHide: true }), count = re => (unit.stdout.match(re) || []).length; process.stdout.write(unit.stdout.replace(/\r/g, '')); ok += count(/^ok /gm); bad += count(/^FAIL/gm); if (unit.status !== 0 && !count(/^FAIL/gm)) check('the checks run', false, unit.stderr || unit.status);

const h = pipe.start(exe), ask = pipe.connect(h.name), GO = { x: 640, y: 400, target: 'start of the reaction test', colour: 'green' }; let n = 0;
function play(game, args) { // each with a server of its own, as each task has one. Returns what the AI hears, what was clicked, and how long it took
  const run = D + '/run-' + (++n); fs.mkdirSync(run); fs.writeFileSync(run + '/asked', 'play the reaction test\n');
  if (game.what === 'stop' || game.what === 'said') game = Object.assign({}, game, { file: run + (game.what === 'stop' ? '/STOP' : '/asked'), what: 'file' });
  const inside = load(ask, { HOME: D, OFFHAND_ELEMENTS: 'windows', OFFHAND_STOP_FILE: run + '/STOP', OFFHAND_LOG: run + '/log', OFFHAND_ASKED_FILE: run + '/asked', OFFHAND_STATE: D, OFFHAND_NO_VOICE: '1' }, 'SETTLE.click = { usual: 0.02, least: 0, most: 0.05 }; CFG.words = false; sentAt = 1;');
  const g = ask(Object.assign({ do: 'game' }, game)), t = Date.now(), r = inside.callTool({ name: 'click_when', arguments: Object.assign({}, GO, args) }), ms = Date.now() - t, d = ask({ do: 'did' });
  return { said: (r.isError ? 'ERROR ' : '') + r.content[0].text + (g.error || ''), did: d.did, times: d.times, ms, log: fs.readFileSync(run + '/log', 'utf8') };
}
const none = r => !r.did.some(d => / green/.test(d));

let r = play({ begin: 'red', green: 700 }); check('it clicks the moment it is green, and in the right place', /^Done: clicked/.test(r.said) && r.did.join() === '960,600 green', r.said + r.did);
r = play({ wait: 400 }, { times: 5, click_first: true }); check('five rounds in one call, each started by a click', /^Done: clicked 5 times/.test(r.said) && r.did.join() === Array(5).fill('960,600 blue,960,600 green').join(), r.said + r.did);
console.log('measured, from green in memory to the click arriving: ' + r.times.join(', ') + ' ms. On the real screen this comes on top: until a look sees it, and until the app says what is there');
check('of its own, it needs less than 40 ms', r.times.length === 5 && Math.max(...r.times) < 40, r.times); check('the log says how long everything took', /INSTANT 5 of 5, from seeing it to the click at most \d+ ms/.test(r.log) && /WATCHED \d+ looks, [\d.]+ ms each, [\d.]+ ms to ask/.test(r.log), r.log);
r = play({ begin: 'red' }, { seconds: 1.5 }); check('if it never happens, nothing is clicked, and the AI hears so', /^Clicked 0 of 1.*within 1\.5 seconds/.test(r.said) && !r.did.length && r.ms < 3500, r.said + r.ms);
r = play({ begin: 'red', green: 600 }, { colour: 'change' }); check('"change" clicks when it changes', /^Done: clicked/.test(r.said) && r.did.length === 1, r.said + r.did);
for (const [what, words, name] of [['stop', /EMERGENCY STOP/, 'the stop file (Esc, Ctrl+C, "stop")'], ['corner', /EMERGENCY STOP \(mouse moved to the top-left corner\)/, 'the mouse in the corner'], ['mouse', /user is using the computer/, 'your mouse'], ['key', /user is using the computer/, 'your keyboard'], ['held', /user is using the computer/, 'a key that you hold down'], ['said', /user has just said something/, 'what you say meanwhile'], ['front', /another app is in front/, 'another app']]) {
  r = play({ begin: 'red', green: 2600, what, after: 1000 }); check(name + ' ends it, and all is over ' + (r.ms - 1000) + ' ms later', words.test(r.said) && none(r) && r.ms - 1000 < 500, r.said + ' ' + r.did + ' ' + r.ms);
}
r = play({ begin: 'red', green: 900, what: 'name', after: 850 }); check('not if it has become "Delete" at that moment', /^Clicked 0 of 1.*hard to undo/.test(r.said) && !r.did.length, r.said + r.did);
r = play({ begin: 'red', green: 900, what: 'pay', after: 850 }); check('nor if it has become "Continue" on a page about money, although the words read ahead don\'t say so yet', /^Clicked 0 of 1.*hard to undo/.test(r.said) && !r.did.length, r.said + r.did);
r = play({ begin: 'red', green: 900, what: 'next', after: 850 }); check('"Continue" anywhere else is clicked', /^Done: clicked/.test(r.said) && r.did.length === 1, r.said + r.did);
r = play({ begin: 'red', green: 900, what: 'other', after: 850 }); check('and a name that says enough isn\'t held up by the words', /^Done: clicked/.test(r.said) && r.did.length === 1, r.said + r.did);
r = play({ begin: 'red', green: 900, what: 'slow', after: 700 }); check('nor if the app takes too long to say what is there', /^Clicked 0 of 1.*isn't certain what is there now/.test(r.said) && !r.did.length, r.said + r.did);
r = play({ begin: 'red', green: 900 }, { target: 'Buy now' }); check('never for buying', /hard to undo/.test(r.said) && !r.did.length, r.said + r.did);
{ // the launcher asks while it is watching, and must not wait for a minute
  const code = 'const p = require(process.argv[1]), a = p.connect(process.argv[2]); p.sleep(500); const t = process.hrtime.bigint(); for (let i = 0; i < 200; i++) a({ do: "state" }); require("fs").writeFileSync(process.argv[3], String(Number(process.hrtime.bigint() - t) / 2e8));';
  spawn(process.execPath, ['-e', code, path.join(__dirname, '..', 'pipe.js'), h.name, D + '/other'], { stdio: 'ignore', windowsHide: true }); r = play({ begin: 'red' }, { seconds: 3 }); let ms = 999; try { ms = Number(fs.readFileSync(D + '/other', 'utf8')); } catch (e) {}
  check('while it is watching, the others get their answers: ' + ms.toFixed(2) + ' ms each', ms < 5 && /within 3 seconds/.test(r.said), ms + r.said);
}
{ // whoever asked has ended
  const code = 'const p = require(process.argv[1]), a = p.connect(process.argv[2]); a({ do: "watch", x: 960, y: 600, colour: "green", ms: 30000, pid: 42, share: false, stop: "", asked: "", size: 0 });';
  ask({ do: 'game', begin: 'red' }); ask({ do: 'move', x: 960, y: 600 }); const c = spawn(process.execPath, ['-e', code, path.join(__dirname, '..', 'pipe.js'), h.name], { stdio: 'ignore', windowsHide: true }); pipe.sleep(700); c.kill(); pipe.sleep(150);
  const { asked: before, ahead: first } = ask({ do: 'did' }); pipe.sleep(300); const { asked: after, ahead: last } = ask({ do: 'did' });   // it asks for the mouse every 20 ms, as long as it is watching
  check('if whoever asked is gone, it doesn\'t go on watching', before > 20 && after === before, before + ' ' + after); check('the words are read ahead only while it is watching', first > 5 && last === first, first + ' ' + last);
}
ask.close(); h.child.kill(); pipe.sleep(200); try { fs.rmSync(D, { recursive: true, force: true }); } catch (e) {}
console.log((bad ? 'FAIL: ' : 'PASS: ') + ok + ' checks' + (bad ? ', ' + bad + ' failed' : '')); process.exit(bad ? 1 : 0);
