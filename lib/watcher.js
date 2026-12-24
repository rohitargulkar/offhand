// Freefall emergency-stop watcher. Polls ten times a second and, when the user slams the
// mouse into the top-left corner of the main screen or holds Esc for about half a second,
// writes the stop file and exits. The launcher sees the file and stops the AI.
//   osascript -l JavaScript watcher.js STOP_FILE LAUNCHER_PID
ObjC.import('Foundation');
ObjC.import('CoreGraphics');

function run(argv) {
  var stopFile = argv[0], launcher = String(argv[1] || ''), fm = $.NSFileManager.defaultManager;
  var held = 0, tick = 0;
  for (;;) {
    if (fm.fileExistsAtPath($(stopFile))) return;
    var p = $.CGEventGetLocation($.CGEventCreate($())), reason = '';
    if (Number(p.x) <= 2 && Number(p.y) <= 2) reason = 'mouse moved to the top-left corner';
    held = $.CGEventSourceKeyState(0, 53 /* Esc */) ? held + 1 : 0; // a quick tap from the AI never reaches 5
    if (held >= 5) reason = 'Esc held down';
    if (reason) {
      $(reason).writeToFileAtomicallyEncodingError($(stopFile), true, $.NSUTF8StringEncoding, null);
      return;
    }
    if (launcher && ++tick % 30 === 0 && !alive(launcher)) return; // launcher gone: don't linger
    delay(0.1);
  }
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
