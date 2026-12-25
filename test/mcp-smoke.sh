#!/bin/zsh
# Tests the AI's tools (lib/mac-mcp.js) and the emergency-stop watcher (lib/watcher.js). Prints one ok or FAIL
# line per check, and exits with 1 if anything is wrong. Takes a few seconds and needs no permissions.
#   mcp-smoke.sh [MAC_MCP_JS [WATCHER_JS]]     test other versions of the two files, e.g. to see that it notices bugs
#
# Nothing happens on your screen: no click, key press, screenshot or dialog. There are two kinds of parts, and
# three of them run at the same time:
#   - The tool server runs in dry-run mode with a drawn screen, and the test speaks MCP to it like an AI does.
#   - The two files run inside a make-believe Mac (the script further down), with a pointer, keys, displays,
#     dialogs and a clock of its own. That shows every single mouse and key event, and what happens when you
#     stop the AI in the middle of a drag.
emulate -R zsh
setopt null_glob
zmodload zsh/mathfunc zsh/datetime

HERE=${0:A:h}
SERVER=${1:-$HERE/../lib/mac-mcp.js} WATCHER=${2:-$HERE/../lib/watcher.js}
SERVER=${SERVER:A} WATCHER=${WATCHER:A}
SHOT=${FREEFALL_SMOKE_SHOT:-}   # set it to a .jpg path to keep the screenshot that the AI would get
unset -m 'FREEFALL_*'
WORK=$(mktemp -d "${TMPDIR:-/tmp}/freefall test.XXXXXX") || exit 1   # a path with a space, on purpose
WORK=${WORK:A}
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------- the make-believe Mac

cat > "$WORK/mac.js" <<'EOF'
// Runs one of the two files with stand-ins for everything that could touch the real Mac. Whatever has no
// stand-in here is refused. Time is make-believe too, so minutes take no time.
//   osascript -l JavaScript mac.js dry-run|actions|stops|speaking|questions|watcher|killed FILE FOLDER
//   osascript -l JavaScript mac.js pictures FOLDER SCREEN     the pictures that the real server has sent
ObjC.import('Foundation'); ObjC.import('AppKit'); ObjC.import('CoreGraphics');
var CMD = 0x100000, SHIFT = 0x20000, FRONT_APP = 4711, BOX = 4242, RUN = '/make-believe/run';
var STOP = RUN + '/STOP', LISTENING = '/make-believe/listening', CORNER = 'mouse moved to the top-left corner';
var BUTTON = { 1: 'left down', 2: 'left up', 3: 'right down', 4: 'right up', 25: 'middle down', 26: 'middle up' };
var KEYS = { 55: 'Cmd', 56: 'Shift', 58: 'Option', 59: 'Control', 0: 'a', 9: 'v', 24: '=', 36: 'Return', 43: ',', 47: '.', 17: 't', 125: 'Down' };
var built = [];      // every event that any of the files has made
var file, folder;

function print(line) { $.NSFileHandle.fileHandleWithStandardOutput.writeData($(line + '\n').dataUsingEncoding(4)); }
function read(path) { var s = $.NSString.stringWithContentsOfFileEncodingError($(path), 4, null); return s.isNil() ? '' : s.js; }

function makeMac() {
  var mac = {
    now: 0, limit: 5000,              // seconds
    pointer: { x: 700, y: 450 },
    hand: null,                       // how fast the user moves the pointer: {x, y} in points per second
    lag: 0,                           // how long the pointer takes to follow an event
    displays: [[0, 0, 1440, 900]],    // x, y, width, height; the main one first
    keys: 0, aiKeys: 0, esc: false,   // modifier keys that the user holds, and the AI; the Esc key
    alive: {}, files: {}, clipboard: 'the user\'s', mask: 0,
    events: [], pressed: {}, typed: [], ran: [], dialogs: [], log: [], printed: '', plan: []
  };
  mac.files[RUN] = ''; mac.alive[BOX] = true;
  mac.at = function (seconds, what) { mac.plan.push({ t: seconds, what: what }); };
  mac.pass = function (seconds) {
    for (var end = mac.now + seconds; mac.now < end - 1e-9;) {
      var next = mac.plan.reduce(function (t, p) { return Math.min(t, p.t); }, end);   // whatever comes first
      var d = Math.max(1e-6, Math.min(next - mac.now, mac.hand ? 0.004 : Infinity));
      mac.now += d;
      if (mac.now > mac.limit) throw new Error('time is up');
      if (mac.hand) move(mac.hand.x * d, mac.hand.y * d);
      if (mac.plan.length) {
        var due = mac.plan.filter(function (p) { return p.t <= mac.now + 1e-9; });
        mac.plan = mac.plan.filter(function (p) { return p.t > mac.now + 1e-9; });
        due.forEach(function (p) { p.what(); });
      }
    }
  };
  function displayAt(p) {
    for (var i = 0; i < mac.displays.length; i++) {
      var d = mac.displays[i];
      if (p.x >= d[0] && p.y >= d[1] && p.x < d[0] + d[2] && p.y < d[1] + d[3]) return i;
    }
    return -1;
  }
  function move(dx, dy) { // the pointer can't leave the displays
    var p = { x: mac.pointer.x + dx, y: mac.pointer.y + dy }, d = mac.displays[displayAt(mac.pointer)];
    if (displayAt(p) < 0) p = { x: Math.max(d[0], Math.min(d[0] + d[2] - 1, p.x)), y: Math.max(d[1], Math.min(d[1] + d[3] - 1, p.y)) };
    mac.pointer = p;
  }
  function build(ev, code, down) { // like a real one, a new event takes over the modifier keys that are held
    $.CGEventSetFlags(ev, mac.keys | mac.aiKeys);
    built.push({ ev: ev, code: code, down: down, flagsSet: false });
    return ev;
  }
  function find(ev) { return built.filter(function (b) { return b.ev === ev; })[0]; }
  function arrive(ev, pid) {
    var b = find(ev), type = Number($.CGEventGetType(ev)), p = $.CGEventGetLocation(ev), isKey = b.code !== undefined, name;
    var e = { t: mac.now, to: pid, type: isKey ? 'key' : type, x: p.x, y: p.y, code: b.code, down: b.down, flags: Number($.CGEventGetFlags(ev)) & 0x9E0000,
      clicks: Number($.CGEventGetIntegerValueField(ev, 1)), mask: mac.mask, clipboard: mac.clipboard };
    if (isKey) name = (b.down ? '+' : '-') + (KEYS[b.code] || 'key ' + b.code);
    else name = (BUTTON[type] || { 5: 'move', 6: 'drag', 22: 'scroll' }[type] || 'type ' + type) + (type === 22 ? '' : ' ' + Math.round(p.x) + ',' + Math.round(p.y));
    e.name = name;
    mac.events.push(e);
    if (mac.onEvent) mac.onEvent(e);
    var what = isKey ? 'key ' + (KEYS[b.code] || b.code) : (BUTTON[type] || '').split(' ')[0] + ' button';
    if (isKey ? b.down : /down/.test(BUTTON[type])) mac.pressed[what] = true;
    if (isKey ? !b.down : /up/.test(BUTTON[type])) delete mac.pressed[what];
    if (isKey) { if (!pid) mac.aiKeys = e.flags; }
    else if (type !== 22) { if (mac.lag) mac.at(mac.now + mac.lag, function () { mac.pointer = { x: p.x, y: p.y }; }); else mac.pointer = { x: p.x, y: p.y }; }
  }
  mac.story = function () { return mac.events.map(function (e) { return e.name; }).join(' '); };
  mac.after = function (t) { return mac.events.filter(function (e) { return e.t > t + 1e-9; }); };

  var standIns = {
    CGEventCreate: function () { return 'the pointer'; },
    CGEventGetLocation: function () { return { x: mac.pointer.x, y: mac.pointer.y }; },
    CGEventCreateMouseEvent: function (source, type, p, button) { return build($.CGEventCreateMouseEvent($(), type, { x: p.x, y: p.y }, button)); },
    CGEventCreateKeyboardEvent: function (source, code, down) { return build($.CGEventCreateKeyboardEvent($(), code, down), code, down); },
    CGEventCreateScrollWheelEvent2: function (source, unit, wheels, a, b, c) { return build($.CGEventCreateScrollWheelEvent2($(), unit, wheels, a, b, c)); },
    CGEventSetIntegerValueField: function (ev, field, value) { $.CGEventSetIntegerValueField(ev, field, value); },
    CGEventSetFlags: function (ev, flags) { find(ev).flagsSet = true; $.CGEventSetFlags(ev, flags); },
    CGEventPost: function (tap, ev) { arrive(ev, 0); },
    CGEventPostToPid: function (pid, ev) { arrive(ev, pid); },
    CGEventSourceFlagsState: function () { return mac.keys | mac.aiKeys; },
    CGEventSourceKeyState: function (source, code) { return code === 53 && mac.esc; },
    CGGetDisplaysWithPoint: function (p, max, ids, count) { var i = displayAt(p); ids[0] = i; count[0] = i < 0 ? 0 : 1; return 0; },
    CGDisplayBounds: function (i) { var d = mac.displays[i]; return { origin: { x: d[0], y: d[1] }, size: { width: d[2], height: d[3] } }; },
    CGWindowListCopyWindowInfo: function () { throw new Error('no windows here'); },
    kill: function (pid, signal) { if (signal !== 0) throw new Error('that is a real signal'); return mac.alive[pid] ? 0 : -1; },
    sigblock: function (mask) { var before = mac.mask; mac.mask |= mask; return before; },
    sigsetmask: function (mask) { var before = mac.mask; mac.mask = mask; return before; },
    NSFileManager: { defaultManager: {
      fileExistsAtPath: function (p) { return p.js in mac.files; },
      removeItemAtPathError: function (p) { delete mac.files[p.js]; return true; },
      createDirectoryAtPathWithIntermediateDirectoriesAttributesError: function () { return true; }
    } },
    NSFileHandle: { fileHandleWithStandardOutput: { writeData: function (d) { mac.printed += $.NSString.alloc.initWithDataEncoding(d, 4).js; } } },
    NSPasteboard: { generalPasteboard: { get clearContents() { mac.clipboard = ''; return 0; }, setStringForType: function (s) { mac.clipboard = s.js; return true; } } }
  };
  var harmless = /^NS(UTF8StringEncoding|ProcessInfo|TemporaryDirectory|String|PasteboardTypeString)$/;
  mac.bridge = new Proxy(function () {}, { // stands in for $
    get: function (target, name) {
      if (name in standIns) return standIns[name];
      if (harmless.test(String(name))) return $[name];
      throw new Error('$.' + String(name) + ' has no stand-in in this test');
    },
    apply: function (target, self, args) { return args.length ? $(args[0]) : $(); }
  });
  mac.standIns = standIns;
  mac.apps = function (name) { // stands in for Application
    if (name !== 'System Events') throw new Error('Application("' + name + '") has no stand-in in this test');
    return { keystroke: function (text) { mac.typed.push({ t: mac.now, text: text }); mac.pass(0.05); } };
  };
  mac.apps.currentApplication = function () {
    return { activate: function () {}, displayDialog: function (text, options) { mac.dialogs.push({ t: mac.now, text: text, options: options }); return mac.answer(options); } };
  };
  mac.answer = function () { return { buttonReturned: 'Yes', textReturned: '', gaveUp: false }; };
  mac.clock = function () { return new Date(mac.clock.now()); }; // stands in for Date
  mac.clock.now = function () { return 1.8e12 + Math.round(mac.now * 1000); };
  return mac;
}

// Loads the file into this Mac. The result reaches inside it: these names can be read, and replaced.
var INSIDE = ['CFG', 'TOOLS', 'callTool', 'capture', 'exec', 'frontWindow', 'log', 'readText', 'restoreClipboard', 'run', 'screen', 'snapshotClipboard', 'writeText'];
function load(mac, wait) {
  var inside = '\n;return {' + INSIDE.map(function (n) { return 'get ' + n + '() { return ' + n + '; }, set ' + n + '(value) { ' + n + ' = value; }'; }).join() + '};';
  return new Function('$', 'Application', 'delay', 'Date', 'Ref', read(file) + inside)(mac.bridge, mac.apps, wait || mac.pass, mac.clock, function () { return [0]; });
}
function loadTools(mac, wait) {
  var inside = load(mac, wait);
  inside.log = function (line) { mac.log.push(line); };
  inside.readText = function (p) { return mac.files[p] || ''; };
  inside.writeText = function (p, text) { mac.files[p] = text; };
  inside.screen = function () { return { w: 1440, h: 900 }; };
  inside.exec = function (path, args) {
    var line = [path].concat(args).join(' ');
    if (!/lsappinfo/.test(path)) mac.ran.push({ t: mac.now, line: line });
    var out = args.indexOf('--out');
    if (out >= 0) mac.files[args[out + 1]] = '';
    return { code: 0, err: '', out: /lsappinfo front$/.test(line) ? 'ASN:0x0-0x1da1da:' : /lsappinfo info/.test(line) ? '    pid = ' + FRONT_APP + ' !cgsConnection !signalled' : '' };
  };
  mac.capture = inside.capture;
  inside.capture = function () { return ''; };
  inside.snapshotClipboard = function () { return [mac.clipboard]; };
  inside.restoreClipboard = function (pb, saved) { mac.clipboard = saved[0]; };
  mac.inside = inside;
  mac.call = function (tool, args) { var r = inside.callTool({ name: tool, arguments: args || {} }); return (r.isError ? 'ERROR ' : '') + r.content[0].text; };
}

// One line per check. The test gets a fresh Mac, and says with want() what should be true.
function check(name, setUp, test) {
  var mac = makeMac(), wrong = [];
  mac.want = function (ok, what) { if (!ok) wrong.push(what); };
  try { setUp(mac); test(mac); } catch (e) { wrong.push('error: ' + ((e && e.message) || e)); }
  if (Object.keys(mac.pressed).length) wrong.push('still pressed: ' + Object.keys(mac.pressed).join(', '));
  print((wrong.length ? 'FAIL  ' : 'ok    ') + name + wrong.map(function (w) { return '\n        ' + String(w).slice(0, 400).replace(/\n/g, ' / '); }).join(''));
  return !wrong.length;
}
function tools(name, test) { return check(name, function (mac) { loadTools(mac); }, test); }

var ACTIONS = { // every tool that touches the Mac
  click: { x: 100, y: 100 }, move_mouse: { x: 100, y: 100 }, drag: { from_x: 100, from_y: 100, to_x: 300, to_y: 300 }, scroll: { direction: 'down' },
  type_text: { text: 'hello', press_return: true }, press_key: { keys: 'cmd+t' }, open_app: { name: 'Notes' }, open_url: { url: 'https://example.com' }, ask_user: { question: 'OK?' }
};
function firstEffect(mac) { // when the AI touched something for the first time
  return Math.min.apply(null, [mac.events, mac.typed, mac.ran, mac.dialogs].map(function (l) { return l.length ? l[0].t : Infinity; }));
}
function speaks(mac, from, to) { // the listening box is open during that time
  function open() { mac.files[LISTENING] = BOX + '\n'; }
  if (from) mac.at(from, open); else open();
  mac.at(to, function () { delete mac.files[LISTENING]; });
}
function stopAt(mac, t) { mac.at(t, function () { mac.files[STOP] = 'Esc held down'; }); }
var STOPPED = /^ERROR EMERGENCY STOP \(/;
var LONG = 'The quick brown fox jumps over the lazy dog, again and again \u{1F98A}\u{1F98A}. '.repeat(4);

// ---------------------------------------------------------------- the checks

// Before anything else: is it safe to run the real server in dry-run mode?
function dryRunChecks() {
  return tools('in dry-run mode, no tool touches anything', function (mac) {
    mac.want(mac.inside.CFG.dryRun, 'FREEFALL_DRY_RUN is ignored');
    var known = Object.keys(ACTIONS).concat('screenshot', 'zoom', 'wait').sort().join(), has = mac.inside.TOOLS.map(function (t) { return t.name; }).sort().join();
    mac.want(known === has, 'the test knows the tools ' + known + ' but there are ' + has);
    Object.keys(ACTIONS).forEach(function (tool) { mac.call(tool, ACTIONS[tool]); });
    mac.call('type_text', { text: 'hello', method: 'keys' });
    mac.want(firstEffect(mac) === Infinity, 'it did: ' + mac.story() + JSON.stringify([mac.typed, mac.ran, mac.dialogs]));
    mac.want(mac.clipboard === 'the user\'s', 'the clipboard was changed');
  });
}

function flagsCheck(what) {
  var bare = built.filter(function (b) { return !b.flagsSet; }).length;
  check('every mouse and key event ' + what + ' had its flags set', function () {}, function (mac) {
    mac.want(built.length > 50 && !bare, bare + ' of ' + built.length + ' had not');
  });
}

function actionChecks() {
  tools('a click goes to the right place, presses and lets go', function (mac) {
    var r = mac.call('click', { x: 960, y: 578 });
    mac.want(mac.story() === 'move 1080,650 left down 1080,650 left up 1080,650', mac.story());
    mac.want(/^Done: click at \(960, 578\)\./.test(r), r);
  });
  tools('a double-click with Cmd, a right-click', function (mac) {
    mac.call('click', { x: 960, y: 578, clicks: 2, modifiers: ['cmd'] });
    var buttons = mac.events.slice(1);
    mac.want(buttons.map(function (e) { return e.name + ' ' + e.clicks; }).join() === 'left down 1080,650 1,left up 1080,650 1,left down 1080,650 2,left up 1080,650 2', mac.story());
    mac.want(buttons.every(function (e) { return e.flags === CMD; }), 'not all with Cmd');
    mac.events = []; mac.call('click', { x: 960, y: 578, button: 'right' });
    mac.want(mac.story() === 'move 1080,650 right down 1080,650 right up 1080,650', mac.story());
  });
  tools('a drag goes from start to end', function (mac) {
    mac.call('drag', { from_x: 160, from_y: 160, to_x: 800, to_y: 480 });
    var s = mac.story();
    mac.want(/^move 180,180 left down 180,180 drag /.test(s) && /drag 900,540 left up 900,540$/.test(s) && mac.events.length === 27, s);
  });
  tools('scrolling and key presses', function (mac) {
    mac.call('scroll', { direction: 'down', amount: 4 });
    mac.want(mac.story() === 'move 720,450 scroll scroll scroll scroll', mac.story());
    mac.events = []; mac.call('press_key', { keys: 'cmd+shift+t' });
    mac.want(mac.story() === '+Cmd +Shift +t -t -Shift -Cmd' && mac.events[2].flags === (CMD | SHIFT), mac.story());
  });
  tools('+ and plus press Shift and =, and = presses = alone', function (mac) {
    ['+', 'plus', 'shift++'].forEach(function (keys) {
      mac.events = []; var r = mac.call('press_key', { keys: keys });
      mac.want(mac.story() === '+Shift += -= -Shift' && mac.events[1].flags === SHIFT, keys + ': ' + mac.story() + ' ' + r.slice(0, 80));
    });
    ['cmd++', 'cmd+plus', 'cmd + +'].forEach(function (keys) {
      mac.events = []; mac.call('press_key', { keys: keys });
      mac.want(mac.story() === '+Cmd +Shift += -= -Shift -Cmd', keys + ': ' + mac.story());
    });
    mac.events = []; mac.call('press_key', { keys: '=' });
    mac.want(mac.story() === '+= -=', '=: ' + mac.story());
    mac.events = []; var r = mac.call('press_key', { keys: 'cmd+' });
    mac.want(/^ERROR/.test(r) && !mac.events.length, 'cmd+: ' + r);
  });
  tools('pasting puts the text on the clipboard, then puts the user\'s back', function (mac) {
    mac.call('type_text', { text: 'caf\u00e9 \u{1F600}', press_return: true });
    mac.want(mac.story() === '+Cmd +v -v -Cmd +Return -Return', mac.story());
    mac.want(mac.events[1].clipboard === 'caf\u00e9 \u{1F600}' && mac.clipboard === 'the user\'s', 'clipboard: ' + mac.events[1].clipboard + ', then ' + mac.clipboard);
  });
  tools('Cmd+Comma goes only to the app in front', function (mac) {
    ['cmd+,', 'cmd+comma', 'Command + ,'].forEach(function (keys) {
      mac.events = []; mac.call('press_key', { keys: keys });
      mac.want(mac.story() === '+Cmd +, -, -Cmd' && mac.events.every(function (e) { return e.to === FRONT_APP; }), keys + ': ' + mac.story() + ' to ' + mac.events.map(function (e) { return e.to; }));
    });
  });
  tools('other keys go to the whole Mac', function (mac) {
    ['cmd+shift+,', 'cmd+.', ',', 'ctrl+,', 'cmd+t'].forEach(function (keys) { mac.call('press_key', { keys: keys }); });
    mac.want(mac.events.length === 20 && mac.events.every(function (e) { return e.to === 0; }), mac.story() + ' to ' + mac.events.map(function (e) { return e.to; }));
  });
  tools('Cmd+Comma goes to the frontmost window\'s app if macOS names none, or only this server', function (mac) {
    var pid = '', me = Number($.NSProcessInfo.processInfo.processIdentifier);
    mac.inside.exec = function () { return { code: 0, out: pid, err: '' }; };
    mac.inside.frontWindow = function () { return { app: 'Notes', pid: 77 }; };
    ['', 'pid = ' + me].forEach(function (answer) {
      pid = answer; mac.events = []; mac.call('press_key', { keys: 'cmd+,' });
      mac.want(mac.events.length === 4 && mac.events.every(function (e) { return e.to === 77; }), 'for "' + answer + '": ' + mac.story());
    });
  });
  tools('the AI\'s pointer keeps 3 points away from the emergency corner', function (mac) {
    [[0, 0], [1, 1], [2, 0], [0, 2]].forEach(function (p) {
      mac.events = []; var r = mac.call('click', { x: p[0], y: p[1] });
      mac.want(mac.story() === 'move 3,3 left down 3,3 left up 3,3' && /corner/.test(r), p + ': ' + mac.story() + ' ' + r.slice(0, 80));
    });
    mac.events = []; mac.call('drag', { from_x: 0, from_y: 4, to_x: 4, to_y: 0 });
    mac.want(mac.events.length && mac.events.every(function (e) { return e.x >= 3 || e.y >= 3; }), 'a drag past the corner: ' + mac.story());
    mac.events = []; mac.call('click', { x: 0, y: 100 });
    mac.want(/^move 0,113 /.test(mac.story()), 'the rest of the edge: ' + mac.story());
  });
  tools('screenshots are kept in Freefall\'s run folder until they are sent', function (mac) {
    try { mac.capture({ x: 0, y: 0, w: 100, h: 100 }, 100, 100); } catch (e) { /* there is no picture to send */ }
    var paths = mac.ran.map(function (r) { return r.line.split(' ').pop(); });
    mac.want(paths.length && paths.every(function (p) { return p.indexOf(RUN + '/') === 0; }), paths.join(', ') || 'no file');
    mac.want(Object.keys(mac.files).every(function (p) { return p === RUN; }), 'left behind: ' + Object.keys(mac.files));
  });
  flagsCheck('of these actions');
}

function stopChecks() {
  tools('a stop during a drag lets go at once, where the pointer is', function (mac) {
    stopAt(mac, 0.25);
    var r = mac.call('drag', { from_x: 160, from_y: 160, to_x: 800, to_y: 480 });
    var rest = mac.after(0.25), last = mac.events[mac.events.length - 2];
    mac.want(STOPPED.test(r), r);
    mac.want(rest.length === 1 && rest[0].name === 'left up ' + last.name.slice(5), 'after the stop: ' + rest.map(function (e) { return e.name; }).join(' '));
  });
  tools('a slam into the corner during a drag stops it', function (mac) {
    [[300, 300, 1100, 700], [1100, 700, 300, 300], [200, 700, 1200, 200], [1300, 100, 200, 800]].forEach(function (d) {
      [[9000, 6500, 0.18], [20000, 14000, 0.1]].forEach(function (slam) { // how fast, and for how long
        var m = makeMac(), name = d.join() + ' at ' + slam[0] + ': '; loadTools(m);
        m.at(0.17, function () { m.hand = { x: -slam[0], y: -slam[1] }; });
        m.at(0.17 + slam[2], function () { m.hand = null; });
        var r = m.call('drag', { from_x: d[0] / 1.125, from_y: d[1] / 1.125, to_x: d[2] / 1.125, to_y: d[3] / 1.125 });
        mac.want(STOPPED.test(r) && m.files[STOP] === CORNER, name + r.slice(0, 60));
        mac.want(m.events.length < 27 && !Object.keys(m.pressed).length, name + m.events.length + ' events, pressed: ' + Object.keys(m.pressed));
      });
    });
  });
  tools('a hand resting on the mouse, or a slow Mac, doesn\'t stop a drag', function (mac) {
    [0, 0.02, 0.035].forEach(function (lag) {
      [0, 300].forEach(function (speed) {
        var m = makeMac(); loadTools(m); m.lag = lag;
        for (var i = 0; i < 20; i++) (function (i) { m.at(i * 0.03, function () { m.hand = { x: i % 2 ? speed : -speed, y: i % 3 ? -speed / 2 : speed }; }); })(i);
        m.at(0.6, function () { m.hand = null; });
        var r = m.call('drag', { from_x: 250, from_y: 200, to_x: 1200, to_y: 700 });
        mac.want(/^Done/.test(r) && !(STOP in m.files), 'lag ' + lag + ', hand ' + speed + ': ' + r.slice(0, 80));
      });
    });
  });
  tools('a stop between the clicks of a double-click drops the second', function (mac) {
    stopAt(mac, 0.07);
    var r = mac.call('click', { x: 960, y: 578, clicks: 2 });
    mac.want(STOPPED.test(r) && mac.story() === 'move 1080,650 left down 1080,650 left up 1080,650', mac.story() + ' ' + r);
  });
  tools('a stop during scrolling', function (mac) {
    stopAt(mac, 0.2);
    var r = mac.call('scroll', { direction: 'down', amount: 30 });
    mac.want(STOPPED.test(r) && mac.events.length > 3 && !mac.after(0.2).length, mac.after(0.2).length + ' of ' + mac.events.length + ' events came after the stop; ' + r.slice(0, 60));
  });
  tools('a stop during repeated key presses', function (mac) {
    stopAt(mac, 0.5);
    var r = mac.call('press_key', { keys: 'down', repeat: 50 });
    mac.want(STOPPED.test(r) && mac.events.length > 3 && mac.after(0.5).every(function (e) { return !e.down; }), mac.after(0.5).map(function (e) { return e.name; }) + ' after the stop; ' + r.slice(0, 60));
  });
  tools('a stop while Cmd and Shift are down', function (mac) {
    stopAt(mac, 0.015);
    var r = mac.call('press_key', { keys: 'cmd+shift+t', repeat: 3 });
    mac.want(STOPPED.test(r) && mac.events.length === 6 && /-Shift -Cmd$/.test(mac.story()), mac.story() + ' ' + r.slice(0, 60));
  });
  tools('no Return after pasted text once the user has stopped', function (mac) {
    stopAt(mac, 0.3);
    var r = mac.call('type_text', { text: 'rm -rf', press_return: true });
    mac.want(STOPPED.test(r) && mac.story() === '+Cmd +v -v -Cmd', mac.story() + ' ' + r.slice(0, 60));
    mac.want(mac.clipboard === 'the user\'s', 'clipboard: ' + mac.clipboard);
  });
  tools('a stop before the text is pasted leaves the clipboard as it was', function (mac) {
    stopAt(mac, 0.03);
    var r = mac.call('type_text', { text: 'secret' });
    mac.want(STOPPED.test(r) && !mac.events.length && mac.clipboard === 'the user\'s', mac.story() + ', clipboard: ' + mac.clipboard + ' ' + r.slice(0, 60));
  });
  tools('typing with method keys can be stopped', function (mac) {
    stopAt(mac, 0.17);
    var r = mac.call('type_text', { text: LONG, method: 'keys', press_return: true }), typed = mac.typed.map(function (p) { return p.text; }).join('');
    mac.want(STOPPED.test(r) && !mac.events.length, mac.story() + ' ' + r.slice(0, 60));
    mac.want(typed && typed.length < 80 && LONG.indexOf(typed) === 0 && !mac.typed.some(function (p) { return p.t > 0.17; }), typed.length + ' of ' + LONG.length + ' characters typed');
  });
  tools('a stop during the wait after an action, and during the wait tool', function (mac) {
    stopAt(mac, 0.3);
    var r = mac.call('open_app', { name: 'Notes' });
    mac.want(STOPPED.test(r) && mac.now < 0.6, 'after ' + mac.now.toFixed(1) + ' s: ' + r.slice(0, 60));
    var m = makeMac(); loadTools(m); stopAt(m, 1); r = m.call('wait', { seconds: 30 });
    mac.want(STOPPED.test(r) && m.now < 1.3, 'wait: after ' + m.now.toFixed(1) + ' s: ' + r.slice(0, 60));
  });
  tools('after a stop, every tool refuses', function (mac) {
    mac.files[STOP] = 'Ctrl+C';
    Object.keys(ACTIONS).concat('screenshot', 'zoom', 'wait').forEach(function (tool) {
      var r = mac.call(tool, ACTIONS[tool] || { x: 1, y: 1, width: 50, height: 50, seconds: 1 });
      mac.want(/^ERROR EMERGENCY STOP \(Ctrl\+C\)/.test(r), tool + ': ' + r.slice(0, 60));
    });
    mac.want(firstEffect(mac) === Infinity, 'it still did something: ' + mac.story());
  });
  tools('a pointer still in the corner from the last stop doesn\'t count until it has left', function (mac) {
    mac.pointer = { x: 0, y: 0 };
    var r = mac.call('press_key', { keys: 'a' });
    mac.want(/^Done/.test(r), 'at the start: ' + r);
    mac.pointer = { x: 300, y: 300 }; mac.call('screenshot');
    mac.pointer = { x: 1, y: 2 }; r = mac.call('press_key', { keys: 'a' });
    mac.want(STOPPED.test(r) && mac.files[STOP] === CORNER, 'back in the corner: ' + r);
  });
  tools('displays to the left of and above the main one have a corner of their own', function (mac) {
    mac.displays.push([-1920, -180, 1920, 1080], [0, -1080, 1920, 1080]);
    [[-900, 1], [-1000, -100], [-1900, -160], [900, -500], [1, -900]].forEach(function (p) {
      mac.pointer = { x: p[0], y: p[1] };
      var r = mac.call('screenshot'); mac.want(!STOPPED.test(r), p + ': ' + r);
    });
    [[-1920, -180], [1, -1079]].forEach(function (p) {
      var m = makeMac(); loadTools(m); m.displays = mac.displays; m.call('screenshot');
      m.pointer = { x: p[0], y: p[1] };
      var r = m.call('screenshot'); mac.want(STOPPED.test(r), p + ': ' + r);
    });
  });
  tools('kill signals wait while something is pressed, and only then', function (mac) {
    ['click', 'drag', 'press_key', 'type_text'].forEach(function (tool) {
      mac.events = []; mac.call(tool, ACTIONS[tool]);
      var presses = mac.events.filter(function (e) { return e.type !== 5; });
      mac.want(presses.length && presses.every(function (e) { return e.mask & 1 << 14 && e.mask & 1 << 1; }), tool + ' doesn\'t hold them back');
      mac.want(mac.mask === 0, tool + ' still holds them back afterwards');
    });
  });
  flagsCheck('before a stop');
}

function speakingChecks() {
  tools('every action waits while the listening box is open', function (mac) {
    Object.keys(ACTIONS).forEach(function (tool) {
      var m = makeMac(); loadTools(m); speaks(m, 0, 20);
      var r = m.call(tool, ACTIONS[tool]), t = firstEffect(m);
      mac.want(t > 20 && t < 20.6 && !/^ERROR/.test(r), tool + ' after ' + t.toFixed(1) + ' s: ' + r.slice(0, 60));
    });
  });
  tools('looking doesn\'t wait', function (mac) {
    speaks(mac, 0, 20);
    mac.call('screenshot'); mac.call('zoom', { x: 0, y: 0, width: 100, height: 100 }); var r = mac.call('wait', { seconds: 1 });
    mac.want(mac.now < 1.2 && /^Waited 1s/.test(r), 'took ' + mac.now.toFixed(1) + ' s; ' + r.slice(0, 60));
  });
  tools('nor does an action if the box\'s process is gone, or no file is given', function (mac) {
    mac.files[LISTENING] = '999'; var r = mac.call('press_key', { keys: 'a' });
    mac.want(/^Done/.test(r) && firstEffect(mac) < 0.01, 'with a dead process: ' + r.slice(0, 60));
    mac.files[LISTENING] = 'nonsense'; mac.events = []; mac.now = 0; mac.call('press_key', { keys: 'a' });
    mac.want(firstEffect(mac) < 0.01, 'with nonsense in the file');
    mac.files[LISTENING] = String(BOX); mac.inside.CFG.listeningFile = ''; mac.events = []; mac.now = 0; mac.call('press_key', { keys: 'a' });
    mac.want(firstEffect(mac) < 0.01, 'without a file name');
  });
  tools('typing with method keys waits between the pieces, then finishes', function (mac) {
    speaks(mac, 0.17, 10);
    var r = mac.call('type_text', { text: LONG, method: 'keys' }), during = mac.typed.filter(function (p) { return p.t > 0.17 && p.t < 10; });
    mac.want(/^Done/.test(r) && mac.typed.map(function (p) { return p.text; }).join('') === LONG, 'the text isn\'t whole; ' + r.slice(0, 60));
    mac.want(!during.length && mac.typed.length > 5, during.length + ' pieces typed while the user was speaking');
  });
  tools('so does the Return after pasted text', function (mac) {
    speaks(mac, 0.3, 10);
    mac.call('type_text', { text: 'hello', press_return: true });
    mac.want(mac.story() === '+Cmd +v -v -Cmd +Return -Return' && mac.events[4].t > 10, mac.story() + ' at ' + mac.events.map(function (e) { return e.t.toFixed(1); }));
  });
  tools('a stop still works while waiting', function (mac) {
    speaks(mac, 0, 20); stopAt(mac, 2);
    var r = mac.call('click', { x: 100, y: 100 });
    mac.want(STOPPED.test(r) && !mac.events.length && mac.now < 2.2, 'after ' + mac.now.toFixed(1) + ' s: ' + r.slice(0, 60) + mac.story());
    var m = makeMac(); loadTools(m); speaks(m, 0, 20); m.at(2, function () { m.pointer = { x: 0, y: 0 }; });
    r = m.call('click', { x: 100, y: 100 });
    mac.want(STOPPED.test(r) && !m.events.length && m.now < 2.2, 'corner, after ' + m.now.toFixed(1) + ' s: ' + r.slice(0, 60));
  });
  tools('nothing is done after the AI has given up on the call', function (mac) {
    speaks(mac, 0, 2000);
    var r = mac.call('click', { x: 100, y: 100 });
    mac.want(/^ERROR/.test(r) && !STOPPED.test(r) && !mac.events.length && mac.now > 600 && mac.now < 895, 'after ' + mac.now.toFixed(0) + ' s: ' + r.slice(0, 80));
  });
  tools('holding the key to speak is enough: the AI waits until the box is open and closed again', function (mac) {
    mac.keys = CMD | SHIFT; mac.at(0.3, function () { mac.keys = 0; }); speaks(mac, 0.25, 8);
    mac.call('click', { x: 100, y: 100 });
    mac.want(firstEffect(mac) > 8 && firstEffect(mac) < 8.6, 'clicked after ' + firstEffect(mac).toFixed(1) + ' s');
  });
  tools('a key that stays down delays the AI only once, and isn\'t mixed into what it does', function (mac) {
    mac.keys = CMD | SHIFT;
    var clean = function (e) { return e.flags === 0; };
    [['click', { x: 100, y: 100 }], ['move_mouse', { x: 200, y: 200 }], ['drag', ACTIONS.drag], ['scroll', { direction: 'up' }], ['press_key', { keys: 'a' }]].forEach(function (a) {
      mac.events = []; mac.call(a[0], a[1]); mac.aiKeys = 0;
      mac.want(mac.events.length && mac.events.every(clean), a[0] + ' with flags ' + mac.events.map(function (e) { return e.flags.toString(16); }));
    });
    mac.events = []; mac.call('type_text', { text: 'hello' });
    mac.want(mac.story() === '+Cmd +v -v -Cmd' && mac.events.slice(0, 3).every(function (e) { return e.flags === CMD; }) && mac.events[3].flags === 0, 'pasting with flags ' + mac.events.map(function (e) { return e.flags.toString(16); }));
    mac.want(mac.now > 3 && mac.now < 12, 'it all took ' + mac.now.toFixed(1) + ' s');
  });
  tools('letters aren\'t typed while a modifier key is down', function (mac) {
    mac.keys = CMD;
    var r = mac.call('type_text', { text: 'w', method: 'keys' });
    mac.want(/^ERROR .*modifier key/.test(r) && !mac.typed.length, r.slice(0, 80));
    mac.keys = 0; r = mac.call('type_text', { text: 'w', method: 'keys' });
    mac.want(/^Done/.test(r) && mac.typed.length === 1, 'afterwards: ' + r.slice(0, 80));
  });
  flagsCheck('around speaking');
}

function questionChecks() {
  function answer(button, text) { return function (options) { return { buttonReturned: button || options.defaultButton, textReturned: text || '', gaveUp: false }; }; }
  tools('question: Return on an empty field never means Yes', function (mac) {
    mac.answer = answer(); var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(/"No"/.test(r) && !/yes/i.test(r), r);
  });
  tools('question: "no" and Return is a no, and "yes" and Return isn\'t called a No', function (mac) {
    mac.answer = answer('', 'no'); var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(/"no"/.test(r) && !/yes/i.test(r), r);
    mac.answer = answer('', 'yes'); r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(/"yes"/.test(r) && !/clicked|"No"/.test(r), r);
  });
  tools('question: typed words are passed on, whatever button is pressed', function (mac) {
    mac.answer = answer('Yes', 'only to "Bob"'); var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(r.indexOf('only to "Bob"') > 0 && !/yes|clicked/i.test(r), r);
  });
  tools('question: a click on Yes is a Yes', function (mac) {
    mac.answer = answer('Yes'); var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(/clicked "Yes"/.test(r), r);
  });
  tools('question: gives up before the AI does, and that is a No', function (mac) {
    mac.answer = function (options) { mac.pass(options.givingUpAfter); return { buttonReturned: '', textReturned: '', gaveUp: true }; };
    var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(/Treat it as No and stop/.test(r) && !/yes/i.test(r), r);
    mac.want(mac.dialogs[0].options.givingUpAfter === 840 && mac.now < 895, 'after ' + mac.dialogs[0].options.givingUpAfter + ' s');
    var m = makeMac(); loadTools(m); speaks(m, 0, 100); m.answer = answer('No'); m.call('ask_user', { question: 'Send it?' });
    mac.want(Math.abs(m.dialogs[0].options.givingUpAfter - 740) < 2, 'after 100 s of speaking it still waits ' + m.dialogs[0].options.givingUpAfter + ' s');
  });
  tools('question: Stop task stops', function (mac) {
    mac.answer = function (options) { mac.want(options.cancelButton === 'Stop task', 'Stop task isn\'t the cancel button'); throw new Error('User canceled.'); };
    var r = mac.call('ask_user', { question: 'Send it?' });
    mac.want(STOPPED.test(r) && /Stop task/.test(mac.files[STOP]), r);
  });
  tools('question: says that you can speak, but only if voice is on', function (mac) {
    mac.call('ask_user', { question: 'Send it?' }); mac.inside.CFG.listeningFile = ''; mac.call('ask_user', { question: 'Send it?' });
    var texts = mac.dialogs.map(function (d) { return d.text; });
    mac.want(/^Send it\?\n\n.*say your answer\.$/.test(texts[0]) && texts[1] === 'Send it?', JSON.stringify(texts));
  });
  tools('question: it doesn\'t suggest to speak if nobody listens in this window', function (mac) {
    mac.inside.CFG.noVoice = true; mac.call('ask_user', { question: 'Send it?' }); mac.want(mac.dialogs[0].text === 'Send it?', mac.dialogs[0].text);
  });
  tools('question: the log has an ASK line, then an ANSWER line', function (mac) {
    mac.answer = function () { mac.want(/^ASK Send it\?$/.test(mac.log[mac.log.length - 1]), 'while it is open: ' + mac.log.join(' / ')); return { buttonReturned: 'Yes', textReturned: '', gaveUp: false }; };
    mac.call('ask_user', { question: 'Send it?' });
    mac.want(/^ANSWER ./.test(mac.log[mac.log.length - 1]), 'afterwards: ' + mac.log.join(' / '));
  });
}

function watcherChecks() {
  var n = 0;
  // Runs the watcher for some make-believe seconds; gives the reason it wrote into the stop file, or ''.
  function watch(mac, seconds, more) {
    var path = folder + '/watcher-stop-' + (++n);
    mac.alive[99] = true; mac.limit = seconds;
    mac.ended = true;
    try { load(mac).run([path, '99'].concat(more || [])); } catch (e) { if (e.message !== 'time is up') throw e; mac.ended = false; }
    return read(path);
  }
  function watcher(name, test) { return check(name, function () {}, test); }
  watcher('watcher: a slam into the corner stops', function (mac) {
    mac.at(1, function () { mac.hand = { x: -9000, y: -6000 }; });
    var r = watch(mac, 5); mac.want(r === CORNER && mac.now < 1.5, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
  });
  watcher('watcher: a pointer still in the corner waits until it has left, with one hint', function (mac) {
    mac.pointer = { x: 0, y: 0 };
    mac.at(3, function () { mac.want(!read(folder + '/watcher-stop-' + n), 'it stopped right away'); mac.pointer = { x: 400, y: 300 }; });
    mac.at(3.3, function () { mac.pointer = { x: 1, y: 0 }; });
    var r = watch(mac, 6);
    mac.want(r === CORNER && mac.now > 3.2 && mac.now < 3.6, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
    mac.want(/^[^\n]*still in the top-left corner[^\n]*\n$/.test(mac.printed), 'it printed: ' + JSON.stringify(mac.printed));
  });
  watcher('watcher: and holding Esc stops even then', function (mac) {
    mac.pointer = { x: 0, y: 0 }; mac.at(2, function () { mac.esc = true; });
    var r = watch(mac, 5); mac.want(/Esc/.test(r) && mac.now < 2.8, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
  });
  watcher('watcher: a tap on Esc doesn\'t stop', function (mac) {
    mac.at(1, function () { mac.esc = true; }); mac.at(1.3, function () { mac.esc = false; });
    var r = watch(mac, 4); mac.want(!r && !mac.ended && !mac.printed, r + mac.printed);
  });
  watcher('watcher: displays to the left of and above the main one have a corner of their own', function (mac) {
    var displays = [[0, 0, 1440, 900], [-1920, -180, 1920, 1080], [0, -1080, 1920, 1080]];
    [[-900, 1], [-1900, -160], [1, -900]].forEach(function (p) {
      var m = makeMac(); m.displays = displays; m.at(1, function () { m.pointer = { x: p[0], y: p[1] }; });
      var r = watch(m, 3); mac.want(!r, p + ': ' + r);
    });
    [[-1920, -180], [0, -1080], [2, 2]].forEach(function (p) {
      var m = makeMac(); m.displays = displays; m.at(1, function () { m.pointer = { x: p[0], y: p[1] }; });
      var r = watch(m, 3); mac.want(r === CORNER, p + ': ' + (r || 'nothing'));
    });
  });
  watcher('watcher: leaves when there is a stop file already', function (mac) {
    mac.at(1, function () { mac.files[folder + '/watcher-stop-' + n] = ''; });
    var r = watch(mac, 5); mac.want(mac.ended && !r && mac.now < 1.2, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
  });
  watcher('watcher: a stop also counts while a task ends because you said something new', function (mac) {
    var halt = folder + '/watcher-halted', words = 'the user said something new';
    mac.at(1, function () {
      var path = folder + '/watcher-stop-' + n;
      mac.files[path] = words; $(words).writeToFileAtomicallyEncodingError($(path), true, $.NSUTF8StringEncoding, null);
    });
    mac.at(2, function () { mac.want(!read(halt), 'it stopped too early'); mac.hand = { x: -9000, y: -6000 }; });
    var r = watch(mac, 5, [halt]);
    mac.want(r === CORNER && mac.now > 1.9 && mac.now < 2.5, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
    mac.want(/^\d{13} mouse moved to the top-left corner\n$/.test(read(halt)), 'it noted: ' + read(halt));
  });
  watcher('watcher: a stop counts while a long job gets its fresh start, too', function (mac) {
    var halt = folder + '/watcher-halted-3', path = folder + '/watcher-stop-' + (n + 1), words = 'getting a fresh start';
    mac.files[path] = words; $(words).writeToFileAtomicallyEncodingError($(path), true, $.NSUTF8StringEncoding, null);
    mac.at(2, function () { mac.want(!read(halt), 'it stopped too early'); mac.esc = true; });
    var r = watch(mac, 5, [halt, 'goes-on']); mac.want(/Esc/.test(r) && /Esc/.test(read(halt)) && mac.now < 2.8, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
  });
  watcher('watcher: a task that follows an interrupted one stops at once if the pointer is in the corner', function (mac) {
    mac.pointer = { x: 0, y: 0 };
    var r = watch(mac, 3, [folder + '/watcher-halted-2', 'goes-on']); mac.want(r === CORNER && mac.now < 0.5, 'after ' + mac.now.toFixed(1) + ' s: ' + r);
  });
}

// What has been done is said, whatever fails afterwards.
function did(mac) { return mac.events.filter(function (e) { return e.type !== 5; }).length + mac.typed.length; }
function doneChecks() {
  function noPicture(mac) { mac.inside.capture = function () { throw new Error('Screen capture failed.'); }; }
  tools('done: if only the new picture fails, the AI hears that the action was done, for every action', function (mac) {
    noPicture(mac);
    ['click', 'move_mouse', 'drag', 'scroll', 'type_text', 'press_key', 'open_app', 'open_url'].forEach(function (tool) {
      var r = mac.call(tool, ACTIONS[tool]); mac.want(/^Done: /.test(r) && /Don't do it again/.test(r) && /Call screenshot/.test(r) && /Screen capture failed/.test(r), tool + ': ' + r);
    });
  });
  tools('done: a failure before anything was done is still an error', function (mac) {
    noPicture(mac); var r = mac.call('press_key', { keys: 'cmd+banana' }); mac.want(/^ERROR Unknown key/.test(r), r);
    r = mac.call('screenshot'); mac.want(/^ERROR Screen capture failed/.test(r), 'screenshot: ' + r);
    mac.inside.exec = function () { return { code: 1, err: 'no such app', out: '' }; }; r = mac.call('open_app', { name: 'Nope' }); mac.want(/^ERROR Could not open/.test(r), r);
  });
  tools('done: a failure in the middle says that a part was done', function (mac) {
    mac.at(0.3, function () { mac.files[LISTENING] = BOX + '\n'; });   // you start to speak after the text, and don't stop
    var r = mac.call('type_text', { text: 'hello', press_return: true }); mac.want(/^ERROR A part of this has already been done \(type "hello"/.test(r) && /Look at the screen before/.test(r) && mac.story() === '+Cmd +v -v -Cmd', r + mac.story());
  });
  tools('done: a stop right after the action says what was done', function (mac) {
    stopAt(mac, 0.3); var r = mac.call('click', { x: 100, y: 100 }); mac.want(STOPPED.test(r) && /already been done: click at \(100, 100\)/.test(r) && did(mac) === 2, r);
    var m = makeMac(); loadTools(m); stopAt(m, 0); m.pass(0.01); r = m.call('click', { x: 100, y: 100 }); mac.want(STOPPED.test(r) && !/already been done/.test(r) && !m.events.length, 'before it: ' + r);
  });
}

// A drag in real time, with real signals: the test ends this process in the middle of it.
function slowDrag() {
  var mac = makeMac();
  mac.standIns.sigblock = function (mask) { return $.sigblock(mask); };
  mac.standIns.sigsetmask = function (mask) { return $.sigsetmask(mask); };
  mac.onEvent = function (e) { print(e.name); };
  loadTools(mac, delay);
  mac.call('drag', ACTIONS.drag);
  delay(5);
}

// Do the pictures in the replies show the part of the screen that the AI asked for? Compares them with the
// drawn screen at 144 points each.
function pictureChecks() {
  function lines(name) { return read(file + '/' + name).split('\n').filter(Boolean).map(function (l) { return JSON.parse(l); }); }
  function color(rep, x, y) {
    var c = rep.colorAtXY(Math.floor(x * Number(rep.pixelsWide)), Math.floor(y * Number(rep.pixelsHigh)));
    return [c.redComponent, c.greenComponent, c.blueComponent].map(function (v) { return Number(v) * 255; });
  }
  var screen = $.NSBitmapImageRep.imageRepWithContentsOfFile($(folder)), replies = {}, size;
  lines('replies').forEach(function (r) { replies[r.id] = r.result; });
  lines('requests').forEach(function (request) {
    var tool = request.params.name, a = request.params.arguments, r = replies[request.id];
    check(tool === 'zoom' ? 'zoom at (' + a.x + ', ' + a.y + ') shows that part of the screen, magnified' : 'the screenshot shows the whole screen', function () {}, function (mac) {
      mac.want(r && !r.isError, 'no picture: ' + JSON.stringify(r)); if (!r || r.isError) return;
      var picture = $.NSBitmapImageRep.imageRepWithData($.NSData.alloc.initWithBase64EncodedStringOptions($(r.content[1].data), 0));
      var w = Number(picture.pixelsWide), h = Number(picture.pixelsHigh);
      if (tool === 'screenshot') { size = { w: w, h: h }; a = { x: 0, y: 0, width: w, height: h }; mac.want(r.content[0].text.indexOf('is ' + w + 'x' + h + ' pixels') > 0, 'it is ' + w + 'x' + h + ', but: ' + r.content[0].text); }
      else mac.want(w >= 1.5 * a.width && Math.abs(w / h - a.width / a.height) < 0.05, 'the picture is ' + w + 'x' + h);
      var off = 0, n = 12;
      for (var i = 0; i < n; i++) for (var j = 0; j < n; j++) {
        var u = (i + 0.5) / n, v = (j + 0.5) / n, p = color(picture, u, v), q = color(screen, (a.x + u * a.width) / size.w, (a.y + v * a.height) / size.h);
        off += (Math.abs(p[0] - q[0]) + Math.abs(p[1] - q[1]) + Math.abs(p[2] - q[2])) / 3 / n / n;
      }
      mac.want(off < 12, 'the colors are off by ' + off.toFixed(1) + ' on average');

    });
  });
}

function run(argv) {
  file = argv[1]; folder = argv[2];
  switch (argv[0]) {
    case 'dry-run':
      dryRunChecks();
      var f = $.NSScreen.screens.objectAtIndex(0).frame;
      return print('screen ' + Number(f.size.width) + ' ' + Number(f.size.height));
    case 'actions': return actionChecks();
    case 'stops': return stopChecks();
    case 'speaking': return speakingChecks();
    case 'questions': return questionChecks();
    case 'done': return doneChecks();
    case 'watcher': return watcherChecks();
    case 'pictures': return pictureChecks();
    case 'killed': return slowDrag();
  }
}
EOF

# ---------------------------------------------------------------- helpers for the other parts

limited=(perl -e 'alarm shift; exec @ARGV' 25)   # ends a program after 25 seconds, if it hasn't ended by then
mac=($limited osascript -l JavaScript "$WORK/mac.js")
server=($limited osascript -l JavaScript "$SERVER" --serve smoke)

within() {   # within SECONDS 'condition': wait until it is true
  local tries_left=$(( $1 * 20 ))   # a name no condition uses
  while (( tries_left-- > 0 )); do eval "$2" && return 0; sleep 0.05; done
  return 1
}
check() {   # check NAME [WRONG...]: ok if there is nothing wrong
  local name=$1; shift; argv=(${argv:#})
  if (( $# )); then print -r -- "FAIL  $name"; print -rl -- "        "${^argv//$'\n'/ / }; else print -r -- "ok    $name"; fi
}
is() { [[ $1 == "$2" ]] || print -r -- "got \"${1[1,300]}\" instead of \"$2\""; }
has() { [[ $1 == *"$2"* ]] || print -r -- "\"$2\" isn't in \"${1[1,300]}\""; }

fresh() {   # fresh NAME: a folder for a new server ($D), and in it the run folder ($R) that Freefall would give it
  D=$WORK/$1 R=$WORK/$1/run id=0; mkdir -p "$R"; : > "$D/replies"
  export FREEFALL_DRY_RUN=1 FREEFALL_AUTO_ANSWER=fine FREEFALL_FAKE_SCREEN=$WORK/screen.png FREEFALL_STOP_FILE=$R/STOP FREEFALL_LOG=$R/actions.log
}
call() {   # call TOOL [ARGUMENTS]: a request
  local arguments=${2:-'{}'}
  print -r -- "{\"jsonrpc\":\"2.0\",\"id\":$(( ++id )),\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$arguments}}"
}
logged() {   # what the server has logged, without the times, and without waits because you are holding a key right now
  awk '{ sub(/^[^ ]+ /, "") } /^HOLD the user is holding/ { key = 1; next } key && $0 == "GO" { key = 0; next } { print }' "$R/actions.log" 2>/dev/null
}

# want WHAT TOOL ARGUMENTS LINE: a call, and the line that the server should log for it ("…" at the end: and more).
# compare: sends all these calls to one server, and makes one check of each WHAT.
want() { id=$#asked; whats+=("$1") asked+=("$(call "$2" "$3")") wanted+=("$4"); }
compare() {
  local lines replies wrong what n
  print -rl -- $asked | $server > "$D/replies" 2> "$D/errors"
  lines=("${(@f)$(logged)}") replies=("${(@f)$(<"$D/replies")}")
  for what in "${(@u)whats}"; do
    wrong=()
    for n in {1..$#asked}; do
      [[ $whats[n] == "$what" ]] || continue
      if [[ $wanted[n] == *… ]]; then [[ $lines[n] == "${wanted[n]%…}"* ]]; else [[ $lines[n] == "$wanted[n]" ]]; fi || wrong+=("logged \"$lines[n]\" instead of \"$wanted[n]\"")
      if [[ $wanted[n] == ERROR* ]]; then [[ $replies[n] == *'"isError":true'* ]]; else [[ $replies[n] == *'"type":"image"'* ]]; fi || wrong+=("replied ${replies[n][1,200]}")
    done
    check "$what" $wrong
  done
  check "the server had no trouble" "$(<"$D/errors")" "$(is $#replies $#asked)" "$(is $#lines $#asked)"
}

# ---------------------------------------------------------------- the parts

make_believe() { FREEFALL_STOP_FILE=/make-believe/run/STOP FREEFALL_LISTENING_FILE=/make-believe/listening $mac $1 "$2" "$WORK"; }
actions_part()   { make_believe actions "$SERVER"; }
stops_part()     { make_believe stops "$SERVER"; }
speaking_part()  { make_believe speaking "$SERVER"; }
questions_part() { make_believe questions "$SERVER"; }
done_part()      { make_believe done "$SERVER"; }
watcher_part()   { make_believe watcher "$WATCHER"; }

protocol_part() (
  fresh protocol
  { print -rl -- '{"jsonrpc":"2.0","id":"first","method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}' \
      '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' '' '{"jsonrpc":"2.0","id":3,"method":"ping"}' \
      '{"jsonrpc":"2.0","id":4,"method":"no/such/method"}' 'this is not JSON' '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"no_such_tool","arguments":{}}}' \
      '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"click"}}' '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"ask_user","arguments":{"question":"Send it?"}}}'
    print -rn -- '{"jsonrpc":"2.0","id":8,'; sleep 0.2; print -r -- '"method":"ping"}'
  } | $server > "$D/replies" 2> "$D/errors"
  code=$pipestatus[2] replies=("${(@f)$(<"$D/replies")}")
  check "MCP: the server introduces itself" "$(has "$replies[1]" '"id":"first"')" "$(has "$replies[1]" '"protocolVersion":"2025-06-18"')" "$(has "$replies[1]" '"name":"freefall-mac"')"
  names=(screenshot zoom click move_mouse drag scroll type_text press_key open_app open_url wait ask_user)
  check "MCP: it lists its 12 tools" "$(is "$(grep -o '"name":"[a-z_]*","description"' <<< "$replies[2]" | cut -d'"' -f4 | tr '\n' ' ')" "$names ")" "$(is "$(grep -o '"inputSchema":{"type":"object"' <<< "$replies[2]" | grep -c .)" 12)"
  check "MCP: ping, also in two pieces" "$(is "$replies[3]" '{"jsonrpc":"2.0","id":3,"result":{}}')" "$(is "$replies[9]" '{"jsonrpc":"2.0","id":8,"result":{}}')"
  check "MCP: errors for an unknown method, a broken line, an unknown tool and missing arguments" "$(has "$replies[4]" '"id":4,"error":{"code":-32601')" \
    "$(has "$replies[5]" '"id":null,"error":{"code":-32700')" "$(has "$replies[6]" 'Unknown tool: no_such_tool"}],"isError":true')" "$(has "$replies[7]" 'x must be a number"}],"isError":true')"
  check "MCP: a question and its answer" "$(has "$replies[8]" 'The user answered: fine')" "$(is "$(logged | tail -n 2)" $'ASK Send it?\nANSWER fine')"
  check "MCP: one reply to each request, no complaints, and it ends with its input" "$(is $#replies 9)" "$(<"$D/errors")" "$(is $code 0)"
)

looking_part() (
  fresh looking
  { call screenshot
    call zoom '{"x":0,"y":0,"width":200,"height":120}'
    call zoom "{\"x\":$(( SW / 2 - 100 )),\"y\":$(( SH / 2 )),\"width\":200,\"height\":120}"
    call zoom "{\"x\":$(( SW - 160 )),\"y\":$(( SH - 100 )),\"width\":160,\"height\":100}"
    call zoom "{\"x\":$(( SW * 2 / 3 )),\"y\":$(( SH * 2 / 3 )),\"width\":60,\"height\":60}"
  } > "$D/requests"
  $server < "$D/requests" > "$D/replies"
  $mac pictures "$D" "$WORK/screen.png"
  [[ -n $SHOT ]] && sed -n '1s/.*"data":"\([^"]*\)".*/\1/p' "$D/replies" | base64 -D > "$SHOT"
  check "looking leaves no files behind" "$(is "$(ls -A "$R")" "")"
)

positions_part() (
  fresh positions
  at() { print -r -- $(( int(floor($1 * 1.0 * W / SW + 0.5)) )),$(( int(floor($2 * 1.0 * H / SH + 0.5)) )); }   # in screen points
  x=$(( SW * 3 / 4 )) y=$(( SH * 5 / 8 )) right=$(( SW - 1 )) bottom=$(( SH - 1 ))
  what="positions in the screenshot lead to the right place on the screen"
  want $what click "{\"x\":$x,\"y\":$y}" "DRY click at ($x, $y) [screen $(at $x $y)]"
  want $what click "{\"x\":0,\"y\":$y,\"button\":\"right\"}" "DRY right-click at (0, $y) [screen $(at 0 $y)]"
  want $what move_mouse "{\"x\":$right,\"y\":$bottom}" "DRY move mouse to ($right, $bottom) [screen $(at $right $bottom)]"
  want $what drag "{\"from_x\":100,\"from_y\":120,\"to_x\":$x,\"to_y\":$y}" "DRY drag from (100, 120) to ($x, $y) [screen $(at 100 120) -> $(at $x $y)]"
  want $what scroll "{\"x\":$x,\"y\":$y,\"direction\":\"up\"}" "DRY scroll up x5 at ($x, $y) [screen $(at $x $y)]"
  what="the emergency corner is left alone, and the AI hears of it" note="(3 points away from the corner, which is the user's emergency stop)"
  want $what click '{"x":0,"y":0}' "DRY click at (0, 0) $note [screen 3,3]"
  want $what move_mouse '{"x":1,"y":1}' "DRY move mouse to (1, 1) $note [screen 3,3]"
  want $what drag "{\"from_x\":0,\"from_y\":1,\"to_x\":$x,\"to_y\":$y}" "DRY drag from (0, 1) $note to ($x, $y) [screen 3,3 -> $(at $x $y)]"
  want $what drag "{\"from_x\":$x,\"from_y\":$y,\"to_x\":1,\"to_y\":0}" "DRY drag from ($x, $y) to (1, 0) $note [screen $(at $x $y) -> 3,3]"
  want $what scroll '{"x":0,"y":0,"direction":"down"}' "DRY scroll down x5 at (0, 0) $note [screen 3,3]"
  what="positions outside the screenshot are refused, with a clear reason" size="The screenshot is ${SW}x$SH pixels: x goes from 0 to $right and y from 0 to $bottom."
  for p in "$SW 10" "10 $SH" "-1 10" "10 -1" "5000 5000"; do
    want $what click "{\"x\":${p% *},\"y\":${p#* }}" "ERROR click: (${p% *}, ${p#* }) is outside the screenshot, so nothing was done. $size"
  done
  want $what move_mouse "{\"x\":$SW,\"y\":0}" "ERROR move_mouse: ($SW, 0) is outside…"
  want $what drag "{\"from_x\":10,\"from_y\":10,\"to_x\":10,\"to_y\":$SH}" "ERROR drag: (10, $SH) is outside…"
  want $what scroll "{\"x\":-5,\"y\":10,\"direction\":\"down\"}" "ERROR scroll: (-5, 10) is outside…"
  want $what zoom "{\"x\":$SW,\"y\":0,\"width\":50,\"height\":50}" "ERROR zoom: ($SW, 0) is outside…"
  want $what zoom "{\"x\":$(( SW - 40 )),\"y\":0,\"width\":50,\"height\":50}" "ERROR zoom: The area at ($(( SW - 40 )), 0) of 50x50 reaches outside…"
  what="positions and sizes that make no sense are refused"
  want $what click '{"x":"here","y":5}' "ERROR click: x must be a number"
  want $what click '{"x":5}' "ERROR click: y must be a number"
  want $what zoom '{"x":5,"y":5,"width":0,"height":50}' "ERROR zoom: width and height must be more than 0"
  compare
)

keys_part() (
  fresh keys
  what='"+" and "plus" press Shift and ='
  for k in + plus shift++; do want $what press_key "{\"keys\":\"$k\"}" "DRY press $k [shift+=]"; done
  for k in cmd++ cmd+plus "cmd + +"; do want $what press_key "{\"keys\":\"$k\"}" "DRY press $k [cmd+shift+=]"; done
  what="other keys and shortcuts are understood"
  want $what press_key '{"keys":"="}' "DRY press = [=]"
  want $what press_key '{"keys":"cmd+shift+t"}' "DRY press cmd+shift+t [cmd+shift+t]"
  want $what press_key '{"keys":"Command + Esc"}' "DRY press Command + Esc [cmd+escape]"
  want $what press_key '{"keys":"down","repeat":3}' "DRY press down x3 [down]"
  what="unknown keys are refused"
  want $what press_key '{"keys":"cmd+banana"}' 'ERROR press_key: Unknown key "banana"…'
  want $what press_key '{"keys":"hyper+a"}' 'ERROR press_key: Unknown modifier "hyper"…'
  want $what press_key '{"keys":"cmd+"}' 'ERROR press_key: Unknown key ""…'
  want $what press_key '{"keys":""}' 'ERROR press_key: keys is empty'
  what="Cmd+Comma goes only to the app in front"
  for k in cmd+, "cmd + comma"; do want $what press_key "{\"keys\":\"$k\"}" "DRY press $k [cmd+,, only to process …"; done
  want $what press_key '{"keys":"cmd+shift+,"}' "DRY press cmd+shift+, [cmd+shift+,]"
  what="text, apps and links"
  want $what type_text '{"text":"SAVE10 ✓ é","press_return":true}' 'DRY type "SAVE10 ✓ é" and press Return'
  want $what type_text '{"text":""}' 'ERROR type_text: text is empty'
  want $what open_app '{"name":"Notes"}' "DRY open app Notes"
  want $what open_url '{"url":"https://example.com/?a=1&b=2"}' "DRY open https://example.com/?a=1&b=2"
  want $what open_url '{"url":"file:///etc/hosts"}' "ERROR open_url: open_url only opens http:// or https:// links"
  front() { lsappinfo info -only pid "$(lsappinfo front)" | sed -nE 's/.*pid"? *= *([0-9]+).*/\1/p'; }
  before=$(front); compare; after=$(front)
  got=(${(f)"$(logged | sed -n 's/.*only to process \([0-9]*\)\]$/\1/p')"})
  check "and that is the app that you have in front now" "$(is $#got 2)" ${${got:#($before|$after)}:+"got process $got, but in front is $before $after"}
)

# While the listening box is open. For the server that is a file with the ID of a process.
box() { fresh $1; export FREEFALL_LISTENING_FILE=$D/listening; print $2 > "$D/listening"; }
heard() { within 12 '[[ -s $R/actions.log ]]'; sleep 0.4; logged > "$D/meanwhile"; }   # the server has got the call and had time to act
waited() {   # waited NAME: nothing was done while the box was open, and then the click
  local lines=("${(@f)$(logged)}")
  check "$1" "$(is "$(<"$D/meanwhile")" "HOLD the user is speaking")" "$(is "$lines[1,2]" "HOLD the user is speaking GO")" "$(has "$lines[3]" "DRY click at (50, 50)")" "$(is $#lines 3)"
}
box_closes_part() (
  box box-closes $$
  { call click '{"x":50,"y":50}'; heard; rm -f "$D/listening"; } | $server > "$D/replies"
  waited "an action waits while the listening box is open, then goes on"
)
box_dies_part() (
  sleep 20 & process=$!
  box box-dies $process
  { call click '{"x":50,"y":50}'; heard; kill $process; } | $server > "$D/replies"
  waited "it also goes on when the box has ended without tidying up"
)
box_stop_part() (
  box box-stop $$
  { call click '{"x":50,"y":50}'; heard; print -rn -- "Esc held down" > "$R/STOP"; } | $server > "$D/replies"
  check "a stop works while the box is open, and then nothing is done" "$(is "$(<"$D/meanwhile")" "HOLD the user is speaking")" "$(is "$(logged)" "HOLD the user is speaking")" \
    "$(has "$(<"$D/replies")" 'EMERGENCY STOP (Esc held down)')"
)
box_looking_part() (
  box box-looking $$
  { call screenshot; call zoom '{"x":0,"y":0,"width":100,"height":60}'; call wait '{"seconds":0.2}'
    within 12 '(( $(grep -c image/jpeg "$D/replies") == 2 )) && grep -qE "Waited 0.2s|image/jpeg.*image/jpeg.*image/jpeg" "$D/replies"'; print -r -- "$(grep -c image/jpeg "$D/replies") $(grep -c "Waited 0.2" "$D/replies")" > "$D/meanwhile"; rm -f "$D/listening"; } | $server > "$D/replies"
  check "looking and waiting go on while the box is open" "$(is "$(<"$D/meanwhile")" "2 1")"
)

ended_part() (   # the launcher ends the server after every task
  fresh ended; mkfifo "$D/in"
  $server < "$D/in" > "$D/replies" 2> "$D/errors" & pid=$!
  exec 3> "$D/in"
  call click '{"x":50,"y":50}' >&3
  within 12 '[[ -s $D/replies ]]'
  kill $pid; wait $pid 2>/dev/null
  own=${$(getconf DARWIN_USER_TEMP_DIR)%/}/freefall-$pid   # older versions had a folder there
  check "ending the server leaves no files behind" "$(is "$(ls -A "$R")" actions.log)" "$(ls -d "$own" 2>/dev/null)"
  [[ -d $own ]] && rmdir "$own"
  true
)

watching_part() (   # the real watcher, with a stand-in for the launcher
  D=$WORK/watching; mkdir -p "$D"
  sleep 20 & launcher=$!
  $limited osascript -l JavaScript "$WATCHER" "$D/STOP" $launcher < /dev/null > "$D/out" 2>&1 & watcher=$!
  sleep 1.4; early=$(cat "$D/STOP" 2>/dev/null)
  kill $launcher
  within 12 '[[ -e $D/STOP ]]'; within 2 '! kill -0 $watcher 2>/dev/null'
  check "watcher: when Freefall is gone, it stops the AI and leaves" ${early:+"stopped before that: $early"} \
    "$(is "$(cat "$D/STOP" 2>/dev/null)" "Freefall itself has ended")" "$(kill -0 $watcher 2>/dev/null && print "it is still there")"
)

killed_part() (   # a real kill in the middle of a make-believe drag
  D=$WORK/killed; mkdir -p "$D"
  make_believe killed "$SERVER" > "$D/events" 2>&1 &
  within 12 'grep -q drag "$D/events"'
  kill $(pgrep -f "$WORK/mac.js killed"); wait; events=$(<"$D/events")
  check "a kill in the middle of a drag comes through when the button is up" "$(is "$(grep -oE '^left (down|up)' <<< $events | tr '\n' ' ')" "left down left up ")"
)

# ---------------------------------------------------------------- run them

began=$EPOCHREALTIME
osascript -l JavaScript "$HERE/make-fake-screen.js" "$WORK/screen.png" > /dev/null &
lines=("${(@f)$(FREEFALL_DRY_RUN=1 FREEFALL_AUTO_ANSWER=fine make_believe dry-run "$SERVER" 2>&1)}")
wait
if [[ $lines[1] != ok* || $lines[-1] != "screen "* || ! -s $WORK/screen.png ]]; then
  print -rl -- $lines "FAIL  the other checks didn't run, because the server's dry-run mode isn't safe"
  exit 1
fi
print -r -- $lines[1]
read -r _ W H <<< "$lines[-1]"                                          # the size of the real screen in points,
k=$(( W * 800 > H * 1280 ? 1280.0 / W : 800.0 / H )); (( k > 1 )) && k=1   # and of the screenshots in pixels
SW=$(( int(floor(W * k + 0.5)) )) SH=$(( int(floor(H * k + 0.5)) ))

parts=(actions stops speaking questions done watcher protocol looking positions keys box_closes box_dies box_stop box_looking ended watching killed)
for part in $parts; do
  while running=(${(M)jobstates:#running*}); (( $#running >= 3 )); do sleep 0.02; done   # three at a time, so that you can go on working
  { ${part}_part && print "the end"; } > "$WORK/$part.result" 2>&1 &
done
wait
for part in $parts; do
  lines=("${(@f)$(<"$WORK/$part.result")}")
  [[ $lines[-1] == "the end" ]] && lines[-1]=() || lines+=("FAIL  this part didn't get to its end")
  print -rl -- "[$part]" $lines
  all+=($lines)
done
checks=(${(M)all:#(ok|FAIL)  *}) failed=(${(M)all:#FAIL  *})
seconds=$(printf %.1f $(( EPOCHREALTIME - began )))
if (( $#failed )); then print "FAIL: $#failed of $(( $#checks + 1 )) checks, in $seconds seconds"; exit 1; fi
print "PASS: $(( $#checks + 1 )) checks in $seconds seconds"
