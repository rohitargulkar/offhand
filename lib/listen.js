// Freefall listening box: hold the key, speak, let go to send.
//   osascript -l JavaScript listen.js RUN_DIR LAUNCHER_PID OWNER_FILE   wait for the key while Freefall runs
//   osascript -l JavaScript listen.js --preview [TEXT]                  show the box for a few seconds (layout check)
//
// While Freefall's interactive mode is open, this waits in the background. Three things open a small
// box at the bottom of the screen and start macOS Dictation in it: Cmd+Comma, the 🎤 key (once
// `freefall --mic-key on` has turned it into F18, a key that MacBook keyboards don't have), or a
// RUN_DIR/listen.request file (/voice). Your words appear as you speak. Letting go of the key sends
// them: the text goes to RUN_DIR/voice-task, which the launcher runs as a task. After a quick tap the
// box stays open instead, and the next tap sends. Return always sends; Esc, or clicking somewhere
// else, cancels. Nothing is ever sent by itself, even if Dictation stops.
//
// The box takes the keyboard without becoming the active app, so the app you were using stays in
// front and gets the keyboard back. While any Freefall on this Mac works on a task (its RUN_DIR/busy
// holds its process ID), the box doesn't open and Cmd+Comma goes to the app in front as usual, because
// the AI may need it to open an app's settings. Both keys are registered hot keys, which need no extra
// macOS permission. With several Freefall windows open, the newest one has them: OWNER_FILE holds the
// process ID of the listener that owns them.
//
// The log never contains what you said, only its length.
// For tests: FREEFALL_LISTEN_NO_MIC=1 leaves Dictation off, and a listen.request file that contains
// "down" or "up" stands for pressing the key or letting go of it.
// FREEFALL_CAPTIONS_RECORDABLE=1 lets screen recordings see the box, as with the captions.
ObjC.import('Cocoa');
ObjC.import('Carbon');
ObjC.import('CoreAudio');
ObjC.import('CoreGraphics');
ObjC.import('CoreServices');

ObjC.bindFunction('RegisterEventHotKey', ['int', ['unsigned int', 'unsigned int', 'unsigned long', 'void *', 'unsigned int', 'void **']]);
ObjC.bindFunction('UnregisterEventHotKey', ['int', ['void *']]);
ObjC.bindFunction('GetApplicationEventTarget', ['void *', []]);
ObjC.bindFunction('AudioObjectGetPropertyData', ['int', ['unsigned int', 'void *', 'unsigned int', 'void *', 'void *', 'void *']]);
ObjC.bindFunction('kill', ['int', ['int', 'int']]);

// A borderless panel normally can't take the keyboard; this one can.
ObjC.registerSubclass({
  name: 'FreefallListenPanel',
  superclass: 'NSPanel',
  methods: { canBecomeKeyWindow: { types: ['bool', []], implementation: function () { return true; } } }
});

var KEY = { esc: 53, ret: 36, enter: 76 };
var HOT_KEYS = [
  { name: '\u{1F3A4} (F18)', code: 79, modifiers: 0 },
  { name: 'Cmd+Comma', code: 43, modifiers: 256, onlyWhenIdle: true }
];
var COMMAND = 0x100000;       // the Command key in NSEvent.modifierFlags
var QUIET_MS = 120000;        // close by itself after two minutes without a new word
var HOLD_MS = 500;            // held at least this long, letting go sends; a shorter press is a tap
var DOUBLE_TAP_MS = 700;      // a second press this soon is a double tap, not "send"
var TAIL_MS = 250;            // keep listening this long after letting go, for the end of the last word
var W = 620, PAD = 18, TOP_H = 18, GAP = 8, LINE = 22, MAX_LINES = 8, LIFT = 56;
var FM = $.NSFileManager.defaultManager, UTF8 = $.NSUTF8StringEncoding;
var ENV = ObjC.deepUnwrap($.NSProcessInfo.processInfo.environment);

function rect(x, y, w, h) { return { origin: { x: x, y: y }, size: { width: w, height: h } }; }
function white(alpha) { return $.NSColor.colorWithCalibratedWhiteAlpha(1, alpha); }
function exists(p) { return FM.fileExistsAtPath($(p)); }
function remove(p) { if (exists(p)) FM.removeItemAtPathError($(p), null); }
function write(p, s) { return $(s).writeToFileAtomicallyEncodingError($(p), true, UTF8, null); }
function read(p) {
  var s = $.NSString.stringWithContentsOfFileEncodingError($(p), UTF8, null);
  return s && !s.isNil() ? s.js : '';
}
function log(s) {
  $.NSFileHandle.fileHandleWithStandardError.writeData($(new Date().toISOString() + ' ' + s + '\n').dataUsingEncoding(UTF8));
}
function alive(pid) { return pid > 0 && $.kill(pid, 0) === 0; }

// When Dictation starts, it looks for the window to write in by its app's ID. osascript has no ID, so
// Dictation would search for six seconds and give up. This gives this process one; the process ID in
// it keeps two Freefall windows apart. Apple doesn't document these two calls, so a macOS update may
// break them. The box then still opens for typing, but it can't hear you.
function takeAppID(pid) {
  var id = 'local.freefall.listen.' + pid;
  try {
    ObjC.bindFunction('_LSGetCurrentApplicationASN', ['id', []]);
    ObjC.bindFunction('_LSSetApplicationInformationItem', ['int', ['int', 'id', 'id', 'id', 'void *']]);
    $._LSSetApplicationInformationItem(-2, $._LSGetCurrentApplicationASN(), $('CFBundleIdentifier'), $(id), $());
  } catch (e) {}
  var now = $.NSRunningApplication.currentApplication.bundleIdentifier;
  return !now.isNil() && now.js === id;
}

// ---------------------------------------------------------------- is the microphone on?

function hexLE(n) { // a 32-bit number as little-endian hex
  var h = '';
  for (var i = 0; i < 4; i++) h += ('0' + ((n >>> (8 * i)) & 255).toString(16)).slice(-2);
  return h;
}
function fourChars(s) {
  return ((s.charCodeAt(0) << 24) | (s.charCodeAt(1) << 16) | (s.charCodeAt(2) << 8) | s.charCodeAt(3)) >>> 0;
}
function bytes(hex) { // JXA has no byte buffers of its own; an old-style property list makes one from hex
  return $.NSMutableData.dataWithData($.NSPropertyListSerialization.propertyListWithDataOptionsFormatError(
    $('<' + hex + '>').dataUsingEncoding(UTF8), 1, null, null));
}
function audioNumber(object, selector, qualifier) { // a 32-bit Core Audio property, or 0
  var address = bytes(hexLE(fourChars(selector)) + hexLE(fourChars('glob')) + hexLE(0));
  var size = bytes(hexLE(4)), value = bytes(hexLE(0)), q = qualifier ? bytes(hexLE(qualifier)) : null;
  if ($.AudioObjectGetPropertyData(object, address.mutableBytes, q ? 4 : 0, q ? q.mutableBytes : $(),
    size.mutableBytes, value.mutableBytes) !== 0) return 0;
  var m = /0x([0-9a-f]{8})/.exec(value.description.js);
  return m ? parseInt(m[1].slice(6, 8) + m[1].slice(4, 6) + m[1].slice(2, 4) + m[1].slice(0, 2), 16) : 0;
}
function micOn() { // is any app listening to the default microphone? Only reads its state.
  var device = audioNumber(1, 'dIn ');
  return !!device && audioNumber(device, 'gone') !== 0;
}
// macOS's own calls to end Dictation and to ask for its state; Apple doesn't document them. AppKit's
// stopDictation: can't be used: it learns from the Start/Stop Dictation menu item whether Dictation is
// on, and in an app without that menu it always starts it. These two only reach Dictation in our box.
ObjC.bindFunction('TSMProcessIronwoodSessionAction', ['int', ['unsigned int', 'int']]);
ObjC.bindFunction('TSMGetIronwoodSessionState', ['bool', ['id *']]);
var IDLE = 0, LISTENING = 2, CHANGING = 4, SWITCHED_OFF = 8, UNKNOWN = -1;
function endDictation(keepWords) {
  try { return $.TSMProcessIronwoodSessionAction(fourChars(keepWords ? 'dsmp' : 'dssh'), 0); } catch (e) { return UNKNOWN; }
}
function dictationState() { // one of the numbers above
  try { var r = Ref(); return $.TSMGetIronwoodSessionState(r) ? Number(ObjC.unwrap(r[0])) : UNKNOWN; } catch (e) { return UNKNOWN; }
}
function dictationOn() { // is it macOS Dictation that is using the microphone?
  var apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier($('com.apple.inputmethod.ironwood'));
  if (!Number(apps.count)) return false;
  var process = audioNumber(1, 'id2p', Number(apps.objectAtIndex(0).processIdentifier));
  return !!process && audioNumber(process, 'piri') !== 0;
}

// ---------------------------------------------------------------- the box

function makeBox() {
  var panel = $.FreefallListenPanel.alloc.initWithContentRectStyleMaskBackingDefer(
    rect(0, 0, W, 100), 128 /* borderless + non-activating */, 2, false);
  panel.opaque = false;
  panel.backgroundColor = $.NSColor.clearColor;
  panel.level = 101;                              // above the captions
  panel.hasShadow = true;
  panel.hidesOnDeactivate = false;
  panel.becomesKeyOnlyIfNeeded = false;
  panel.collectionBehavior = 1 | 16 | 64 | 256;   // every Space, stays put, not in Cmd-`, over full-screen apps
  panel.sharingType = ENV.FREEFALL_CAPTIONS_RECORDABLE === '1' ? 1 : 0;

  var back = $.NSBox.alloc.initWithFrame(rect(0, 0, W, 100));
  back.boxType = 4; back.borderWidth = 0; back.cornerRadius = 16; back.titlePosition = 0;
  back.contentViewMargins = { width: 0, height: 0 };
  back.fillColor = $.NSColor.colorWithCalibratedWhiteAlpha(0, 0.88);
  panel.contentView = back;

  function label(size, weight, alpha) {
    var l = $.NSTextField.labelWithString($(''));
    l.font = $.NSFont.systemFontOfSizeWeight(size, weight);
    l.textColor = white(alpha);
    back.contentView.addSubview(l);
    return l;
  }
  var status = label(13, 0.3, 0.95), help = label(12, 0, 0.6), placeholder = label(17, 0, 0.35);
  placeholder.stringValue = $('Say what you want done\u2026');

  var scroll = $.NSScrollView.alloc.initWithFrame(rect(PAD, PAD, W - 2 * PAD, LINE));
  scroll.drawsBackground = false; scroll.hasVerticalScroller = false; scroll.borderType = 0;
  var tv = $.NSTextView.alloc.initWithFrame(rect(0, 0, W - 2 * PAD, LINE));
  tv.richText = false;
  tv.drawsBackground = false;
  tv.textContainerInset = { width: 0, height: 0 };
  tv.textContainer.lineFragmentPadding = 2;
  tv.textContainer.widthTracksTextView = true;
  tv.verticallyResizable = true; tv.horizontallyResizable = false;
  tv.minSize = { width: 0, height: LINE }; tv.maxSize = { width: W, height: 100000 };
  tv.font = $.NSFont.systemFontOfSizeWeight(17, 0);
  tv.textColor = white(1);
  tv.insertionPointColor = white(1);
  scroll.documentView = tv;
  back.contentView.addSubview(scroll);

  var messageOnly = false;
  function text() { return tv.string.js; }
  function layout() {
    var textH = 0;
    if (!messageOnly) {
      tv.layoutManager.ensureLayoutForTextContainer(tv.textContainer);
      var used = Number(tv.layoutManager.usedRectForTextContainer(tv.textContainer).size.height);
      textH = Math.min(Math.max(LINE, Math.ceil(used)), LINE * MAX_LINES);
    }
    var H = PAD + TOP_H + (textH ? GAP + textH : 0) + PAD;
    var screen = $.NSScreen.screens.objectAtIndex(0), f = screen.frame, v = screen.visibleFrame;
    panel.setFrameDisplay(rect(Math.round(Number(f.origin.x) + (Number(f.size.width) - W) / 2),
      Math.round(Number(v.origin.y) + LIFT), W, H), true);
    help.sizeToFit;
    var helpW = Math.ceil(Number(help.frame.size.width));
    status.frame = rect(PAD, H - PAD - TOP_H, W - 2 * PAD - (helpW ? helpW + 8 : 0), TOP_H);
    help.frame = rect(W - PAD - helpW, H - PAD - TOP_H, helpW, TOP_H);
    scroll.frame = rect(PAD, PAD, W - 2 * PAD, textH || LINE);
    placeholder.frame = rect(PAD, PAD - 1, W - 2 * PAD, LINE);
    scroll.hidden = messageOnly;
    placeholder.hidden = messageOnly || text() !== '';
  }
  return {
    panel: panel, view: tv, text: text, layout: layout,
    say: function (statusText, helpText) { status.stringValue = $(statusText); help.stringValue = $(helpText || ''); layout(); },
    mode: function (onlyMessage) { messageOnly = onlyMessage; panel.ignoresMouseEvents = onlyMessage; },
    clear: function () { tv.string = $(''); }
  };
}

// ---------------------------------------------------------------- main

function run(argv) {
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1); // accessory: no Dock icon
  app.finishLaunching;
  var me = Number($.NSProcessInfo.processInfo.processIdentifier);
  var hasID = takeAppID(me);  // before the box first appears, because Dictation remembers the ID it saw first
  var box = makeBox(), panel = box.panel;

  function nextEvent(seconds) {
    // -1 is "any event". Hot keys need all 64 bits of this mask, and JXA garbles $.NSEventMaskAny.
    var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(
      -1, $.NSDate.dateWithTimeIntervalSinceNow(seconds), $.NSDefaultRunLoopMode, true);
    return ev && !ev.isNil() ? ev : null;
  }

  if (argv[0] === '--preview') {
    if (argv[1]) box.view.string = $(argv[1]);
    box.say('\u{1F3A4} Listening\u2026', 'Let go to send  \u00b7  Esc cancels');
    panel.orderFrontRegardless;
    log('window ' + Number(panel.windowNumber));
    for (var until = Date.now() + 4000; Date.now() < until;) { var e = nextEvent(0.05); if (e) app.sendEvent(e); }
    return;
  }

  var dir = argv[0], launcher = Number(argv[1]), ownerFile = argv[2];
  var requestFile = dir + '/listen.request', outFile = dir + '/voice-task', captionFile = dir + '/caption';
  var stateDir = ownerFile.replace(/\/[^\/]*$/, '');
  var useMic = ENV.FREEFALL_LISTEN_NO_MIC !== '1';

  function working() { // is this Freefall, or another one, running a task?
    if (exists(dir + '/busy')) return true;
    var names = ObjC.deepUnwrap(FM.contentsOfDirectoryAtPathError($(stateDir), null)) || [];
    return names.some(function (n) { return /^run\./.test(n) && alive(Number(read(stateDir + '/' + n + '/busy'))); });
  }

  // The hot keys belong to one listener at a time: the newest, or another once that one is gone.
  var haveKeys = false, keyRefs = [], lent = false;
  function takeKey(k, i) {
    var ref = Ref(), id = (i + 1) * 4294967296 + fourChars('FRFL');
    var err = $.RegisterEventHotKey(k.code, k.modifiers, id, $.GetApplicationEventTarget(), 0, ref);
    if (err === 0) keyRefs[i] = ref[0];
    else log('could not register ' + k.name + ' (error ' + err + ')');
    return err === 0;
  }
  function dropKey(k, i) { if (keyRefs[i]) $.UnregisterEventHotKey(keyRefs[i]); keyRefs[i] = null; }
  function takeKeys() {
    haveKeys = true; lent = false;
    var names = HOT_KEYS.filter(takeKey).map(function (k) { return k.name; });
    log(names.length ? 'ready: this window has ' + names.join(' and ') : 'no hot key could be registered');
  }
  function dropKeys() {
    HOT_KEYS.forEach(dropKey);
    haveKeys = false;
    log('another Freefall window has the keys now');
  }
  function lendKeys(busy) { // gives Cmd+Comma back to the other apps while a task runs
    if (!haveKeys || busy === lent) return;
    lent = busy;
    HOT_KEYS.forEach(function (k, i) { if (k.onlyWhenIdle) { if (busy) dropKey(k, i); else takeKey(k, i); } });
    log(busy ? 'a task is running: Cmd+Comma works as usual' : 'Cmd+Comma opens the box again');
  }
  function checkOwner() {
    var owner = Number(read(ownerFile)) || 0;
    if (owner !== me) {
      if (alive(owner)) { if (haveKeys) dropKeys(); return; }
      write(ownerFile, String(me));
    }
    if (!haveKeys) takeKeys();
  }
  if (useMic && !hasID) log('macOS gave this window no app ID, so Dictation will not hear anything in it');
  write(ownerFile, String(me));
  checkOwner();

  var open = false, retakes = 0, frontApp = 0;
  var openedAt = 0, changedAt = 0, shownAt = 0, lastText = '', messageUntil = 0, checkedAt = Date.now();
  var held = false, heldSince = 0, firstPress = false; // is the key down, since when, and is it the press that opened the box?
  var withCommand = false;                             // was Command down with it?
  var mic = 'off', micInUse = false, askedAt = 0;      // off, starting, on or paused; did another app use the microphone before?
  var state = UNKNOWN;                                 // Dictation's own state when last seen
  var checkOffAt = 0;                                  // when to check that closing the box left no Dictation on

  function frontPid() { return Number($.NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier); }
  function takeKeyboard() { panel.makeKeyAndOrderFront($()); panel.makeFirstResponder(box.view); }
  function message(s) { // a short note without a text field; it never takes the keyboard
    box.mode(true); box.say(s, '');
    panel.orderFrontRegardless;
    messageUntil = Date.now() + 2500;
  }
  function start(byKey) {
    if (working()) { message('\u23F3 Freefall is still working. Stop that task or let it finish, then try again.'); return; }
    remove(outFile);
    if (exists(captionFile)) write(captionFile, 'hide\n');
    open = true; retakes = 0; messageUntil = 0;
    openedAt = changedAt = heldSince = Date.now(); shownAt = 0; lastText = '';
    held = firstPress = byKey;
    mic = 'off'; state = UNKNOWN; askedAt = checkOffAt = 0; micInUse = useMic && micOn();
    frontApp = frontPid();
    box.clear(); box.mode(false);
    showState();
    takeKeyboard();
    log('opened by ' + (byKey ? 'key' : 'request') + '; has the keyboard: ' + (panel.isKeyWindow ? 'yes' : 'no')
      + (micInUse ? '; another app is using the microphone' : ''));
  }

  function listening() { return dictationOn() || (!micInUse && micOn()); }
  function startMic() { mic = 'starting'; askedAt = Date.now(); app.startDictation($()); }
  function checkMic() { // follows Dictation as it starts, and in case it stops by itself
    if (mic === 'off') return;
    var on = listening(), s = dictationState();
    if (s !== state) { state = s; log('Dictation state ' + s + ' after ' + (Date.now() - openedAt) + ' ms'); }
    if (on && mic === 'starting') log('microphone on after ' + (Date.now() - openedAt) + ' ms' + (dictationOn() ? ' (Dictation)' : ''));
    if (on) mic = 'on';
    else if (mic === 'on' && s !== LISTENING && s !== CHANGING) { mic = 'paused'; log('Dictation stopped by itself'); }
  }
  // Ends Dictation while the box still has the keyboard, and waits until the microphone is off. A start
  // that is still on its way would otherwise land in the app behind. Returns true if Esc was pressed.
  function stopMic(keepWords) {
    if (mic === 'off' || !panel.isKeyWindow) return false; // without the keyboard, Dictation has already ended here
    if (mic === 'starting') wait(askedAt + 500 - Date.now(), function () { return dictationState() > IDLE || listening(); });
    var t0 = Date.now(), sentAt = 0, tries = 0;
    var esc = wait(2500, function () {
      var s = dictationState(), busy = s === LISTENING || s === CHANGING || listening();
      if (tries === 0 || (busy && tries < 3 && Date.now() - sentAt > 700)) { endDictation(keepWords); sentAt = Date.now(); tries++; return false; }
      return !busy;
    });
    log(listening() ? 'the microphone is still on after ' + tries + ' stops' : 'microphone off after ' + (Date.now() - t0) + ' ms');
    return esc;
  }
  // Keeps the box going until done() or the time is up. Keys typed meanwhile are dropped; Esc makes it return true.
  function wait(ms, done) {
    var esc = false;
    for (var end = Date.now() + ms; Date.now() < end && !esc && !done();) {
      var ev = nextEvent(0.03);
      if (ev && Number(ev.type) !== 10) app.sendEvent(ev);
      else if (ev && Number(ev.keyCode) === KEY.esc) esc = true;
    }
    return esc;
  }
  function settled() { // a test for wait(): have the last words arrived? They may come just after Dictation has ended.
    var t0 = Date.now(), since = t0, last = box.text();
    return function () {
      var now = box.text(), t = Date.now();
      if (now !== last || box.view.hasMarkedText) { last = now; since = t; box.layout(); }
      return t - since > 300 && (now !== '' || t - t0 > 1200);
    };
  }

  function finish(action, why) {
    var heard = mic === 'on' || mic === 'paused';
    if (action === 'send') {
      box.say('Sending\u2026', 'Esc cancels');
      if (mic === 'on' && wait(TAIL_MS, function () { return false; })) action = 'cancel';
    }
    if (stopMic(action === 'send')) action = 'cancel';
    if (action === 'send' && heard && wait(2500, settled())) action = 'cancel';
    var text = box.text().replace(/\s+/g, ' ').trim();
    if (mic !== 'off') checkOffAt = Date.now() + 1500;
    open = held = false; mic = 'off';
    panel.orderOut($());
    box.clear();
    log((action === 'send' ? (text ? 'sent ' + text.length + ' characters' : 'nothing to send') : 'cancelled')
      + (why ? ': ' + why : '') + (useMic && !heard ? '; the microphone never came on' : ''));
    if (action !== 'send') return;
    if (text) write(outFile, text);
    else message('\u{1F3A4} I didn\u2019t catch anything. Hold the key and try again.');
  }
  function showState() {
    var help = (held ? 'Let go to send' : firstPress ? 'Press the key again to send' : 'Return sends') + '  \u00b7  Esc cancels';
    if (!useMic) box.say('Type your task', help);
    else if (mic === 'on') box.say('\u{1F3A4} Listening\u2026', help);
    else if (mic === 'paused') box.say('\u{1F3A4} Paused', help);
    else if (state === SWITCHED_OFF) box.say('Dictation is off. Turn it on in System Settings \u2192 Keyboard.', 'Esc closes');
    else if (Date.now() - openedAt < 4000) box.say('\u{1F3A4} Starting the microphone\u2026', help);
    else box.say('The microphone didn\u2019t start', 'Type instead, Return sends  \u00b7  Esc cancels');
  }

  for (;;) {
    var down = false, up = false, asked = false, action = '', why = '';
    for (var ev = nextEvent(open ? 0.03 : 0.25); ev; ev = nextEvent(0)) {
      var type = Number(ev.type), code = type === 10 ? Number(ev.keyCode) : -1, hot = type === 14 ? Number(ev.subtype) : 0;
      if (hot === 6) { down = true; withCommand = !!(Number($.NSEvent.modifierFlags) & COMMAND); }  // our hot key went down
      else if (hot === 9) up = true;                                                                // and was let go
      else if (open && type === 12) continue;   // Shift, Command and so on by themselves: nothing Dictation should see
      else if (open && code === KEY.esc) action = 'cancel';
      else if (open && (code === KEY.ret || code === KEY.enter)) action = action || 'send';
      else app.sendEvent(ev);
    }
    if (exists(requestFile)) {
      var word = read(requestFile).trim();
      remove(requestFile);
      if (word === 'down') { down = true; withCommand = false; } else if (word === 'up') up = true; else asked = true;
    }
    if (held && withCommand && !(Number($.NSEvent.modifierFlags) & COMMAND)) up = true;  // letting go of Command first counts too
    var now = Date.now();

    if (!open) {
      lendKeys(working());
      if (down || asked) { start(down); down = asked = false; }
      else if (messageUntil && now > messageUntil) { messageUntil = 0; panel.orderOut($()); }
      if (!open && checkOffAt && now > checkOffAt) { checkOffAt = 0; if (listening()) log('the microphone is still on after the box closed'); }
    }
    if (open) {
      if ((down || asked) && now - openedAt > DOUBLE_TAP_MS) {
        if (asked || box.text().trim()) action = action || 'send';
        else { held = true; heldSince = now; firstPress = false; shownAt = 0; } // nothing said yet: hold to talk, or tap to close
      }
      if (up && held) {
        held = false; shownAt = 0;
        // A tap that opened the box leaves it open. So does letting go before the microphone was on: nothing was heard yet.
        if (!firstPress || (now - heldSince >= HOLD_MS && mic !== 'starting')) { action = action || 'send'; why = why || 'let go of the key'; }
      }
      if (useMic && mic === 'off' && now - openedAt > 80) startMic();
      var text = box.text();
      if (text !== lastText) { lastText = text; changedAt = now; box.layout(); }
      if (!action && now - shownAt > 150) {
        shownAt = now;
        checkMic();
        showState();
        if (!panel.isKeyWindow && now - openedAt > 400) {
          // Clicking elsewhere or switching apps cancels. If something else took the keyboard, take it back.
          if ($.CGEventSourceSecondsSinceLastEventType(0, 1) < 1 || frontPid() !== frontApp || retakes >= 3) {
            action = 'cancel'; why = 'the keyboard went to another window';
          } else { retakes++; log('took the keyboard back'); takeKeyboard(); }
        }
      }
      if (!action && now - changedAt > QUIET_MS) { action = 'cancel'; why = 'two quiet minutes'; }
      if (action) finish(action, why);
    }

    if (now - checkedAt > 1000) {
      checkedAt = now;
      if (!exists(dir) || !alive(launcher)) {
        if (open) finish('cancel', 'Freefall closed');
        if (Number(read(ownerFile)) === me) remove(ownerFile);
        return;
      }
      checkOwner();
    }
  }
}
