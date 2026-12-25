// Freefall captions: shows what the AI is saying as a caption near the bottom of the screen,
// white text on a dark rounded background, floating above other windows.
//   osascript -l JavaScript captions.js CAPTION_FILE LAUNCHER_PID
//
// CAPTION_FILE holds a mode line ("live", "end" or "hide") followed by the text. The launcher and
// the printer rewrite it; this process shows each new text. A long text runs like subtitles: one
// caption after another, each up long enough to read and with its number in front: "(1/4) ". The last caption of a "live" text stays up
// until the next text; the last one of an "end" text goes away after a few seconds. A new text or
// "hide" takes over at once, whatever is still waiting. In the text, a line break ends a paragraph,
// and a no-break space keeps two words in the same caption.
//
// If the round button is there (lib/button.swift), that shows the captions, in a bubble beside it: this process then only cuts
// and times them, and hands each one over in the file "said". Without the button, it shows them by itself.
//
// Clicks pass straight through the caption, it never takes keyboard focus, and it is left out of
// screenshots, so the AI never sees its own words covering the screen.
// FREEFALL_CAPTIONS_RECORDABLE=1 lets screenshots and screen recordings include it (and then the AI
// sees it too). It exits once the launcher is gone and nothing is left to show.
ObjC.import('Cocoa');

var MAX_CHARS = 170;    // longest caption
var CHARS_PER_S = 17;   // reading speed: a caption stays up 1 second plus 1 second per 17 characters,
var MIN_MS = 2500;      // and at least this long
var SOONER_MS = 1500;   // but this much shorter if another part follows
var LINGER_MS = 6000;   // the last caption of an "end" text stays up at least this long
var MAX_TEXT_W = 720;   // widest the text gets, in points
var MAX_LINES = 3;
var PAD_X = 20, PAD_Y = 12;
var LIFT = 56;          // gap between the caption and the bottom of the usable screen (above the Dock)

// ---------------------------------------------------------------- cutting a text into captions

// What a cut costs. The cheapest set of cuts wins: at the end of a sentence if possible, else at a
// comma or dash, else at a space. Only a word too long for one caption is ever cut itself.
var CUT = { paragraph: 0, sentence: 40, clause: 250, space: 2000, inside: 3000 };
var CAPTION = 100;                             // each caption costs a little, so short sentences share one
var TINY = { sentence: 400, leftover: 2200 };  // a caption of one or two words: a whole sentence ("Done.") or a rest

var EMOJI = /(?:\p{Extended_Pictographic}|\p{Emoji_Modifier}|\p{Regional_Indicator}|[\u200D\uFE0F\u20E3 ])+$/u; // one or more at the end
var SENTENCE_END = /[.!?\u2026\u3002\uFF01\uFF1F]["'\u201C\u201D\u2019\u00BB)\]]*$/;
var CLAUSE_END = /[,;:\u2013\u2014\u3001\uFF0C\uFF1A\uFF1B]["'\u201C\u201D\u2019\u00BB)\]]*$|^-+$/;
var SHORT_FORM = /^["'(\u201C\u2018\u201E\u00AB]*(?:(?:\p{L}\.)+|(?:Mr|Mrs|Ms|Dr|Prof|St|Mt|vs)\.)$/iu;
var LINKING_WORD = /^(?:and|or|but|so|because|which|who|that|when|while|where|if|then|than|as|to|for|from|with|without|in|into|on|at|by|of|about|after|before)$/i;

// The words of TEXT, each with the gap after it (a space or nothing) and the cost of a cut there.
function words(text, limit) {
  var list = [];
  text.split('\n').forEach(function (paragraph) {
    var first = list.length;
    paragraph.split(' ').forEach(function (w) {
      if (!w) return;
      if (list.length > first && !w.replace(EMOJI, '')) { list[list.length - 1].text += ' ' + w; return; } // an emoji stays with the word before it
      var bits = w.length > limit ? pieces(w) : w.match(/[^\u2014]+\u2014*|\u2014+/g);
      bits.forEach(function (bit, i) { list.push({ text: bit, gap: i < bits.length - 1 ? '' : ' ' }); });
    });
    for (var i = first; i < list.length; i++) list[i].cut = i < list.length - 1 ? cutCost(list[i], list[i + 1].text) : CUT.paragraph;
  });
  return list;
}
function cutCost(word, next) {
  var w = word.text.replace(EMOJI, '');
  if (!word.gap && !/[\u2014\u3001\u3002\uFF01\uFF0C\uFF1A\uFF1B\uFF1F]$/.test(w)) return CUT.inside;
  if (SENTENCE_END.test(w) && !abbreviated(w, next)) return CUT.sentence;
  var cost = CLAUSE_END.test(w) || /^[(\[]/.test(next) ? CUT.clause : CUT.space;
  return cost - (LINKING_WORD.test(next) ? 5 : 0); // "opened the page | and pressed play" reads better than "opened the | page"
}
// "Dr. Smith", "at 9 a.m. today" and "Dec. 28": no sentence ends at these dots.
function abbreviated(w, next) {
  return SHORT_FORM.test(w) || /^["'(\u201C\u2018\u201E\u00AB]*\p{Ll}/u.test(next) || (/^\D{1,5}\.$/.test(w) && /^\d/.test(next));
}
// A word too long for one caption, such as a file path, in pieces: cut after a / or - and the like,
// never inside an emoji.
function pieces(w) {
  var out = [];
  w.match(/[^\/\\\-_.,;:?&=\u3001\u3002\uFF01\uFF0C\uFF1A\uFF1B\uFF1F]+[\/\\\-_.,;:?&=\u3001\u3002\uFF01\uFF0C\uFF1A\uFF1B\uFF1F]*|./g).forEach(function (bit) {
    while (bit.length > 40) {
      var at = Number($(bit).rangeOfComposedCharacterSequenceAtIndex(40).location) || 40;
      out.push(bit.slice(0, at));
      bit = bit.slice(at);
    }
    out.push(bit);
  });
  return out;
}

// TEXT as a list of captions of at most LIMIT characters.
function split(text, limit) {
  var w = words(text, limit), best = [0], from = [0]; // best[n]: the lowest cost of captions for the first n words
  for (var end = 1; end <= w.length; end++) {
    best[end] = Infinity;
    for (var start = end - 1, len = 0; start >= 0; start--) {
      len += w[start].text.length + (start < end - 1 ? w[start].gap.length : 0);
      if (len > limit && start < end - 1) break;
      var cost = best[start] + CAPTION + 30 * Math.pow(1 - len / limit, 2) + (end < w.length ? w[end - 1].cut : 0);
      if (end - start <= 2 && len <= 30 && w.length > 2) {
        var whole = (!start || w[start - 1].cut <= CUT.sentence) && w[end - 1].cut <= CUT.sentence;
        cost += whole ? TINY.sentence : TINY.leftover;
      }
      if (cost < best[end]) { best[end] = cost; from[end] = start; }
    }
  }
  var out = [];
  for (var n = w.length; n > 0; n = from[n]) {
    out.unshift(w.slice(from[n], n).map(function (x) { return x.text + x.gap; }).join('').trim());
  }
  return out;
}

function readingTime(text) { return Math.max(MIN_MS, 1000 + text.length * 1000 / CHARS_PER_S); }
// How long it stays up: a part of a longer answer moves on to the next one sooner.
function stay(text, last) { return last ? readingTime(text) : Math.max(MIN_MS, readingTime(text) - SOONER_MS); }

// TEXT as captions of at most LIMIT characters with their numbers in front, "(1/4) ", so that you know how much is still to
// come. One alone has none.
function numbered(text, limit) {
  var list = split(text, limit), n;
  if (list.length < 2) return list;
  do { // with the numbers, it may take more captions, and "(10/12) " is longer than "(1/9) "
    n = list.length;
    list = split(text, limit - number(n, n).length);
  } while (number(list.length, list.length).length > number(n, n).length);
  return list.map(function (c, i) { return number(i + 1, list.length) + c; });
}
function marked(caption, mark) { return caption.replace(/^(\(1\/\d+\) )?/, '$1' + mark); } // the mark comes after the number
function number(i, n) { return '(' + i + '/' + n + ') '; }

// ---------------------------------------------------------------- the caption window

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

  var seen = null;                       // the caption file, as last read
  var mode = '', mark = '', text = '';   // what it says; the mark is a ✅ or the like in front of the text
  var parts = [], at = 0, since = 0;     // the text's captions, which one is up, and since when
  var visible = false, handed = false, gone = false, tick = 0;

  function hasButton() { // its file holds its process ID
    var s = $.NSString.stringWithContentsOfFileEncodingError($(dir + '/button'), UTF8, null), pid = s.isNil() ? 0 : parseInt(s.js, 10);
    return pid > 0 && alive(String(pid));
  }
  function deliver(text) {
    if (!hasButton()) { show(text); return; }
    takeDown();
    $(text).writeToFileAtomicallyEncodingError($(dir + '/said'), true, UTF8, null); handed = true;
  }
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
    if (handed) { FM.removeItemAtPathError($(dir + '/said'), null); handed = false; }
    takeDown();
  }
  function takeDown() {
    if (visible) { panel.orderOut($()); visible = false; }
  }
  function put(i) { at = i; since = Date.now(); deliver(parts[i]); }
  function clear() { text = ''; parts = []; hide(); }
  function fits(t) {
    label.maximumNumberOfLines = 0;
    label.stringValue = $(t);
    var h = Number(label.cell.cellSizeForBounds(rect(0, 0, MAX_TEXT_W, 10000)).height);
    label.maximumNumberOfLines = MAX_LINES;
    return h <= lineH * MAX_LINES + 2;
  }
  function captions(t) { // wide letters, such as Japanese ones, fill the lines sooner: then use fewer
    for (var limit = MAX_CHARS - 3; ; limit = Math.round(limit * 0.8)) { // - 3: room for a mark, which may come later
      var list = numbered(t, limit);
      if (limit < 50 || list.every(function (c) { return fits('\u2705 ' + c); })) return list;
    }
  }
  function read(s) {
    var nl = s.indexOf('\n'), body = nl < 0 ? '' : s.slice(nl + 1).trim(), oldMark = mark;
    mode = (nl < 0 ? s : s.slice(0, nl)).trim();
    mark = (/^[\u2705\u2716\u26A0\u25A0]\uFE0F? /.exec(body) || [''])[0];
    body = body.slice(mark.length);
    if (!body || mode === 'hide') clear();
    else {
      // The AI's last words come twice: as "live", then as "end" with a \u2705. Don't start them again, and don't cut them anew:
      // the total must stay what the first caption said.
      if (body === text && parts.length) {
        if (mark && !oldMark) {
          parts[0] = marked(parts[0], mark);
          if (at === 0) put(0); // it looks new, so it gets its full time
        }
        if (at === parts.length - 1) since = Date.now();
        return;
      }
      text = body;
      parts = captions(text);
      parts[0] = marked(parts[0], mark);
      put(0);
    }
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
      var now = s.isNil() ? seen : s.js; // unreadable, e.g. just being deleted: keep what is shown
      if (now !== null && now !== seen) { seen = now; read(now); }
    }
    if (parts.length) {
      var up = Date.now() - since, needs = stay(parts[at], at === parts.length - 1);
      if (at < parts.length - 1) { if (up >= needs) put(at + 1); }
      else if (mode === 'end' && up >= Math.max(needs, LINGER_MS)) clear();
    }
    if (launcher && ++tick % 20 === 0 && !gone && !alive(launcher)) gone = true;
    if (gone && !(parts.length && mode === 'end')) { hide(); return; } // let a final message finish, then leave

    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.1));
  }
}
