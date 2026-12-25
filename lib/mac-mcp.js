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
//   FREEFALL_STOP_FILE    when this file exists, every action is refused or cut short (emergency stop).
//                         It is in Freefall's run folder, and screenshots pass through that folder too
//   FREEFALL_LISTENING_FILE  exists while the user is speaking in the listening box and holds the process
//                         ID of that box; actions wait until the box is closed
//   FREEFALL_MAX_W/_H     largest screenshot sent to the model, in pixels (default 1280x800)
//   FREEFALL_SETTLE       seconds to wait after an action before the follow-up screenshot (0.6)
//   FREEFALL_LOG          append one line per action to this file
//   FREEFALL_NO_VOICE=1   nobody listens in this window, so questions don't suggest to speak the answer
//   FREEFALL_DRY_RUN=1    log actions instead of performing them (testing)
//   FREEFALL_FAKE_SCREEN  use this image instead of capturing the screen (testing)
//   FREEFALL_AUTO_ANSWER  in dry-run mode, answer ask_user with this text instead of a dialog

ObjC.import('Foundation');
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
ObjC.import('ApplicationServices');
ObjC.bindFunction('kill', ['int', ['int', 'int']]);
ObjC.bindFunction('sigblock', ['int', ['int']]);
ObjC.bindFunction('sigsetmask', ['int', ['int']]);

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
  listeningFile: env('FREEFALL_LISTENING_FILE', ''),
  maxW: Number(env('FREEFALL_MAX_W', '1280')),
  maxH: Number(env('FREEFALL_MAX_H', '800')),
  settle: Number(env('FREEFALL_SETTLE', '0.6')),
  log: env('FREEFALL_LOG', ''),
  dryRun: env('FREEFALL_DRY_RUN', '') === '1',
  fakeScreen: env('FREEFALL_FAKE_SCREEN', ''),
  autoAnswer: env('FREEFALL_AUTO_ANSWER', ''),
  noVoice: env('FREEFALL_NO_VOICE', '') === '1'
};

// Each screenshot is a file for the moment it takes to send it. Those files go into Freefall's run folder,
// which the launcher deletes when Freefall quits: this server is killed after every task, so it can't be
// the one to tidy up. The launcher gives the folder as part of the stop file's path.
var TMP = (/^(.+)\/[^\/]+$/.exec(CFG.stopFile) || [])[1];
if (!TMP || !FM.fileExistsAtPath($(TMP))) TMP = ObjC.unwrap($.NSTemporaryDirectory()).replace(/\/$/, '');
function tempFile(name) { return TMP + '/freefall-' + name + '-' + Date.now() + '-' + Math.floor(Math.random() * 1e6) + '.jpg'; }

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
function alive(pid) { return pid > 0 && $.kill(pid, 0) === 0; }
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
  x = num(x, 'x'); y = num(y, 'y');
  if (x < 0 || y < 0 || x >= i.w || y >= i.h) {
    throw new Error('(' + x + ', ' + y + ') is outside the screenshot, so nothing was done. The screenshot is ' + i.w + 'x' + i.h +
      ' pixels: x goes from 0 to ' + (i.w - 1) + ' and y from 0 to ' + (i.h - 1) + '.');
  }
  return { x: x * s.w / i.w, y: y * s.h / i.h };
}
// The top-left corner is the user's emergency stop, so the AI's pointer stays at least 3 points away from it.
function offCorner(p) { return p.x < 3 && p.y < 3 ? { x: 3, y: 3 } : p; }
// The screen position for a mouse action. `note` tells the AI if it isn't quite the one it asked for.
function aim(x, y) {
  var p = toScreen(x, y), q = offCorner(p);
  return { x: q.x, y: q.y, note: q === p ? '' : ' (3 points away from the corner, which is the user\'s emergency stop)' };
}
function toShot(p) {
  var s = screen(), i = shotSize();
  return { x: Math.round(p.x * i.w / s.w), y: Math.round(p.y * i.h / s.h) };
}
function mousePos() {
  var p = $.CGEventGetLocation($.CGEventCreate($()));
  return { x: Number(p.x), y: Number(p.y) };
}
// Is p in the top-left corner of the display that the pointer is on? Displays to the left of or above the
// main one have negative positions.
function inCorner(p, pointer) {
  var id = Ref(), found = Ref();
  $.CGGetDisplaysWithPoint(pointer, 1, id, found);
  var corner = found[0] ? $.CGDisplayBounds(id[0]).origin : { x: 0, y: 0 };
  return p.x - corner.x <= 2 && p.y - corner.y <= 2;
}
// The owner of the frontmost normal window. (NSWorkspace.frontmostApplication goes stale in
// a process that never runs its event loop, which is what this server is.)
function frontWindow() {
  try {
    var list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0)); // on-screen, no desktop
    for (var i = 0, n = Number(list.count); i < n; i++) {
      var w = list.objectAtIndex(i);
      if (Number(ObjC.unwrap(w.objectForKey('kCGWindowLayer'))) === 0) {
        return { app: ObjC.unwrap(w.objectForKey('kCGWindowOwnerName')) || 'unknown', pid: Number(ObjC.unwrap(w.objectForKey('kCGWindowOwnerPID'))) };
      }
    }
  } catch (e) { /* fall through */ }
  return { app: 'unknown', pid: 0 };
}
// The process ID of the app that has the keyboard. It may have no window at all, so ask macOS first.
// (After a question dialog that can be this server itself; then it's the app with the frontmost window.)
function frontPid() {
  var pid = 0;
  try {
    var app = exec('/usr/bin/lsappinfo', ['front']).out;
    pid = Number((/pid"?\s*=\s*(\d+)/.exec(exec('/usr/bin/lsappinfo', ['info', '-only', 'pid', app]).out) || [])[1]);
  } catch (e) { /* the frontmost window will do */ }
  if (!pid || pid === Number($.NSProcessInfo.processInfo.processIdentifier)) pid = frontWindow().pid;
  if (!pid) throw new Error('Could not tell which app is in front, so nothing was pressed. Use the app\'s menu instead.');
  return pid;
}

// ---------------------------------------------------------------- seeing

var SCREEN_HELP = 'Screen capture failed. Give the app you run Freefall from (e.g. Terminal) the ' +
  'Screen Recording permission: System Settings > Privacy & Security > Screen & System Audio ' +
  'Recording, turn it on, then quit and reopen that app.';

// Cuts a region, in screen points, out of the fake screen. (Not with sips: it takes the offset 0,0 for
// "no offset" and cuts out the middle.)
function cropFakeScreen(region, out) {
  var full = $.NSBitmapImageRep.imageRepWithContentsOfFile($(CFG.fakeScreen)), s = screen();
  if (full.isNil()) throw new Error('Could not read ' + CFG.fakeScreen);
  var kx = Number(full.pixelsWide) / s.w, ky = Number(full.pixelsHigh) / s.h;
  var part = $.CGImageCreateWithImageInRect(full.CGImage, {
    origin: { x: Math.round(region.x * kx), y: Math.round(region.y * ky) },
    size: { width: Math.round(region.w * kx), height: Math.round(region.h * ky) }
  });
  $.NSBitmapImageRep.alloc.initWithCGImage(part).representationUsingTypeProperties(4 /* PNG */, $.NSDictionary.dictionary)
    .writeToFileAtomically($(out), true);
}

// The picture in FILE, scaled to w x h, as a base64 JPEG; '' if that fails. It does the same as macOS's sips, but
// takes 0.02 instead of 0.17 seconds, and there is a screenshot after every action.
function shrink(file, w, h) {
  try {
    var full = $.NSBitmapImageRep.imageRepWithContentsOfFile($(file));
    var small = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
      null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
    if (full.isNil() || small.isNil()) return '';
    var canvas = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(small).CGContext;
    $.CGContextSetInterpolationQuality(canvas, 3 /* high */);
    $.CGContextDrawImage(canvas, { origin: { x: 0, y: 0 }, size: { width: w, height: h } }, full.CGImage);
    return small.representationUsingTypeProperties(3 /* JPEG */, $({ NSImageCompressionFactor: 0.7 })).base64EncodedStringWithOptions(0).js;
  } catch (e) { return ''; }
}

// Capture the main display, or a region of it in screen points, scaled to outW x outH.
// Returns base64 JPEG.
function capture(region, outW, outH) {
  var raw = tempFile('screen'), out = tempFile('shot');
  try {
    if (CFG.fakeScreen) {
      if (region) cropFakeScreen(region, raw); else raw = CFG.fakeScreen;
    } else {
      var args = ['-x', '-t', 'jpg'];
      if (region) args.push('-R' + [region.x, region.y, region.w, region.h].map(Math.round).join(','));
      else args.push('-m', '-C');
      args.push(raw);
      var r = exec('/usr/sbin/screencapture', args);
      if (r.code !== 0 || !exists(raw)) throw new Error(SCREEN_HELP + (r.err ? ' [' + r.err + ']' : ''));
    }
    var small = shrink(raw, outW, outH);
    if (small) return small;
    var z = exec('/usr/bin/sips', ['-z', outH, outW, '-s', 'format', 'jpeg', '-s', 'formatOptions', '70', raw, '--out', out]);
    if (z.code !== 0 || !exists(out)) throw new Error('Could not resize the screenshot: ' + z.err);
    return $.NSData.dataWithContentsOfFile($(out)).base64EncodedStringWithOptions(0).js;
  } finally {
    if (raw !== CFG.fakeScreen) remove(raw);
    remove(out);
  }
}

var lastShot = '';                                    // the last full picture that the AI got
function screenshotResult(note, onlyNew) {
  var size = shotSize();
  var b64 = capture(null, size.w, size.h);
  if (onlyNew && b64 === lastShot) return textResult(note + ' The screen looks exactly as in the last screenshot, so there is no new one.');
  lastShot = b64;
  var m = toShot(mousePos());
  var text = (note ? note + '\n' : '') + 'Screenshot is ' + size.w + 'x' + size.h +
    ' pixels; give x/y in this pixel space. Front app: ' + frontWindow().app + '. Mouse at (' + m.x + ', ' + m.y + ').';
  return { content: [{ type: 'text', text: text }, { type: 'image', data: b64, mimeType: 'image/jpeg' }] };
}

// The screen as 64 x 40 grey squares, 0 to 255 each, without the menu bar and its clock.
var LOOK_W = 64, LOOK_H = 40;
function glance() {
  var raw = tempFile('glance');
  try {
    if (CFG.fakeScreen) raw = CFG.fakeScreen;
    else if (exec('/usr/sbin/screencapture', ['-x', '-t', 'jpg', '-m', raw]).code !== 0) return null;
    var full = $.NSBitmapImageRep.imageRepWithContentsOfFile($(raw));
    var small = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
      null, LOOK_W, LOOK_H, 8, 1, false, false, $.NSDeviceWhiteColorSpace, LOOK_W, 8);
    if (full.isNil() || small.isNil()) return null;
    var canvas = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(small).CGContext;
    $.CGContextSetInterpolationQuality(canvas, 3 /* high */);
    $.CGContextDrawImage(canvas, { origin: { x: 0, y: 0 }, size: { width: LOOK_W, height: LOOK_H } }, full.CGImage);
    return greys(small.representationUsingTypeProperties(1 /* BMP: plain bytes */, $.NSDictionary.dictionary).base64EncodedStringWithOptions(0).js);
  } catch (e) { return null; } finally { if (raw !== CFG.fakeScreen) remove(raw); }
}
function greys(bmp) { // the squares below the menu bar, from a picture in the BMP format as base64
  var ABC = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/', bytes = [], squares = [];
  for (var i = 0; i + 3 < bmp.length; i += 4) {
    var n = [0, 1, 2, 3].reduce(function (sum, k) { return sum * 64 + Math.max(0, ABC.indexOf(bmp[i + k])); }, 0);
    bytes.push(n >> 16 & 255, n >> 8 & 255, n & 255);
  }
  function number(at) { return bytes[at] + bytes[at + 1] * 256 + bytes[at + 2] * 65536; }
  var start = number(10), each = bytes[28] / 8, row = Math.ceil(LOOK_W * each / 4) * 4, down = number(22) > 65536 * 128; // rows go up, unless the height is negative
  for (var y = 2; y < LOOK_H; y++) for (var x = 0; x < LOOK_W; x++) squares.push(bytes[start + (down ? y : LOOK_H - 1 - y) * row + x * each]);
  return squares.some(function (v) { return !(v >= 0); }) ? null : squares;
}
// Which squares differ? All of them if it can't tell.
function changes(a, b) {
  var all = [];
  for (var i = 0; i < LOOK_W * (LOOK_H - 2); i++) if (!a || !b || Math.abs(a[i] - b[i]) > 4) all.push(i);
  return all;
}
// Waits until something on the screen has changed for good, but no longer than `most` seconds. Small things don't
// count: a clock, a blinking cursor. Nor does what keeps moving, such as a spinner or a video.
function waitForChange(most) {
  var t0 = Date.now(), first = glance(), last = first, moves = {};
  function passed() { return (Date.now() - t0) / 1000; }
  function look(after) { // the squares that have moved since the last look
    pause(Math.min(after, Math.max(0, most - passed())));
    var now = glance(), moved = changes(last, now);
    moved.forEach(function (i) { moves[i] = (moves[i] || 0) + 1; });
    last = now;
    return moved;
  }
  function news(moving) { return !first || !last || changes(first, last).filter(function (i) { return !moving[i] && !(moves[i] > 3); }).length >= 4; }
  while (passed() < most && !checkStop()) {
    look(passed() < 20 ? 1 : 2);
    if (!news({})) continue;
    var moving = {}; // still changing, at uneven moments, so that a spinner isn't caught in the same position each time
    [0.37, 0.53, 0.71].forEach(function (s) { if (!checkStop()) look(s).forEach(function (i) { moving[i] = true; }); });
    if (news(moving)) return { changed: true, seconds: passed() };
  }
  return { changed: false, seconds: passed() };
}

// ---------------------------------------------------------------- emergency stop

var stopped = '';
var cornerCounts = false; // the pointer may still be in the corner from the last stop; it counts once it has been elsewhere
function requestStop(reason) {
  stopped = reason;
  if (CFG.stopFile) writeText(CFG.stopFile, reason);
  log('STOP ' + reason);
}
function checkStop() {
  if (stopped) return stopped;
  if (CFG.stopFile && exists(CFG.stopFile)) { stopped = readText(CFG.stopFile).trim() || 'stop requested'; return stopped; }
  var p = mousePos();
  if (!inCorner({ x: p.x + undone.x, y: p.y + undone.y }, p)) cornerCounts = true;
  else if (cornerCounts) requestStop('mouse moved to the top-left corner');
  return stopped;
}
function stopResult(done) { // done: what had already been done when the stop came
  return errorResult('EMERGENCY STOP (' + stopped + '): the user stopped this task. ' + (done ? 'This had already been done: ' + done + '. ' : '') +
    'Do not call any more tools. Reply only: Stopped.');
}
// Comes before every single step of an action: every click, key press, drag or scroll step and typed piece.
// If the user has stopped the task, the action ends right here, and callTool() tells the AI.
function checkpoint() { if (checkStop()) throw new Error('stopped'); }
// Waits, but no longer than until the user stops the task.
function pause(seconds) { for (; seconds > 0 && !checkStop(); seconds -= 0.1) delay(Math.min(seconds, 0.1)); }
// Runs body() to its end even if this process is told to quit meanwhile, so that no button or key stays pressed.
var QUIT_SIGNALS = 1 << 0 | 1 << 1 | 1 << 2 | 1 << 14; // HUP, INT, QUIT and TERM
function uninterrupted(body) {
  var before = $.sigblock(QUIT_SIGNALS);
  try { body(); } finally { $.sigsetmask(before); }
}

// ---------------------------------------------------------------- acting

// Both AIs give up on a tool call after 900 seconds (the launcher says so) and then only hear "timed out".
// So every call ends before that.
var CALL_SECONDS = 840, callStarted = 0;
function secondsLeft() { return CALL_SECONDS - (Date.now() - callStarted) / 1000; }

// The user can open Freefall's listening box at any time, also in the middle of a task. A click by the AI
// would close it, and the AI's keys would land in it. So keep still until it is closed. The box opens 0.2 to
// 0.3 seconds after the user holds down Cmd + right Shift, right Control or the 🎤 key. The AI's own keys
// would disturb that, so keep still while such a key is down, too.
var HELD = 0x20000 | 0x40000 | 0x80000 | 0x100000 | 0x800000; // Shift, Control, Option, Command, Fn (and 🎤)
var SPEAKING = 'the user is speaking', HOLDING_KEY = 'the user is holding down a key';
var ignoreKey = false; // a key that is down for 3 seconds without the box opening: something else, or stuck
function keyHeld() {
  return [0, 1].some(function (source) { return (Number($.CGEventSourceFlagsState(source)) & HELD) !== 0; });
}
function userIsBusy() {
  if (exists(CFG.listeningFile) && alive(parseInt(readText(CFG.listeningFile), 10))) return SPEAKING;
  if (!keyHeld()) ignoreKey = false;
  else if (!ignoreKey) return HOLDING_KEY;
  return '';
}
function holdStill() { // also a checkpoint
  checkpoint();
  var why = userIsBusy();
  if (!why) return;
  log('HOLD ' + why);
  for (var quiet = 0, held = 0; quiet < 3;) { // 0.3 seconds, for the app in front to get the keyboard back
    if (secondsLeft() < 0) throw new Error('The user was speaking to Freefall for so long that this was not done. Take a screenshot, then go on.');
    delay(0.1);
    checkpoint();
    why = userIsBusy();
    quiet = why ? 0 : quiet + 1;
    held = why === HOLDING_KEY ? held + 1 : 0;
    if (held === 30) ignoreKey = true;
  }
  log('GO');
}

function onScreen() { // the screen positions given, for the log
  return ' [screen ' + [].slice.call(arguments).map(function (p) { return Math.round(p.x) + ',' + Math.round(p.y); }).join(' -> ') + ']';
}
// Every action goes through here: refuse if stopped, wait while the user speaks, log it, do it, let the UI
// settle, then return a fresh screenshot so the model sees the result without another call.
// `where` is for the log: a text, or a function that finds it out at the last moment.
// Once something has been done, the AI must hear so, whatever fails afterwards. Otherwise it might do it again.
function act(desc, perform, settle, where) {
  holdStill();
  var said = 'Done: ' + desc + '.', done = false;
  log((CFG.dryRun ? 'DRY ' : 'DO  ') + desc + (typeof where === 'function' ? where() : where || ''));
  if (!CFG.dryRun) {
    touched = false;
    try {
      perform();
      done = true;
      pause(settle === undefined ? CFG.settle : settle);
      checkpoint();
    } catch (e) {
      if (stopped) return stopResult(done || touched ? (done ? '' : 'a part of: ') + desc : '');
      if (!done) {
        if (!touched) throw e;
        throw new Error('A part of this has already been done (' + desc + '), and then: ' + message(e) + ' Look at the screen before you do anything again.');
      }
      log('ERROR after it was done: ' + message(e));
    } finally { trail = []; undone = { x: 0, y: 0 }; }
  }
  try { return screenshotResult(said); } catch (e) {
    log('ERROR no picture afterwards: ' + message(e));
    return textResult(said + ' Don\'t do it again: only the new screenshot failed. Call screenshot before you go on. [' + message(e) + ']');
  }
}
function message(e) { return String((e && e.message) || e); }
var touched = false; // has the current action pressed or typed anything yet?

// ---------------------------------------------------------------- mouse

var EV = { move: 5, ldown: 1, lup: 2, rdown: 3, rup: 4, ldrag: 6, odown: 25, oup: 26 };

// Every event goes through here: to the whole Mac, or only to the app with process ID pid. Always set the
// flags, also when there are none. Otherwise the event takes over the modifier keys that the user is holding,
// for example to talk to Freefall, and a click turns into a right-click or a Cmd-click.
function post(ev, flags, pid) {
  $.CGEventSetFlags(ev, flags || 0);
  if (pid) $.CGEventPostToPid(pid, ev); else $.CGEventPost(0 /* kCGHIDEventTap */, ev);
}

// Each of these events puts the pointer where the AI wants it. During a drag they come so fast that the
// user's slam into the corner would never arrive there. So add up how far the user has moved the pointer
// between them (undone); checkStop() looks at where that movement leads.
var trail = [], undone = { x: 0, y: 0 }; // for the current action: where the AI has put the pointer, and what that undid
function mouse(type, p, button, clickState, flags) {
  var now = mousePos(), last = trail[trail.length - 1];
  function late(q) { return Math.abs(q.x - now.x) < 2 && Math.abs(q.y - now.y) < 2; } // the pointer may lag behind the events
  if (!last) trail.push(now);
  else if (!trail.some(late)) undone = { x: undone.x + now.x - last.x, y: undone.y + now.y - last.y };
  trail.push(p);
  var ev = $.CGEventCreateMouseEvent($(), type, { x: p.x, y: p.y }, button);
  if (clickState) $.CGEventSetIntegerValueField(ev, 1 /* kCGMouseEventClickState */, clickState);
  if (type !== EV.move) touched = true;
  post(ev, flags);
}
function moveTo(p) { mouse(EV.move, p, 0); }
function clickAt(p, button, count, flags) {
  var b = button === 'right' ? [EV.rdown, EV.rup, 1] : button === 'middle' ? [EV.odown, EV.oup, 2] : [EV.ldown, EV.lup, 0];
  moveTo(p);
  delay(0.06);
  for (var i = 1; i <= count; i++) {
    checkpoint();
    uninterrupted(function () {
      try { mouse(b[0], p, b[2], i, flags); delay(0.02); } finally { mouse(b[1], p, b[2], i, flags); }
    });
    if (i < count) delay(0.05);
  }
}
function dragTo(a, b) {
  moveTo(a);
  delay(0.06);
  checkpoint();
  uninterrupted(function () {
    var end = null;
    try {
      mouse(EV.ldown, a, 0, 1);
      delay(0.08);
      for (var i = 1; i <= 24; i++) {
        checkpoint();
        var t = i / 24;
        mouse(EV.ldrag, offCorner({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }), 0);
        delay(0.012);
      }
      delay(0.05);
      checkpoint();
      end = b;
    } finally { mouse(EV.lup, end || mousePos(), 0, 1); } // if stopped, let go where the pointer is
  });
}
function scrollAt(p, dx, dy, notches) {
  moveTo(p);
  delay(0.05);
  for (var i = 0; i < notches; i++) {
    checkpoint();
    touched = true;
    post($.CGEventCreateScrollWheelEvent2($(), 0 /* pixels */, 2, dy, dx, 0), 0);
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
  equals: '=', minus: '-', comma: ',', period: '.', dot: '.', slash: '/', backslash: '\\', semicolon: ';',
  quote: "'", backtick: '`', grave: '`', leftbracket: '[', rightbracket: ']'
};
var MOD = { cmd: [55, 0x100000], shift: [56, 0x20000], option: [58, 0x80000], ctrl: [59, 0x40000], fn: [63, 0x800000] };
var MOD_ALIAS = { command: 'cmd', meta: 'cmd', super: 'cmd', win: 'cmd', opt: 'option', alt: 'option', control: 'ctrl' };

function parseCombo(combo) {
  var s = String(combo || '').toLowerCase().replace(/\s+/g, '');
  if (!s) throw new Error('keys is empty');
  s = s.replace(/(^|\+)\+$/, '$1plus'); // this + joins nothing, so it is the key itself: "+", "cmd++"
  var parts = s.split('+'), name = parts.pop();
  if (name === 'plus') { name = '='; parts.push('shift'); } // on a US keyboard, + is Shift and =
  name = KEY_ALIAS[name] || name;
  if (!(name in KEY)) {
    throw new Error('Unknown key "' + name + '". Use return, tab, escape, space, delete, up/down/left/right, ' +
      'home, end, pageup, pagedown, f1-f12, a-z, 0-9 or punctuation, joined to modifiers with +, e.g. "cmd+shift+t". ' +
      'To enter text, use type_text instead.');
  }
  var mods = parts.filter(Boolean).map(function (m) {
    m = MOD_ALIAS[m] || m;
    if (!MOD[m]) throw new Error('Unknown modifier "' + m + '". Use cmd, shift, option, ctrl or fn.');
    return m;
  }).filter(function (m, i, all) { return all.indexOf(m) === i; }); // "shift++" holds Shift only once
  return { code: KEY[name], mods: mods.map(function (m) { return MOD[m]; }), keys: mods.concat(name).join('+') };
}
// Cmd+Comma opens Freefall's listening box, everywhere on the Mac. So when the AI presses it for an app's
// settings, it goes straight to that app, past Freefall's own shortcut. All other keys go to the whole Mac.
function isSettingsKey(c) { return c.keys === 'cmd+,'; }
function keyEvent(code, down, flags, pid) {
  touched = true;
  post($.CGEventCreateKeyboardEvent($(), code, down), flags, pid);
}
function pressCombo(c) {
  holdStill();
  var pid = isSettingsKey(c) ? frontPid() : 0, flags = 0;
  uninterrupted(function () {
    try {
      c.mods.forEach(function (m) { flags |= m[1]; keyEvent(m[0], true, flags, pid); delay(0.01); });
      keyEvent(c.code, true, flags, pid);
      delay(0.02);
    } finally {
      keyEvent(c.code, false, flags, pid);
      c.mods.slice().reverse().forEach(function (m) { flags &= ~m[1]; delay(0.01); keyEvent(m[0], false, flags, pid); });
    }
  });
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
  uninterrupted(function () {
    try {
      pb.clearContents;
      pb.setStringForType($(text), $.NSPasteboardTypeString);
      delay(0.05);
      pressCombo(parseCombo('cmd+v'));
      delay(0.45); // let the app read the clipboard before restoring it
    } finally { restoreClipboard(pb, saved); }
  });
}
function keystrokeText(text) { // in small pieces, so that a stop, or the user speaking, can come in between
  var events = Application('System Events'), chars = Array.from(text);
  for (var i = 0; i < chars.length; i += 10) {
    holdStill();
    // System Events adds the modifier keys that the user is holding, so "w" could close a window.
    if (keyHeld()) throw new Error('Only the first ' + i + ' characters were typed, because a modifier key is being held down on the keyboard.');
    touched = true;
    events.keystroke(chars.slice(i, i + 10).join(''));
  }
}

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

// What the AI hears after a question. Words that the user typed count more than the button: Return presses
// the default button, whatever the words say.
function answerText(r) {
  if (r.gaveUp) return 'No answer after ' + Math.round(CALL_SECONDS / 60) + ' minutes. Treat it as No and stop.';
  var words = String(r.textReturned || '').trim();
  if (words) return 'The user typed this answer: "' + words + '". Go by these words: they approve something only if they clearly say so.';
  return 'The user clicked "' + r.buttonReturned + '".';
}
function askUser(question) {
  holdStill(); // the dialog would take the keyboard away from the listening box
  // The user can also open the listening box and say the answer. The launcher then ends this server, and with
  // it the dialog. It sees in the log that a question is open: an ASK without an ANSWER after it.
  log('ASK ' + question);
  if (CFG.dryRun && CFG.autoAnswer) { log('ANSWER ' + CFG.autoAnswer); return textResult('The user answered: ' + CFG.autoAnswer); }
  if (CFG.listeningFile && !CFG.noVoice) question += '\n\nYou can also hold Cmd + right Shift and say your answer.';
  var app = Application.currentApplication();
  app.includeStandardAdditions = true;
  var r;
  try {
    app.activate(); // only now, not again while the dialog is open: then the listening box may have the keyboard
    r = app.displayDialog(question, { // "No" is the default button: a stray Return must never approve anything
      withTitle: 'Freefall needs you', defaultAnswer: '', buttons: ['Stop task', 'No', 'Yes'],
      defaultButton: 'No', cancelButton: 'Stop task', withIcon: 'note', givingUpAfter: Math.max(50, Math.round(secondsLeft()))
    });
  } catch (e) {
    requestStop('user clicked Stop task');
    return stopResult();
  }
  var answer = answerText(r);
  log('ANSWER ' + answer);
  return textResult(answer + (r.gaveUp ? '' : ' (The question dialog may have taken focus: take a screenshot before continuing.)'));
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
      var tl = toScreen(a.x, a.y), w = num(a.width, 'width'), h = num(a.height, 'height'), s = screen(), i = shotSize();
      if (!(w > 0 && h > 0)) throw new Error('width and height must be more than 0');
      if (Number(a.x) + w > i.w || Number(a.y) + h > i.h) {
        throw new Error('The area at (' + a.x + ', ' + a.y + ') of ' + w + 'x' + h + ' reaches outside the screenshot, which is ' + i.w + 'x' + i.h + ' pixels.');
      }
      var region = { x: tl.x, y: tl.y, w: Math.max(8, w * s.w / i.w), h: Math.max(8, h * s.h / i.h) };
      region.x = Math.min(region.x, s.w - region.w); region.y = Math.min(region.y, s.h - region.h);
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
      var p = aim(a.x, a.y), button = a.button || 'left', n = clamp(Math.round(Number(a.clicks) || 1), 1, 3);
      var flags = 0;
      (a.modifiers || []).forEach(function (m) { var k = MOD[MOD_ALIAS[m] || m]; if (!k) throw new Error('Unknown modifier ' + m); flags |= k[1]; });
      var what = (n === 2 ? 'double-' : n === 3 ? 'triple-' : '') + (button === 'left' ? '' : button + '-') + 'click';
      var mods = (a.modifiers || []).length ? ' with ' + a.modifiers.join('+') : '';
      return act(what + ' at (' + a.x + ', ' + a.y + ')' + p.note + mods, function () { clickAt(p, button, n, flags); }, undefined, onScreen(p));
    }
  },
  {
    name: 'move_mouse',
    description: 'Move the mouse to (x, y) without clicking, e.g. to reveal a hover menu or tooltip.',
    inputSchema: { type: 'object', properties: { x: XY.x, y: XY.y }, required: ['x', 'y'] },
    run: function (a) {
      var p = aim(a.x, a.y);
      return act('move mouse to (' + a.x + ', ' + a.y + ')' + p.note, function () { moveTo(p); }, 0.35, onScreen(p));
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
      var p = aim(a.from_x, a.from_y), q = aim(a.to_x, a.to_y);
      return act('drag from (' + a.from_x + ', ' + a.from_y + ')' + p.note + ' to (' + a.to_x + ', ' + a.to_y + ')' + q.note,
        function () { dragTo(p, q); }, undefined, onScreen(p, q));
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
      var p = aim(x, y), n = clamp(Math.round(Number(a.amount) || 5), 1, 30), d = String(a.direction);
      var dx = d === 'left' ? 100 : d === 'right' ? -100 : 0, dy = d === 'up' ? 100 : d === 'down' ? -100 : 0;
      if (!dx && !dy) throw new Error('direction must be up, down, left or right');
      return act('scroll ' + d + ' x' + n + ' at (' + Math.round(x) + ', ' + Math.round(y) + ')' + p.note,
        function () { scrollAt(p, dx, dy, n); }, 0.4, onScreen(p));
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
      }, 0.5, function () { return ' [' + combo.keys + (isSettingsKey(combo) ? ', only to process ' + frontPid() : '') + ']'; });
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
    description: 'Wait for something to load (0.2 to 30 seconds), then return a screenshot. With until_change, return as soon ' +
      'as the screen changes, and wait at most that long (up to 600 seconds): one such call instead of many short ones when ' +
      'something can take a while, such as a reply or a download.',
    inputSchema: { type: 'object', properties: { seconds: { type: 'number' }, until_change: { type: 'boolean' } }, required: ['seconds'] },
    run: function (a) {
      var s = clamp(Number(a.seconds) || 1, 0.2, a.until_change === true ? 600 : 30), note = 'Waited ' + s + 's.';
      if (a.until_change === true) {
        var r = waitForChange(s);
        note = r.changed ? 'The screen changed after ' + Math.round(r.seconds) + 's.' : 'Waited ' + s + 's, and nothing but small things changed.';
      } else pause(s);
      return checkStop() ? stopResult() : screenshotResult(note, true);
    }
  },
  {
    name: 'ask_user',
    description: 'Ask the human a question in a dialog on their screen and wait for the answer (Yes, No, ' +
      'Stop task, or words they typed). Required before anything hard to undo: sending messages or ' +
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
  callStarted = Date.now();
  try {
    return tool.run(params.arguments || {});
  } catch (e) {
    if (stopped) return stopResult(); // see checkpoint()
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
  checkStop(); // sees whether the pointer is in the corner at the start (cornerCounts)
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
  var shot = tempFile('check');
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
  if (mode === '--check') {
    var p = permissions(false);
    return 'accessibility=' + (p.accessibility ? 'yes' : 'no') + ' screen=' + (p.screen ? 'yes' : 'no');
  }
  if (mode === '--doctor') return doctor();
  serve();
}
