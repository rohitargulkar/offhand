// Freefall starter: while no Freefall window is open, the shortcut opens one.
//   osascript -l JavaScript starter.js STATE_DIR FREEFALL      lib/freefall-shortcut runs this at login
//
// It waits in the background for Cmd+Comma, or for a short tap on right Control, which is what 🎤 sends
// after `freefall --mic-key on`. Then it runs FREEFALL --hands-free in a new Terminal window, behind the
// app you're using. It has to be Terminal, because the permissions for the screen and the mouse belong to it.
//
// An open Freefall window handles these keys itself (lib/listen.js). The file STATE_DIR/listener holds the
// process ID of the listener that has them. While that one lives, this process gives the keys up and only
// looks at the file. When a window opens, both have Cmd+Comma for a moment, and macOS tells both about a
// press. So this one reads the file again at every press, and the listener writes it before it takes the keys.
//
// For tests, FREEFALL_STARTER_TEST=FILE takes no keys, looks at none and shows nothing. That file then stands
// for them: "press" (Cmd+Comma), "tap", "tap with shift", "tap with key", "hold" and "let go" (right Control),
// "lock" and "unlock" (the screen). What the note would say goes to the log.
ObjC.import('Cocoa');
ObjC.import('Carbon');
ObjC.import('CoreGraphics');

ObjC.bindFunction('RegisterEventHotKey', ['int', ['unsigned int', 'unsigned int', 'unsigned long', 'void *', 'unsigned int', 'void **']]);
ObjC.bindFunction('UnregisterEventHotKey', ['int', ['void *']]);
ObjC.bindFunction('GetApplicationEventTarget', ['void *', []]);
ObjC.bindFunction('proc_name', ['int', ['int', 'void *', 'unsigned int']]);

var COMMAND = 0x100000, SHIFT = 0x20000, OPTION = 0x80000, LEFT_CONTROL = 0x1, RIGHT_CONTROL = 0x42000;
var LOOK_MS = 40;            // between two looks at the keys: even a quick tap lasts longer
var CHECK_MS = 250;          // between two looks at the listener file, and at macOS's events
var TAP_MS = 500;            // a longer press isn't a tap
var HANDOVER_MS = 1500;      // when one of several windows closes, another takes the keys within 1.2 seconds; let it
var FAILED_MS = 8000;        // how long the note says that Freefall didn't start
var MARK = '# Made by Freefall for its shortcut';   // lib/freefall-shortcut looks for this too

var FM = $.NSFileManager.defaultManager, UTF8 = $.NSUTF8StringEncoding;
var ENV = ObjC.deepUnwrap($.NSProcessInfo.processInfo.environment);
var START_MS = Number(ENV.FREEFALL_STARTER_WAIT) || 15000;   // how long a new window may take
var OPEN = ENV.FREEFALL_OPEN || '/usr/bin/open';             // test/shortcut-test.sh puts a stand-in here

function rect(x, y, w, h) { return { origin: { x: x, y: y }, size: { width: w, height: h } }; }
function read(p) {
  var s = $.NSString.stringWithContentsOfFileEncodingError($(p), UTF8, null);
  return s.isNil() ? '' : s.js;
}
function log(s) {
  $.NSFileHandle.fileHandleWithStandardError.writeData($(new Date().toISOString() + ' ' + s + '\n').dataUsingEncoding(UTF8));
}
function programName(pid) { // '' if there is no such process
  var name = $.NSMutableData.dataWithLength(64), n = $.proc_name(pid, name.mutableBytes, 64);
  return n > 0 ? $.NSString.alloc.initWithDataEncoding(name.subdataWithRange({ location: 0, length: n }), UTF8).js : '';
}

// A small note near the top centre of the screen, made like the captions (lib/captions.js): clicks go
// through it, it never takes the keyboard, and it is left out of screenshots.
function makeNote() {
  var panel = $.NSPanel.alloc.initWithContentRectStyleMaskBackingDefer(
    rect(0, 0, 300, 40), 128 /* borderless + non-activating */, 2 /* buffered */, false);
  panel.opaque = false;
  panel.backgroundColor = $.NSColor.clearColor;
  panel.level = 25;                              // above normal and floating windows
  panel.ignoresMouseEvents = true;
  panel.hasShadow = true;
  panel.hidesOnDeactivate = false;
  panel.collectionBehavior = 1 | 16 | 64 | 256;  // every Space, stays put, not in Cmd-`, over full-screen apps
  panel.sharingType = 0;                         // not in screenshots

  var box = $.NSBox.alloc.initWithFrame(rect(0, 0, 300, 40));
  box.boxType = 4; box.borderWidth = 0; box.cornerRadius = 14; box.titlePosition = 0;
  box.contentViewMargins = { width: 0, height: 0 };
  box.fillColor = $.NSColor.colorWithCalibratedWhiteAlpha(0, 0.82);
  var label = $.NSTextField.labelWithString($(''));
  label.font = $.NSFont.systemFontOfSizeWeight(15, 0.3);
  label.textColor = $.NSColor.whiteColor;
  box.contentView.addSubview(label);
  panel.contentView = box;

  return {
    show: function (text) {
      label.stringValue = $(text);
      label.sizeToFit;
      var tw = Math.ceil(Number(label.frame.size.width)), th = Math.ceil(Number(label.frame.size.height));
      var w = tw + 36, h = th + 20, screen = $.NSScreen.screens.objectAtIndex(0), f = screen.frame, v = screen.visibleFrame;
      panel.setFrameDisplay(rect(Math.round(Number(f.origin.x) + (Number(f.size.width) - w) / 2),
        Math.round(Number(v.origin.y) + Number(v.size.height) - h - 12), w, h), false);
      box.frame = rect(0, 0, w, h);
      label.frame = rect(18, 10, tw, th);
      panel.orderFrontRegardless;
      panel.display;
      $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.05)); // on the screen before anything else happens
    },
    hide: function () { panel.orderOut($()); }
  };
}

function run(argv) {
  var stateDir = argv[0], freefall = argv[1];
  var ownerFile = stateDir + '/listener', commandFile = stateDir + '/Freefall.command';
  var requestFile = ENV.FREEFALL_STARTER_TEST, testing = !!requestFile;
  var me = Number($.NSProcessInfo.processInfo.processIdentifier);
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1); // accessory: no Dock icon
  app.finishLaunching;
  // macOS slows down programs that show no window (App Nap), and a tap could then be missed. The Mac can still go to sleep.
  var noNap = $.NSProcessInfo.processInfo.beginActivityWithOptionsReason(0xEFFFFF, $('Waiting for the Freefall shortcut'));
  var note = makeNote();

  // ---- the keys, and whose they are

  var haveKeys = false, hotKey = null, goneAt = 0;    // goneAt: since when no window has them
  function takeKeys() {
    var ref = Ref(), id = 4294967296 + 0x46524653; // number 1 of 'FRFS'
    var err = testing ? 0 : $.RegisterEventHotKey(43, 256, id, $.GetApplicationEventTarget(), 0, ref); // Cmd+Comma
    haveKeys = true; hotKey = err || testing ? null : ref[0];
    log(err ? 'could not register Cmd+Comma (error ' + err + ')' : 'waiting for the shortcut');
  }
  function dropKeys() {
    if (hotKey) $.UnregisterEventHotKey(hotKey);
    haveKeys = false; hotKey = null; downAt = 0;
    log('a Freefall window has the keys now');
  }
  // After a restart, the number in an old file can belong to any program. Listeners run in osascript, and so does this.
  function windowOpen() {
    var pid = Number(read(ownerFile)) || 0;
    return pid > 0 && pid !== me && programName(pid) === 'osascript';
  }
  function moreWindows() { // each Freefall has a folder run.* while it's open
    var names = ObjC.deepUnwrap(FM.contentsOfDirectoryAtPathError($(stateDir), null)) || [];
    return names.some(function (n) { return /^run\./.test(n); });
  }
  function checkWindow(now) {
    if (windowOpen()) {
      goneAt = 0;
      if (haveKeys) dropKeys();
      if (startedAt) log('Freefall is there after ' + (now - startedAt) + ' ms');
      startedAt = 0; hideNote();
    } else {
      goneAt = goneAt || now;
      if (!haveKeys && (now - goneAt >= HANDOVER_MS || !moreWindows())) takeKeys();
    }
  }

  var fake = { bits: 0, once: false, otherAt: 0, press: false, locked: false }; // tests: what the keys and the screen do
  function readRequest() {
    var word = read(requestFile).trim();
    if (!word) return;
    FM.removeItemAtPathError($(requestFile), null);
    if (word === 'press') { fake.press = haveKeys; fake.bits = COMMAND; fake.once = true; } // macOS only tells those who have the shortcut
    else if (/lock$/.test(word)) fake.locked = word === 'lock';
    else {
      fake.bits = word === 'let go' ? 0 : RIGHT_CONTROL | (/shift/.test(word) ? SHIFT : 0);
      fake.once = /^tap/.test(word);
      if (/key/.test(word)) fake.otherAt = Date.now();
    }
  }

  // The modifier keys that are down, as this login session sees them and as the keyboards report them. Like in
  // lib/listen.js, this needs no permission. Left and right keys have bits of their own here.
  function modifiers() {
    if (!testing) return [0, 1].map(function (source) { return Number($.CGEventSourceFlagsState(source)); });
    var bits = fake.bits;
    if (fake.once) fake.bits = 0;
    return [bits];
  }
  function sinceOthers() { // milliseconds since another key, a mouse button or the scroll wheel was used
    if (testing) return Date.now() - fake.otherAt;
    return 1000 * Math.min.apply(null, [10, 1, 3, 25, 22].map(function (type) { return Number($.CGEventSourceSecondsSinceLastEventType(0, type)); }));
  }
  var downAt = 0, alone = true;
  function tapped(keys, now) { // was right Control down for a moment, and nothing else?
    var down = keys.some(function (bits) { return (bits & RIGHT_CONTROL) === RIGHT_CONTROL; });
    if (down && !downAt) { downAt = now; alone = true; }
    if (!downAt) return false;
    if (keys.some(function (bits) { return bits & (LEFT_CONTROL | SHIFT | OPTION | COMMAND); })) alone = false;
    if (down) return false;
    var held = now - downAt;
    downAt = 0;
    return alone && held < TAP_MS && sinceOthers() > held + 2 * LOOK_MS; // it may have gone down just before we saw it
  }
  function pressed() { // Cmd+Comma, since the last look? This also keeps the note's window up to date.
    var hit = fake.press;
    fake.press = false;
    for (;;) {
      // -1 is "any event". Hot keys need all 64 bits of this mask, and JXA garbles $.NSEventMaskAny.
      var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(-1, $.NSDate.distantPast, $.NSDefaultRunLoopMode, true);
      if (!ev || ev.isNil()) return hit;
      if (Number(ev.type) === 14 && Number(ev.subtype) === 6) hit = true; else app.sendEvent(ev);
    }
  }

  // ---- starting Freefall

  var startedAt = 0, opener = null, hideAt = 0;       // hideAt: when the note goes; Infinity: it stays; 0: there is none
  function showNote(text, ms) {
    hideAt = ms ? Date.now() + ms : Infinity;
    if (testing) log('note: ' + text); else note.show(text);
  }
  function hideNote() {
    if (!hideAt) return;
    hideAt = 0;
    if (testing) log('note: gone'); else note.hide();
  }
  // With a locked screen, or while another user has the Mac, a key press may not start an AI that listens.
  function away() {
    if (testing) return fake.locked;
    var session = ObjC.deepUnwrap(ObjC.castRefToObject($.CGSessionCopyCurrentDictionary())) || {};
    return !session.kCGSSessionOnConsoleKey || !!session.CGSSessionScreenIsLocked;
  }
  function start(by) {
    if (startedAt || windowOpen() || away()) return;
    log(by + ': starting Freefall');
    startedAt = Date.now();
    showNote('\u{1FA82} Starting Freefall\u2026');
    if (!writeCommand()) { failed('I couldn\u2019t write ' + commandFile); return; }
    opener = $.NSTask.alloc.init;
    opener.executableURL = $.NSURL.fileURLWithPath(OPEN);
    opener.arguments = $(['-g', '-a', 'Terminal', commandFile]); // -g: the app you're using stays in front
    if (!opener.launchAndReturnError(null)) failed('Terminal didn\u2019t open.');
  }
  function writeCommand() { // what Terminal runs. Made again each time, so it's right even if somebody cleaned up the folder.
    var old = read(commandFile);
    if (old && old.indexOf(MARK) < 0) return false;
    var text = '#!/bin/zsh -f\n' + MARK + '. To remove it: freefall --shortcut off\n'
      + "exec '" + freefall.replace(/'/g, "'\\''") + "' --hands-free\n";
    FM.createDirectoryAtPathWithIntermediateDirectoriesAttributesError($(stateDir), true, $(), null);
    return $(text).writeToFileAtomicallyEncodingError($(commandFile), true, UTF8, null)
      && FM.setAttributesOfItemAtPathError($({ NSFilePosixPermissions: 448 /* rwx------ */ }), $(commandFile), null);
  }
  function failed(why) {
    log('Freefall did not start: ' + why);
    startedAt = 0;
    showNote('\u{1FA82} Freefall didn\u2019t start. ' + why, FAILED_MS);
  }

  // ---- the loop

  checkWindow(Date.now());
  log('ready');   // lib/freefall-shortcut waits for this
  for (var checkedAt = 0; ;) {
    $.NSThread.sleepForTimeInterval((haveKeys || hideAt ? LOOK_MS : CHECK_MS) / 1000);
    if (testing) readRequest();
    var now = Date.now(), keys = haveKeys ? modifiers() : [], by = haveKeys && tapped(keys, now) ? 'tap' : '';
    // Asking macOS for events costs far more than looking at the keys. So ask often only while Command is down.
    var check = now - checkedAt >= CHECK_MS;
    if ((check || keys.some(function (bits) { return bits & COMMAND; })) && pressed()) by = 'Cmd+Comma';
    if (by) start(by);
    if (!check) continue;
    checkedAt = now;
    checkWindow(now);
    if (startedAt && !opener.isRunning && Number(opener.terminationStatus)) failed('Terminal didn\u2019t open.');
    else if (startedAt && now - startedAt > START_MS) failed('Its Terminal window may say why.');
    if (hideAt && now > hideAt) hideNote();
  }
}
