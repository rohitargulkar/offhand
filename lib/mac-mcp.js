// Freefall Mac tools: an MCP server (JSON-RPC 2.0 over stdin/stdout) that lets an AI
// agent see this Mac's screen and use its mouse and keyboard.
//
// It runs on the JavaScript engine built into macOS (JXA), so nothing needs installing:
//   osascript -l JavaScript mac-mcp.js --serve [tag]   serve MCP over stdio (tag is ignored;
//                                                       it only labels the process)
//   osascript -l JavaScript mac-mcp.js --check         one-line permission check
//   osascript -l JavaScript mac-mcp.js --doctor        permission check that also asks macOS to prompt
//
// The app you launch it from (Terminal, iTerm, ...) needs two macOS permissions:
//   Screen & System Audio Recording (to see) and System & App Protection Override,
//   called Accessibility on older macOS (to click and type).
//
// Optional environment:
//   FREEFALL_STOP_FILE    when this file exists, every action is refused (emergency stop)
//   FREEFALL_MAX_W/_H     largest screenshot sent to the model, in pixels (default 1280x800)
//   FREEFALL_SETTLE       seconds to wait after an action before the follow-up screenshot (0.6)
//   FREEFALL_LOG          append one line per action to this file
//   FREEFALL_DRY_RUN=1    log actions instead of performing them (testing)
//   FREEFALL_FAKE_SCREEN  use this image instead of capturing the screen (testing)
//   FREEFALL_AUTO_ANSWER  in dry-run mode, answer ask_user with this text instead of a dialog

ObjC.import('Foundation');
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
ObjC.import('ApplicationServices');

var VERSION = '1.0.0';
var UTF8 = $.NSUTF8StringEncoding;
var FM = $.NSFileManager.defaultManager;
var ENV = $.NSProcessInfo.processInfo.environment;

function env(name, fallback) {
  var v = ObjC.unwrap(ENV.objectForKey(name));
  return v === undefined || v === null || v === '' ? fallback : String(v);
}

var CFG = {
  stopFile: env('FREEFALL_STOP_FILE', ''),
  maxW: Number(env('FREEFALL_MAX_W', '1280')),
  maxH: Number(env('FREEFALL_MAX_H', '800')),
  settle: Number(env('FREEFALL_SETTLE', '0.6')),
  log: env('FREEFALL_LOG', ''),
  dryRun: env('FREEFALL_DRY_RUN', '') === '1',
  fakeScreen: env('FREEFALL_FAKE_SCREEN', ''),
  autoAnswer: env('FREEFALL_AUTO_ANSWER', '')
};

var TMP = ObjC.unwrap($.NSTemporaryDirectory()) + 'freefall-' + Number($.NSProcessInfo.processInfo.processIdentifier);
FM.createDirectoryAtPathWithIntermediateDirectoriesAttributesError($(TMP), true, $(), null);

// ---------------------------------------------------------------- helpers
// Note: JXA returns 64-bit integers from Objective-C as strings, so wrap them in Number().

function str(data) {
  if (!data || data.isNil()) return '';
  var s = $.NSString.alloc.initWithDataEncoding(data, UTF8);
  return s.isNil() ? '' : s.js;
}
function exists(path) { return !!path && FM.fileExistsAtPath($(path)); }
function remove(path) { if (exists(path)) FM.removeItemAtPathError($(path), null); }
function writeText(path, text) { $(text).writeToFileAtomicallyEncodingError($(path), true, UTF8, null); }
function readText(path) {
  var s = $.NSString.stringWithContentsOfFileEncodingError($(path), UTF8, null);
  return s.isNil() ? '' : s.js;
}
function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
function num(v, name) {
  var n = Number(v);
  if (v === undefined || v === null || v === '' || !isFinite(n)) throw new Error(name + ' must be a number');
  return n;
}

// Run a program without a shell; returns {code, out, err}.
function exec(path, args) {
  var task = $.NSTask.alloc.init;
  task.executableURL = $.NSURL.fileURLWithPath($(path));
  task.arguments = $(args.map(String));
  var out = $.NSPipe.pipe, err = $.NSPipe.pipe;
  task.standardOutput = out;
  task.standardError = err;
  task.standardInput = $.NSFileHandle.fileHandleWithNullDevice; // never share our JSON-RPC stdin
  if (!task.launchAndReturnError(null)) throw new Error('Could not run ' + path);
  var o = str(out.fileHandleForReading.readDataToEndOfFile);
  var e = str(err.fileHandleForReading.readDataToEndOfFile);
  task.waitUntilExit;
  return { code: Number(task.terminationStatus), out: o.trim(), err: e.trim() };
}

function log(line) {
  if (!CFG.log) return;
  var data = $(new Date().toISOString() + ' ' + line + '\n').dataUsingEncoding(UTF8);
  if (!exists(CFG.log)) FM.createFileAtPathContentsAttributes($(CFG.log), $.NSData.data, $());
  var h = $.NSFileHandle.fileHandleForWritingAtPath($(CFG.log));
  if (h.isNil()) return;
  h.seekToEndOfFile;
  h.writeData(data);
  h.closeFile;
}

function textResult(text) { return { content: [{ type: 'text', text: text }] }; }
function errorResult(text) { return { content: [{ type: 'text', text: text }], isError: true }; }

// ---------------------------------------------------------------- screen geometry
// Screen positions are in points (what CGEvent uses), origin top-left of the main display.
// The model works in screenshot pixels; these convert between the two.

function screen() {
  var f = $.NSScreen.screens.objectAtIndex(0).frame;
  return { w: Number(f.size.width), h: Number(f.size.height) };
}
function shotSize() {
  var s = screen(), k = Math.min(CFG.maxW / s.w, CFG.maxH / s.h, 1);
  return { w: Math.round(s.w * k), h: Math.round(s.h * k) };
}
function toScreen(x, y) {
  var s = screen(), i = shotSize();
  return { x: clamp(num(x, 'x') * s.w / i.w, 0, s.w - 1), y: clamp(num(y, 'y') * s.h / i.h, 0, s.h - 1) };
}
function toShot(p) {
  var s = screen(), i = shotSize();
  return { x: Math.round(p.x * i.w / s.w), y: Math.round(p.y * i.h / s.h) };
}
function mousePos() {
  var p = $.CGEventGetLocation($.CGEventCreate($()));
  return { x: Number(p.x), y: Number(p.y) };
}
// The owner of the frontmost normal window. (NSWorkspace.frontmostApplication goes stale in
// a process that never runs its event loop, which is what this server is.)
function frontApp() {
  try {
    var list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0)); // on-screen, no desktop
    for (var i = 0, n = Number(list.count); i < n; i++) {
      var w = list.objectAtIndex(i);
      if (Number(ObjC.unwrap(w.objectForKey('kCGWindowLayer'))) === 0) {
        return ObjC.unwrap(w.objectForKey('kCGWindowOwnerName')) || 'unknown';
      }
    }
  } catch (e) { /* fall through */ }
  return 'unknown';
}

// ---------------------------------------------------------------- seeing

var SCREEN_HELP = 'Screen capture failed. Give the app you run Freefall from (e.g. Terminal) the ' +
  'Screen Recording permission: System Settings > Privacy & Security > Screen & System Audio ' +
  'Recording, turn it on, then quit and reopen that app.';

function imageSize(path) {
  var r = exec('/usr/bin/sips', ['-g', 'pixelWidth', '-g', 'pixelHeight', path]);
  var w = /pixelWidth:\s*(\d+)/.exec(r.out), h = /pixelHeight:\s*(\d+)/.exec(r.out);
  if (!w || !h) throw new Error('Could not read the size of ' + path);
  return { w: Number(w[1]), h: Number(h[1]) };
}

// Capture the main display, or a region of it in screen points, scaled to outW x outH.
// Returns base64 JPEG.
function capture(region, outW, outH) {
  var id = Date.now() + '-' + Math.floor(Math.random() * 1e6);
  var raw = TMP + '/raw-' + id + '.jpg', out = TMP + '/shot-' + id + '.jpg';
  try {
    if (CFG.fakeScreen) {
      if (!region) {
        raw = CFG.fakeScreen;
      } else {
        var f = imageSize(CFG.fakeScreen), s = screen(), kx = f.w / s.w, ky = f.h / s.h;
        exec('/usr/bin/sips', ['-c', Math.round(region.h * ky), Math.round(region.w * kx),
          '--cropOffset', Math.round(region.y * ky), Math.round(region.x * kx), CFG.fakeScreen, '--out', raw]);
      }
    } else {
      var args = ['-x', '-t', 'jpg'];
      if (region) args.push('-R' + [region.x, region.y, region.w, region.h].map(Math.round).join(','));
      else args.push('-m', '-C');
      args.push(raw);
      var r = exec('/usr/sbin/screencapture', args);
      if (r.code !== 0 || !exists(raw)) throw new Error(SCREEN_HELP + (r.err ? ' [' + r.err + ']' : ''));
    }
    var z = exec('/usr/bin/sips', ['-z', outH, outW, '-s', 'format', 'jpeg', '-s', 'formatOptions', '70', raw, '--out', out]);
    if (z.code !== 0 || !exists(out)) throw new Error('Could not resize the screenshot: ' + z.err);
    return $.NSData.dataWithContentsOfFile($(out)).base64EncodedStringWithOptions(0).js;
  } finally {
    if (raw !== CFG.fakeScreen) remove(raw);
    remove(out);
  }
}

function screenshotResult(note) {
  var size = shotSize();
  var b64 = capture(null, size.w, size.h);
  var m = toShot(mousePos());
  var text = (note ? note + '\n' : '') + 'Screenshot is ' + size.w + 'x' + size.h +
    ' pixels; give x/y in this pixel space. Front app: ' + frontApp() + '. Mouse at (' + m.x + ', ' + m.y + ').';
  return { content: [{ type: 'text', text: text }, { type: 'image', data: b64, mimeType: 'image/jpeg' }] };
}

// ---------------------------------------------------------------- emergency stop

var stopped = '';
function requestStop(reason) {
  stopped = reason;
  if (CFG.stopFile) writeText(CFG.stopFile, reason);
  log('STOP ' + reason);
}
function checkStop() {
  if (stopped) return stopped;
  if (CFG.stopFile && exists(CFG.stopFile)) { stopped = readText(CFG.stopFile).trim() || 'stop requested'; return stopped; }
  var p = mousePos();
  if (p.x <= 2 && p.y <= 2) requestStop('mouse moved to the top-left corner');
  return stopped;
}
function stopResult() {
  return errorResult('EMERGENCY STOP (' + stopped + '): the user stopped this task. ' +
    'Do not call any more tools. Reply only: Stopped.');
}

// Every action goes through here: refuse if stopped, log it, do it, let the UI settle,
// then return a fresh screenshot so the model sees the result without another call.
function act(desc, perform, settle, points) {
  if (checkStop()) return stopResult();
  var where = points ? ' [screen ' + points.map(function (p) { return Math.round(p.x) + ',' + Math.round(p.y); }).join(' -> ') + ']' : '';
  log((CFG.dryRun ? 'DRY ' : 'DO  ') + desc + where);
  if (!CFG.dryRun) {
    perform();
    delay(settle === undefined ? CFG.settle : settle);
  }
  return screenshotResult('Done: ' + desc + '.');
}

// ---------------------------------------------------------------- mouse

var EV = { move: 5, ldown: 1, lup: 2, rdown: 3, rup: 4, ldrag: 6, odown: 25, oup: 26 };

function post(ev) { $.CGEventPost(0 /* kCGHIDEventTap */, ev); }
function mouseEvent(type, p, button, clickState, flags) {
  var ev = $.CGEventCreateMouseEvent($(), type, { x: p.x, y: p.y }, button);
  if (clickState) $.CGEventSetIntegerValueField(ev, 1 /* kCGMouseEventClickState */, clickState);
  if (flags) $.CGEventSetFlags(ev, flags);
  return ev;
}
function moveTo(p) { post(mouseEvent(EV.move, p, 0)); }
function clickAt(p, button, count, flags) {
  var b = button === 'right' ? [EV.rdown, EV.rup, 1] : button === 'middle' ? [EV.odown, EV.oup, 2] : [EV.ldown, EV.lup, 0];
  moveTo(p);
  delay(0.06);
  for (var i = 1; i <= count; i++) {
    post(mouseEvent(b[0], p, b[2], i, flags));
    delay(0.02);
    post(mouseEvent(b[1], p, b[2], i, flags));
    if (i < count) delay(0.05);
  }
}
function dragTo(a, b) {
  moveTo(a);
  delay(0.06);
  post(mouseEvent(EV.ldown, a, 0, 1));
  delay(0.08);
  for (var i = 1; i <= 24; i++) {
    var t = i / 24;
    post(mouseEvent(EV.ldrag, { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }, 0));
    delay(0.012);
  }
  delay(0.05);
  post(mouseEvent(EV.lup, b, 0, 1));
}
function scrollAt(p, dx, dy, notches) {
  moveTo(p);
  delay(0.05);
  for (var i = 0; i < notches; i++) {
    post($.CGEventCreateScrollWheelEvent2($(), 0 /* pixels */, 2, dy, dx, 0));
    delay(0.02);
  }
}

// ---------------------------------------------------------------- keyboard (US layout key codes)

var KEY = {
  a: 0, s: 1, d: 2, f: 3, h: 4, g: 5, z: 6, x: 7, c: 8, v: 9, b: 11, q: 12, w: 13, e: 14, r: 15,
  y: 16, t: 17, '1': 18, '2': 19, '3': 20, '4': 21, '6': 22, '5': 23, '=': 24, '9': 25, '7': 26,
  '-': 27, '8': 28, '0': 29, ']': 30, o: 31, u: 32, '[': 33, i: 34, p: 35, l: 37, j: 38, "'": 39,
  k: 40, ';': 41, '\\': 42, ',': 43, '/': 44, n: 45, m: 46, '.': 47, '`': 50,
  return: 36, tab: 48, space: 49, delete: 51, escape: 53, forwarddelete: 117, home: 115, end: 119,
  pageup: 116, pagedown: 121, left: 123, right: 124, down: 125, up: 126,
  f1: 122, f2: 120, f3: 99, f4: 118, f5: 96, f6: 97, f7: 98, f8: 100, f9: 101, f10: 109, f11: 103, f12: 111
};
var KEY_ALIAS = {
  enter: 'return', ret: 'return', esc: 'escape', backspace: 'delete', del: 'delete', spacebar: 'space',
  arrowleft: 'left', arrowright: 'right', arrowup: 'up', arrowdown: 'down', page_up: 'pageup', page_down: 'pagedown',
  plus: '=', equals: '=', minus: '-', comma: ',', period: '.', dot: '.', slash: '/', backslash: '\\', semicolon: ';',
  quote: "'", backtick: '`', grave: '`', leftbracket: '[', rightbracket: ']'
};
var MOD = { cmd: [55, 0x100000], shift: [56, 0x20000], option: [58, 0x80000], ctrl: [59, 0x40000], fn: [63, 0x800000] };
var MOD_ALIAS = { command: 'cmd', meta: 'cmd', super: 'cmd', win: 'cmd', opt: 'option', alt: 'option', control: 'ctrl' };

function parseCombo(combo) {
  var s = String(combo || '').toLowerCase().replace(/\s+/g, '');
  if (!s) throw new Error('keys is empty');
  var parts = s.split('+'), name = parts.pop();
  name = KEY_ALIAS[name] || name;
  if (!(name in KEY)) {
    throw new Error('Unknown key "' + name + '". Use return, tab, escape, space, delete, up/down/left/right, ' +
      'home, end, pageup, pagedown, f1-f12, a-z, 0-9 or punctuation, joined to modifiers with +, e.g. "cmd+shift+t". ' +
      'To enter text, use type_text instead.');
  }
  var mods = parts.filter(Boolean).map(function (m) {
    m = MOD_ALIAS[m] || m;
    if (!MOD[m]) throw new Error('Unknown modifier "' + m + '". Use cmd, shift, option, ctrl or fn.');
    return MOD[m];
  });
  return { code: KEY[name], mods: mods };
}
function keyEvent(code, down, flags) {
  var ev = $.CGEventCreateKeyboardEvent($(), code, down);
  $.CGEventSetFlags(ev, flags);
  post(ev);
}
function pressCombo(c) {
  var flags = 0;
  c.mods.forEach(function (m) { flags |= m[1]; keyEvent(m[0], true, flags); delay(0.01); });
  keyEvent(c.code, true, flags);
  delay(0.02);
  keyEvent(c.code, false, flags);
  c.mods.slice().reverse().forEach(function (m) { flags &= ~m[1]; delay(0.01); keyEvent(m[0], false, flags); });
}

// Typing pastes through the clipboard (fast, any language or emoji), then puts back
// whatever the clipboard held before.
function snapshotClipboard(pb) {
  var saved = [], items = pb.pasteboardItems;
  if (!items || items.isNil()) return saved;
  for (var i = 0, n = Number(items.count); i < n; i++) {
    var item = items.objectAtIndex(i), copy = $.NSPasteboardItem.alloc.init, types = item.types;
    for (var j = 0, m = Number(types.count); j < m; j++) {
      var t = types.objectAtIndex(j), d = item.dataForType(t);
      if (!d.isNil()) copy.setDataForType(d, t);
    }
    saved.push(copy);
  }
  return saved;
}
function restoreClipboard(pb, saved) {
  pb.clearContents;
  if (saved.length) pb.writeObjects($(saved));
}
function pasteText(text) {
  var pb = $.NSPasteboard.generalPasteboard, saved = snapshotClipboard(pb);
  pb.clearContents;
  pb.setStringForType($(text), $.NSPasteboardTypeString);
  delay(0.05);
  pressCombo(parseCombo('cmd+v'));
  delay(0.45); // let the app read the clipboard before restoring it
  restoreClipboard(pb, saved);
}
function keystrokeText(text) { Application('System Events').keystroke(text); }

// ---------------------------------------------------------------- other actions

function openApp(name) {
  var r = exec('/usr/bin/open', ['-a', String(name)]);
  if (r.code !== 0) {
    throw new Error('Could not open an app named "' + name + '". ' + r.err +
      ' Check the exact name, or use Spotlight: press_key "cmd+space", then type_text the name and press_key "return".');
  }
}
function openUrl(url) {
  if (!/^https?:\/\//i.test(url)) throw new Error('open_url only opens http:// or https:// links');
  var r = exec('/usr/bin/open', [url]);
  if (r.code !== 0) throw new Error('Could not open ' + url + ': ' + r.err);
}

function askUser(question) {
  if (checkStop()) return stopResult();
  log('ASK ' + question);
  if (CFG.dryRun && CFG.autoAnswer) return textResult('The user answered: ' + CFG.autoAnswer);
  var app = Application.currentApplication();
  app.includeStandardAdditions = true;
  try {
    app.activate();
    var r = app.displayDialog(String(question), {
      withTitle: 'Freefall needs you', defaultAnswer: '', buttons: ['Stop task', 'No', 'Yes'],
      defaultButton: 'Yes', cancelButton: 'Stop task', withIcon: 'note', givingUpAfter: 900
    });
    if (r.gaveUp) return textResult('No answer after 15 minutes. Treat it as No and stop.');
    var answer = 'The user clicked "' + r.buttonReturned + '"' +
      (r.textReturned ? ' and typed: ' + r.textReturned : '') + '.';
    log('ANSWER ' + answer);
    return textResult(answer + ' (The question dialog may have taken focus: take a screenshot before continuing.)');
  } catch (e) {
    requestStop('user clicked Stop task');
    return stopResult();
  }
}

// ---------------------------------------------------------------- tools

var XY = { x: { type: 'number', description: 'x in screenshot pixels' }, y: { type: 'number', description: 'y in screenshot pixels' } };

var TOOLS = [
  {
    name: 'screenshot',
    description: 'Look at the screen. Returns a screenshot plus the front app and mouse position. Every other ' +
      'tool takes x/y in this screenshot\'s pixel space, and every action already returns a fresh screenshot, ' +
      'so you only need this to look before your first action or after waiting.',
    inputSchema: { type: 'object', properties: {} },
    run: function () { return checkStop() ? stopResult() : screenshotResult(''); }
  },
  {
    name: 'zoom',
    description: 'See a region of the screen magnified, to read small text or find small targets. x, y, width, ' +
      'height are in full-screenshot pixels. Keep clicking with full-screenshot coordinates, not this image\'s.',
    inputSchema: {
      type: 'object',
      properties: { x: XY.x, y: XY.y, width: { type: 'number' }, height: { type: 'number' } },
      required: ['x', 'y', 'width', 'height']
    },
    run: function (a) {
      if (checkStop()) return stopResult();
      var tl = toScreen(a.x, a.y), br = toScreen(num(a.x, 'x') + num(a.width, 'width'), num(a.y, 'y') + num(a.height, 'height'));
      var region = { x: tl.x, y: tl.y, w: Math.max(8, br.x - tl.x), h: Math.max(8, br.y - tl.y) };
      var k = Math.min(CFG.maxW / region.w, CFG.maxH / region.h, 2);
      var ow = Math.max(16, Math.round(region.w * k)), oh = Math.max(16, Math.round(region.h * k));
      var b64 = capture(region, ow, oh);
      return {
        content: [
          { type: 'text', text: 'Zoomed view of (' + a.x + ', ' + a.y + ') size ' + a.width + 'x' + a.height +
            ' in screenshot pixels. Use full-screenshot coordinates for actions, not this image\'s.' },
          { type: 'image', data: b64, mimeType: 'image/jpeg' }
        ]
      };
    }
  },
  {
    name: 'click',
    description: 'Move the mouse to (x, y) and click. clicks: 2 for a double-click. button: "right" for a ' +
      'context menu. modifiers: e.g. ["cmd"] for cmd-click.',
    inputSchema: {
      type: 'object',
      properties: {
        x: XY.x, y: XY.y,
        button: { type: 'string', enum: ['left', 'right', 'middle'] },
        clicks: { type: 'integer', minimum: 1, maximum: 3 },
        modifiers: { type: 'array', items: { type: 'string', enum: ['cmd', 'shift', 'option', 'ctrl'] } }
      },
      required: ['x', 'y']
    },
    run: function (a) {
      var p = toScreen(a.x, a.y), button = a.button || 'left', n = clamp(Math.round(Number(a.clicks) || 1), 1, 3);
      var flags = 0;
      (a.modifiers || []).forEach(function (m) { var k = MOD[MOD_ALIAS[m] || m]; if (!k) throw new Error('Unknown modifier ' + m); flags |= k[1]; });
      var what = (n === 2 ? 'double-' : n === 3 ? 'triple-' : '') + (button === 'left' ? '' : button + '-') + 'click';
      var mods = (a.modifiers || []).length ? ' with ' + a.modifiers.join('+') : '';
      return act(what + ' at (' + a.x + ', ' + a.y + ')' + mods, function () { clickAt(p, button, n, flags); }, undefined, [p]);
    }
  },
  {
    name: 'move_mouse',
    description: 'Move the mouse to (x, y) without clicking, e.g. to reveal a hover menu or tooltip.',
    inputSchema: { type: 'object', properties: { x: XY.x, y: XY.y }, required: ['x', 'y'] },
    run: function (a) {
      var p = toScreen(a.x, a.y);
      return act('move mouse to (' + a.x + ', ' + a.y + ')', function () { moveTo(p); }, 0.35, [p]);
    }
  },
  {
    name: 'drag',
    description: 'Press the mouse at (from_x, from_y), drag to (to_x, to_y), release. For sliders, moving ' +
      'files, selecting text, resizing.',
    inputSchema: {
      type: 'object',
      properties: { from_x: { type: 'number' }, from_y: { type: 'number' }, to_x: { type: 'number' }, to_y: { type: 'number' } },
      required: ['from_x', 'from_y', 'to_x', 'to_y']
    },
    run: function (a) {
      var p = toScreen(a.from_x, a.from_y), q = toScreen(a.to_x, a.to_y);
      return act('drag from (' + a.from_x + ', ' + a.from_y + ') to (' + a.to_x + ', ' + a.to_y + ')',
        function () { dragTo(p, q); }, undefined, [p, q]);
    }
  },
  {
    name: 'scroll',
    description: 'Scroll the view under (x, y). amount is in notches (default 5, about 100 pixels each).',
    inputSchema: {
      type: 'object',
      properties: {
        x: XY.x, y: XY.y,
        direction: { type: 'string', enum: ['up', 'down', 'left', 'right'] },
        amount: { type: 'integer', minimum: 1, maximum: 30 }
      },
      required: ['direction']
    },
    run: function (a) {
      var size = shotSize();
      var x = a.x === undefined ? size.w / 2 : a.x, y = a.y === undefined ? size.h / 2 : a.y;
      var p = toScreen(x, y), n = clamp(Math.round(Number(a.amount) || 5), 1, 30), d = String(a.direction);
      var dx = d === 'left' ? 100 : d === 'right' ? -100 : 0, dy = d === 'up' ? 100 : d === 'down' ? -100 : 0;
      if (!dx && !dy) throw new Error('direction must be up, down, left or right');
      return act('scroll ' + d + ' x' + n + ' at (' + Math.round(x) + ', ' + Math.round(y) + ')',
        function () { scrollAt(p, dx, dy, n); }, 0.4, [p]);
    }
  },
  {
    name: 'type_text',
    description: 'Type text into the focused field (click the field first). Works with any language and emoji. ' +
      'Set press_return to press Return afterwards. If a field refuses pasted text, set method to "keys".',
    inputSchema: {
      type: 'object',
      properties: {
        text: { type: 'string' },
        press_return: { type: 'boolean' },
        method: { type: 'string', enum: ['paste', 'keys'] }
      },
      required: ['text']
    },
    run: function (a) {
      var text = String(a.text === undefined ? '' : a.text);
      if (!text) throw new Error('text is empty');
      var shown = text.length > 60 ? text.slice(0, 57) + '...' : text;
      return act('type "' + shown + '"' + (a.press_return ? ' and press Return' : ''), function () {
        if (a.method === 'keys') keystrokeText(text); else pasteText(text);
        if (a.press_return) { delay(0.05); pressCombo(parseCombo('return')); }
      }, 0.4);
    }
  },
  {
    name: 'press_key',
    description: 'Press a key or shortcut, e.g. "return", "escape", "tab", "down", "cmd+t", "cmd+shift+t", ' +
      '"cmd+space" (Spotlight), "cmd+l" (browser address bar), "cmd+w". repeat presses it several times.',
    inputSchema: {
      type: 'object',
      properties: { keys: { type: 'string' }, repeat: { type: 'integer', minimum: 1, maximum: 50 } },
      required: ['keys']
    },
    run: function (a) {
      var combo = parseCombo(a.keys), n = clamp(Math.round(Number(a.repeat) || 1), 1, 50);
      return act('press ' + a.keys + (n > 1 ? ' x' + n : ''), function () {
        for (var i = 0; i < n; i++) { pressCombo(combo); if (i < n - 1) delay(0.04); }
      }, 0.5);
    }
  },
  {
    name: 'open_app',
    description: 'Open (or switch to) an app by name, e.g. "Safari", "Notes", "Calendar", "System Settings". ' +
      'Faster and more reliable than finding it with the mouse.',
    inputSchema: { type: 'object', properties: { name: { type: 'string' } }, required: ['name'] },
    run: function (a) {
      var name = String(a.name || '').trim();
      if (!name) throw new Error('name is empty');
      return act('open app ' + name, function () { openApp(name); }, 1.5);
    }
  },
  {
    name: 'open_url',
    description: 'Open an http(s) link in the default browser.',
    inputSchema: { type: 'object', properties: { url: { type: 'string' } }, required: ['url'] },
    run: function (a) {
      var url = String(a.url || '').trim();
      if (!/^https?:\/\//i.test(url)) throw new Error('open_url only opens http:// or https:// links');
      return act('open ' + url, function () { openUrl(url); }, 2.0);
    }
  },
  {
    name: 'wait',
    description: 'Wait for something to load (0.2 to 30 seconds), then return a screenshot.',
    inputSchema: { type: 'object', properties: { seconds: { type: 'number' } }, required: ['seconds'] },
    run: function (a) {
      var s = clamp(Number(a.seconds) || 1, 0.2, 30);
      if (checkStop()) return stopResult();
      delay(s);
      return checkStop() ? stopResult() : screenshotResult('Waited ' + s + 's.');
    }
  },
  {
    name: 'ask_user',
    description: 'Ask the human a question in a dialog on their screen and wait for the answer (Yes / No / ' +
      'Stop task, plus optional typed text). Required before anything hard to undo: sending messages or ' +
      'email, posting, buying, deleting, submitting forms, changing settings. Also use it when you need ' +
      'the human to log in, solve a CAPTCHA, or choose between options.',
    inputSchema: { type: 'object', properties: { question: { type: 'string' } }, required: ['question'] },
    run: function (a) { return askUser(String(a.question || '').trim() || 'Continue?'); }
  }
];

var INSTRUCTIONS = 'Tools to see and operate this Mac. Coordinates are pixels in the latest full screenshot. ' +
  'Every action returns a fresh screenshot. Use ask_user before anything hard to undo. ' +
  'If a tool reports EMERGENCY STOP, stop immediately.';

function callTool(params) {
  var name = String(params.name || '');
  var tool = TOOLS.filter(function (t) { return t.name === name; })[0];
  if (!tool) return errorResult('Unknown tool: ' + name);
  try {
    return tool.run(params.arguments || {});
  } catch (e) {
    var msg = String((e && e.message) || e);
    log('ERROR ' + name + ': ' + msg);
    return errorResult(msg);
  }
}

// ---------------------------------------------------------------- MCP over stdio

var OUT = $.NSFileHandle.fileHandleWithStandardOutput;
function send(msg) { OUT.writeData($(JSON.stringify(msg) + '\n').dataUsingEncoding(UTF8)); }

function handle(msg) {
  if (!msg || typeof msg !== 'object' || !msg.method) return;      // responses: nothing to do
  if (msg.id === undefined || msg.id === null) return;              // notifications need no reply
  var result;
  try {
    switch (msg.method) {
      case 'initialize':
        result = {
          protocolVersion: (msg.params && msg.params.protocolVersion) || '2025-06-18',
          capabilities: { tools: { listChanged: false } },
          serverInfo: { name: 'freefall-mac', version: VERSION },
          instructions: INSTRUCTIONS
        };
        break;
      case 'ping': result = {}; break;
      case 'tools/list':
        result = { tools: TOOLS.map(function (t) { return { name: t.name, description: t.description, inputSchema: t.inputSchema }; }) };
        break;
      case 'tools/call': result = callTool(msg.params || {}); break;
      case 'resources/list': result = { resources: [] }; break;
      case 'resources/templates/list': result = { resourceTemplates: [] }; break;
      case 'prompts/list': result = { prompts: [] }; break;
      default:
        send({ jsonrpc: '2.0', id: msg.id, error: { code: -32601, message: 'Method not found: ' + msg.method } });
        return;
    }
  } catch (e) {
    send({ jsonrpc: '2.0', id: msg.id, error: { code: -32603, message: String((e && e.message) || e) } });
    return;
  }
  send({ jsonrpc: '2.0', id: msg.id, result: result });
}

function serve() {
  var input = $.NSFileHandle.fileHandleWithStandardInput;
  var NL = $('\n').dataUsingEncoding(UTF8), buf = $.NSMutableData.data;
  for (;;) {
    var chunk = input.availableData;
    if (Number(chunk.length) === 0) return; // stdin closed: the agent is gone
    buf.appendData(chunk);
    for (;;) {
      var len = Number(buf.length);
      var loc = Number(buf.rangeOfDataOptionsRange(NL, 0, { location: 0, length: len }).location);
      if (!(loc < len)) break; // no complete line yet
      var line = str(buf.subdataWithRange({ location: 0, length: loc }));
      buf.replaceBytesInRangeWithBytesLength({ location: 0, length: loc + 1 }, null, 0);
      if (!line.trim()) continue;
      var msg;
      try { msg = JSON.parse(line); } catch (e) {
        send({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } });
        continue;
      }
      if (Array.isArray(msg)) msg.forEach(handle); else handle(msg);
    }
  }
}

// ---------------------------------------------------------------- permission checks

function permissions(prompt) {
  var opts = $.NSDictionary.dictionaryWithObjectForKey($.NSNumber.numberWithBool(!!prompt), $('AXTrustedCheckOptionPrompt'));
  var accessibility = !!$.AXIsProcessTrustedWithOptions(opts);
  var shot = TMP + '/check.jpg';
  var r = exec('/usr/sbin/screencapture', ['-x', '-m', '-t', 'jpg', shot]);
  var screenOk = r.code === 0 && exists(shot);
  remove(shot);
  return { accessibility: accessibility, screen: screenOk };
}

function doctor() {
  var p = permissions(true), s = screen(), i = shotSize(), lines = [];
  lines.push((p.screen ? '  \u2713' : '  !') + ' Screen Recording: ' + (p.screen ? 'allowed' :
    'MISSING -> System Settings > Privacy & Security > Screen & System Audio Recording: turn on the app you run ' +
    'freefall from (e.g. Terminal), then quit and reopen it.'));
  lines.push((p.accessibility ? '  \u2713' : '  !') + ' Mouse and keyboard control: ' + (p.accessibility ? 'allowed' :
    'MISSING -> System Settings > Privacy & Security > System & App Protection Override (called Accessibility ' +
    'on older macOS): add or turn on the same app with +, then quit and reopen it.'));
  lines.push('    Screen: ' + s.w + 'x' + s.h + ' points, sent to the AI as ' + i.w + 'x' + i.h + ' screenshots.');
  return lines.join('\n');
}

function run(argv) {
  var mode = argv[0] || '--serve';
  try {
    if (mode === '--check') {
      var p = permissions(false);
      return 'accessibility=' + (p.accessibility ? 'yes' : 'no') + ' screen=' + (p.screen ? 'yes' : 'no');
    }
    if (mode === '--doctor') return doctor();
    serve();
  } finally {
    remove(TMP);
  }
}
