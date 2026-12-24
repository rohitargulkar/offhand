// Freefall captions: shows what the AI is saying as a caption near the bottom of the screen,
// white text on a dark rounded background, floating above other windows.
//   osascript -l JavaScript captions.js CAPTION_FILE LAUNCHER_PID
//
// CAPTION_FILE holds a mode line ("live", "end" or "hide") followed by the text. The launcher and
// the printer rewrite it; this process shows each new text. A "live" caption stays up until the
// next one; an "end" caption goes away after a few seconds. Clicks pass straight through the
// caption, it never takes keyboard focus, and it is left out of screenshots, so the AI never
// sees its own words covering the screen. FREEFALL_CAPTIONS_RECORDABLE=1 lets screenshots and
// screen recordings include it (and then the AI sees it too).
// It exits once the launcher is gone and nothing is left to show.
ObjC.import('Cocoa');

var LINGER_MS = 6000;   // how long an "end" caption stays up
var MAX_TEXT_W = 720;   // widest the text gets, in points
var MAX_LINES = 3;
var PAD_X = 20, PAD_Y = 12;
var LIFT = 56;          // gap between the caption and the bottom of the usable screen (above the Dock)

function rect(x, y, w, h) { return { origin: { x: x, y: y }, size: { width: w, height: h } }; }

// NSTextAlignment numbers differ by chip: centre is 1 on Apple silicon but 2 on Intel, and the
// JavaScript bridge only knows the Intel numbers. Ask the system which chip this is.
function centreAlignment() {
  try {
    var t = $.NSTask.alloc.init, p = $.NSPipe.pipe;
    t.executableURL = $.NSURL.fileURLWithPath('/usr/bin/uname');
    t.arguments = $(['-m']);
    t.standardOutput = p;
    if (!t.launchAndReturnError(null)) return 2;
    var d = p.fileHandleForReading.readDataToEndOfFile;
    t.waitUntilExit;
    return $.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding).js.trim() === 'arm64' ? 1 : 2;
  } catch (e) { return 2; }
}

function alive(pid) {
  var t = $.NSTask.alloc.init;
  t.executableURL = $.NSURL.fileURLWithPath('/bin/kill');
  t.arguments = $(['-0', pid]);
  t.standardError = $.NSFileHandle.fileHandleWithNullDevice;
  if (!t.launchAndReturnError(null)) return true;
  t.waitUntilExit;
  return Number(t.terminationStatus) === 0;
}

function run(argv) {
  var file = argv[0], launcher = String(argv[1] || '');
  var dir = file.replace(/\/[^\/]+$/, '');
  var FM = $.NSFileManager.defaultManager, UTF8 = $.NSUTF8StringEncoding;
  var recordable = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('FREEFALL_CAPTIONS_RECORDABLE')) === '1';

  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy(1); // accessory: no Dock icon, never becomes the active app

  var panel = $.NSPanel.alloc.initWithContentRectStyleMaskBackingDefer(
    rect(0, 0, 300, 50), 128 /* borderless + non-activating */, 2 /* buffered */, false);
  panel.opaque = false;
  panel.backgroundColor = $.NSColor.clearColor;
  panel.level = 25;                              // above normal and floating windows
  panel.ignoresMouseEvents = true;               // clicks go to whatever is underneath
  panel.hasShadow = true;
  panel.hidesOnDeactivate = false;
  panel.collectionBehavior = 1 | 16 | 64 | 256;  // every Space, stays put, not in Cmd-Tab, over full-screen apps
  panel.sharingType = recordable ? 1 : 0;        // 0 = NSWindowSharingNone: not in screenshots

  var box = $.NSBox.alloc.initWithFrame(rect(0, 0, 300, 50));
  box.boxType = 4;                               // custom: plain filled rounded rectangle
  box.borderWidth = 0;
  box.cornerRadius = 14;
  box.titlePosition = 0;
  box.contentViewMargins = { width: 0, height: 0 };
  box.fillColor = $.NSColor.colorWithCalibratedWhiteAlpha(0, 0.82);

  var font = $.NSFont.systemFontOfSizeWeight(17, 0.3); // semibold
  var lineH = Math.ceil(Number($.NSLayoutManager.alloc.init.defaultLineHeightForFont(font)));
  var label = $.NSTextField.wrappingLabelWithString($(''));
  label.font = font;
  label.textColor = $.NSColor.whiteColor;
  label.alignment = centreAlignment();
  label.maximumNumberOfLines = MAX_LINES;
  label.cell.truncatesLastVisibleLine = true;
  box.contentView.addSubview(label);
  panel.contentView = box;

  var shown = null, visible = false, hideAt = 0, gone = false, tick = 0;

  function show(text) {
    label.stringValue = $(text);
    var sz = label.cell.cellSizeForBounds(rect(0, 0, MAX_TEXT_W, 10000));
    var tw = Math.min(MAX_TEXT_W, Math.ceil(Number(sz.width)) + 2);
    var th = Math.min(Math.ceil(Number(sz.height)), lineH * MAX_LINES + 2);
    var w = tw + 2 * PAD_X, h = th + 2 * PAD_Y;
    var scr = $.NSScreen.screens.objectAtIndex(0), f = scr.frame, vf = scr.visibleFrame;
    var x = Math.round(Number(f.origin.x) + (Number(f.size.width) - w) / 2);
    var y = Math.round(Number(vf.origin.y) + LIFT);
    panel.setFrameDisplay(rect(x, y, w, h), false);
    box.frame = rect(0, 0, w, h);
    label.frame = rect(PAD_X, PAD_Y, tw, th);
    box.needsDisplay = true;
    if (!visible) { panel.orderFrontRegardless; visible = true; }
    panel.display;
  }
  function hide() {
    if (visible) { panel.orderOut($()); visible = false; }
    hideAt = 0;
  }

  for (;;) {
    // Keep the app responsive: hand any queued events to AppKit.
    for (;;) {
      var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(0xFFFFFFFF, $.NSDate.distantPast, $.NSDefaultRunLoopMode, true);
      if (!ev || ev.isNil()) break;
      app.sendEvent(ev);
    }

    if (!gone && !FM.fileExistsAtPath($(dir))) gone = true;
    if (!gone) {
      var s = $.NSString.stringWithContentsOfFileEncodingError($(file), UTF8, null);
      var txt = s.isNil() ? '' : s.js;
      if (txt !== shown) {
        shown = txt;
        var nl = txt.indexOf('\n');
        var mode = (nl < 0 ? txt : txt.slice(0, nl)).trim();
        var body = nl < 0 ? '' : txt.slice(nl + 1).trim();
        if (!body || mode === 'hide') hide();
        else { show(body); hideAt = mode === 'end' ? Date.now() + LINGER_MS : 0; }
      }
    }
    if (hideAt && Date.now() >= hideAt) hide();
    if (launcher && ++tick % 20 === 0 && !gone && !alive(launcher)) gone = true;
    if (gone && !(visible && hideAt)) { hide(); return; } // let a final caption finish, then leave

    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.1));
  }
}
