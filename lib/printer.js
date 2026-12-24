// Freefall printer: turns the AI's JSON event stream (Claude `--output-format stream-json`
// or Codex `exec --json`) into a short, readable live log.
//   <brain> | osascript -l JavaScript printer.js SESSION_FILE
// The session or thread id is written to SESSION_FILE so the next task can continue the
// same conversation. When FREEFALL_CAPTION_FILE is set, the AI's words also go there for the
// on-screen captions (lib/captions.js).
ObjC.import('Foundation');

var UTF8 = $.NSUTF8StringEncoding;
var OUT = $.NSFileHandle.fileHandleWithStandardOutput;
var C = { off: '\x1b[0m', dim: '\x1b[2m', bold: '\x1b[1m', red: '\x1b[31m', green: '\x1b[32m', yellow: '\x1b[33m', cyan: '\x1b[36m' };

var STOP_FILE = ''; // once the user stops a task, stay quiet: the launcher reports it
var CAPTION_FILE = '';
function stoppedByUser() { return !!STOP_FILE && $.NSFileManager.defaultManager.fileExistsAtPath($(STOP_FILE)); }
function say(s) {
  if (stoppedByUser()) return;
  OUT.writeData($(s + "\n").dataUsingEncoding(UTF8));
}
// Show text in the on-screen caption: mode "live" stays up, "end" fades after a few seconds.
function caption(mode, text) {
  if (!CAPTION_FILE || stoppedByUser()) return;
  text = plain(text);
  if (text) $(mode + '\n' + text).writeToFileAtomicallyEncodingError($(CAPTION_FILE), true, UTF8, null);
}
function plain(s) { // captions are plain sentences: drop Markdown marks and list bullets
  return short(String(s || '').replace(/\*\*|__|`/g, '').replace(/^\s*(#+|[-*\u2022]|\d+\.)\s+/gm, ''), 240);
}
function short(s, n) {
  s = String(s === undefined || s === null ? '' : s).replace(/\s+/g, ' ').trim();
  return s.length > n ? s.slice(0, n - 1) + '\u2026' : s;
}
function at(x, y) { return '(' + Math.round(Number(x)) + ', ' + Math.round(Number(y)) + ')'; }
function seconds(t0) { return ((Date.now() - t0) / 1000).toFixed(0) + 's'; }

function describe(name, a) {
  name = String(name || '').replace(/^mcp__mac__/, '');
  if (typeof a === 'string') { try { a = JSON.parse(a); } catch (e) { a = {}; } }
  a = a || {};
  switch (name) {
    case 'screenshot': return '\u{1F440} look at the screen';
    case 'zoom': return '\u{1F50D} zoom into ' + at(a.x, a.y);
    case 'click': {
      var n = Number(a.clicks) || 1, kind = (n === 2 ? 'double-' : n === 3 ? 'triple-' : '') + (a.button && a.button !== 'left' ? a.button + '-' : '') + 'click';
      return '\u{1F5B1}  ' + kind + ' ' + at(a.x, a.y) + (a.modifiers && a.modifiers.length ? ' with ' + a.modifiers.join('+') : '');
    }
    case 'move_mouse': return '\u{1F5B1}  move to ' + at(a.x, a.y);
    case 'drag': return '\u{1F5B1}  drag ' + at(a.from_x, a.from_y) + ' \u2192 ' + at(a.to_x, a.to_y);
    case 'scroll': return '\u{1F5B1}  scroll ' + (a.direction || '') + (a.amount ? ' \u00d7' + a.amount : '');
    case 'type_text': return '\u2328\uFE0F  type "' + short(a.text, 60) + '"' + (a.press_return ? ' \u21b5' : '');
    case 'press_key': return '\u2328\uFE0F  press ' + a.keys + (a.repeat > 1 ? ' \u00d7' + a.repeat : '');
    case 'open_app': return '\u{1F680} open ' + a.name;
    case 'open_url': return '\u{1F310} open ' + short(a.url, 80);
    case 'wait': return '\u23F3 wait ' + a.seconds + 's';
    case 'ask_user': return C.yellow + '\u2753 asking you: ' + short(a.question, 120) + C.off + C.dim + '  (answer in the dialog)' + C.off;
    default: return '\u2699\uFE0F  ' + name + ' ' + short(JSON.stringify(a), 80);
  }
}

function resultText(content) {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) return content.filter(function (c) { return c && c.type === 'text'; }).map(function (c) { return c.text; }).join(' ');
  if (content && Array.isArray(content.content)) return resultText(content.content);
  return '';
}

function eachLine(fn) {
  var input = $.NSFileHandle.fileHandleWithStandardInput;
  var NL = $('\n').dataUsingEncoding(UTF8), buf = $.NSMutableData.data;
  for (;;) {
    var chunk = input.availableData;
    if (Number(chunk.length) === 0) break;
    buf.appendData(chunk);
    for (;;) {
      var len = Number(buf.length);
      var loc = Number(buf.rangeOfDataOptionsRange(NL, 0, { location: 0, length: len }).location);
      if (!(loc < len)) break;
      var s = $.NSString.alloc.initWithDataEncoding(buf.subdataWithRange({ location: 0, length: loc }), UTF8);
      buf.replaceBytesInRangeWithBytesLength({ location: 0, length: loc + 1 }, null, 0);
      if (!s.isNil() && s.js.trim()) fn(s.js);
    }
  }
}

function run(argv) {
  var sessionFile = argv[0] || '', t0 = Date.now(), actions = 0, done = false, lastNote = '';
  STOP_FILE = argv[1] && argv[1] !== '--plain' ? argv[1] : '';
  CAPTION_FILE = String(ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('FREEFALL_CAPTION_FILE')) || '');
  if (argv.indexOf('--plain') >= 0) Object.keys(C).forEach(function (k) { C[k] = ''; });
  function saveSession(id) {
    if (sessionFile && id) $(String(id)).writeToFileAtomicallyEncodingError($(sessionFile), true, UTF8, null);
  }
  function action(name, input) { actions++; say('  ' + describe(name, input)); }
  function note(text) {
    text = String(text || '').trim();
    if (!text) return;
    say(C.cyan + '\u{1F4AC} ' + C.off + text);
    lastNote = text;
    caption('live', text);
  }
  function finished() { caption('end', '\u2705 ' + (lastNote || 'Done')); }
  function failed(text) { caption('end', '\u2716 ' + short(text, 160)); }
  function warn(text) {
    if (/EMERGENCY STOP/.test(text)) return; // the launcher announces stops itself
    say('  ' + C.yellow + '\u26A0\uFE0F  ' + short(text, 200) + C.off);
  }

  eachLine(function (line) {
    var ev;
    try { ev = JSON.parse(line); } catch (e) { say(C.dim + short(line, 200) + C.off); return; }

    // ---- Claude (claude -p --output-format stream-json --verbose)
    if (ev.type === 'system' && ev.subtype === 'init') {
      saveSession(ev.session_id);
      var mac = (ev.mcp_servers || []).filter(function (s) { return s.name === 'mac'; })[0];
      if (!mac || mac.status !== 'connected') {
        say(C.red + '\u2716 The Mac tools did not start (' + (mac ? mac.status : 'missing') + ').' + C.off);
      }
      say(C.dim + '\u{1F9E0} Claude' + (ev.model ? ' \u00b7 ' + ev.model : '') + C.off);
      return;
    }
    if (ev.type === 'assistant' && ev.message && Array.isArray(ev.message.content)) {
      ev.message.content.forEach(function (b) {
        if (b.type === 'text') note(b.text);
        else if (b.type === 'tool_use') action(b.name, b.input);
      });
      return;
    }
    if (ev.type === 'user' && ev.message && Array.isArray(ev.message.content)) {
      ev.message.content.forEach(function (b) { if (b.type === 'tool_result' && b.is_error) warn(resultText(b.content)); });
      return;
    }
    if (ev.type === 'result') {
      done = true;
      if (ev.is_error) {
        say(C.red + '\u2716 ' + short(ev.result || ev.subtype || 'failed', 300) + C.off);
        failed(ev.result || ev.subtype || 'Something went wrong');
      } else {
        say(C.green + '\u2705 Done' + C.off + C.dim + ' in ' + seconds(t0) + ' \u00b7 ' + actions + ' tool calls' + C.off);
        finished();
      }
      return;
    }

    // ---- ChatGPT (codex exec --json)
    if (ev.type === 'thread.started') {
      saveSession(ev.thread_id);
      say(C.dim + '\u{1F9E0} ChatGPT' + C.off);
      return;
    }
    if ((ev.type === 'item.started' || ev.type === 'item.completed' || ev.type === 'item.updated') && ev.item) {
      var it = ev.item;
      if (it.type === 'mcp_tool_call') {
        if (ev.type === 'item.started') action(it.tool, it.arguments);
        else if (ev.type === 'item.completed') {
          if (it.error) warn(it.error.message || JSON.stringify(it.error));
          else if (it.status === 'failed' || (it.result && it.result.isError)) warn(resultText(it.result) || 'tool failed');
        }
      } else if (it.type === 'agent_message' && ev.type === 'item.completed') {
        note(it.text);
      } else if (it.type === 'reasoning' && ev.type === 'item.completed' && it.text) {
        say(C.dim + '  \u2026 ' + short(it.text.replace(/\*\*/g, ''), 110) + C.off);
      } else if (it.type === 'command_execution' && ev.type === 'item.started') {
        say(C.dim + '  $ ' + short(it.command, 110) + C.off);
      } else if (it.type === 'error' && it.message) {
        warn(it.message);
      }
      return;
    }
    if (ev.type === 'turn.completed') {
      done = true;
      say(C.green + '\u2705 Done' + C.off + C.dim + ' in ' + seconds(t0) + ' \u00b7 ' + actions + ' tool calls' + C.off);
      finished();
      return;
    }
    if (ev.type === 'turn.failed') {
      done = true;
      say(C.red + '\u2716 ' + short((ev.error && ev.error.message) || 'failed', 300) + C.off);
      failed((ev.error && ev.error.message) || 'Something went wrong');
      return;
    }
    if (ev.type === 'error') {
      say(C.red + '\u2716 ' + short(ev.message || JSON.stringify(ev), 300) + C.off);
      failed(ev.message || 'Something went wrong');
      return;
    }
  });
}
