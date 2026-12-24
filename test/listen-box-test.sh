#!/bin/zsh
# Checks the listening box (lib/listen.js): all its keys, sending and cancelling, and talking during a task.
#   listen-box-test.sh [LISTEN_JS]
# Works at any time: in test mode the box shows nothing, takes no keys and leaves the microphone off.
emulate -R zsh
js=${1:-${0:A:h:h}/lib/listen.js}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall-box.XXXXXX") || exit 1; T=${T:A}
trap 'rm -rf "$T"' EXIT

# A copy of the box with stand-ins for macOS Dictation, the keyboard focus and mouse clicks, to check that the
# microphone goes on and off when it should. Each file in $D does something once: "stops" ends Dictation,
# "lost" gives the keyboard to another app. As on a real Mac, a start takes a moment (TEST_MIC_LANDS), a stop
# that comes before it is lost, and Dictation starts in whatever has the keyboard when the start arrives.
mkdir "$T/mic"; { sed -e 's/return testing || panel.isKeyWindow;/return !exists(ENV.TEST_BOX + "\/lost");/' \
  -e 's/^\( *\)micAt = Date.now() + 80;$/\1micAt = Date.now() + 80; remove(ENV.TEST_BOX + "\/lost");/' \
  -e 's/\$\.CGEventSourceSecondsSinceLastEventType(0, 1)/(exists(ENV.TEST_BOX + "\/click") ? 0.1 : 999)/' "$js"; cat <<'EOJ'
var testDictation = { from: 0, end: 0, landed: false };
function beginDictation() { testDictation = { from: Date.now(), end: 0, landed: false }; log('mic: start'); }
function endDictation(keepWords) {
  var d = testDictation;
  dictationState();
  if (!d.landed || !d.from || d.end) return;
  d.end = Date.now() + 150; log('mic: off, ' + (keepWords ? 'keeps' : 'drops') + ' the words');
}
function dictationState() {
  var d = testDictation, now = Date.now(), file = ENV.TEST_BOX, lost = exists(file + '/lost');
  if (d.from && !d.landed && now - d.from >= Number(ENV.TEST_MIC_LANDS)) {
    d.landed = true; log(lost ? 'mic: ON IN ANOTHER APP' : 'mic: on');
    if (lost) d.from = 0;
  }
  if (d.landed && d.from && lost) { d.from = 0; if (!d.end) log('mic: off, lost the keyboard'); }
  if (d.landed && d.from && exists(file + '/stops')) { remove(file + '/stops'); d.from = 0; log('mic: off by itself'); }
  if (d.from && d.end && now > d.end) d.from = 0;
  return !d.landed || !d.from ? IDLE : d.end || now - d.from < Number(ENV.TEST_MIC_LANDS) + 70 ? CHANGING : LISTENING;
}
EOJ
} > "$T/mic/listen.js"
[[ $(grep -c 'ENV.TEST_BOX + "/' "$T/mic/listen.js") == 3 ]] || print "FAIL  the test no longer fits lib/listen.js" > "$T/stand-ins.result"

seen() { local n=$(grep -cE -- "$1" "$D/log" 2>/dev/null); print ${n:-0}; }   # how often the log says this
within() { local n=$(( $1 * 20 )); while (( n-- > 0 )); do eval "$2" 2>/dev/null && return 0; sleep 0.05; done; return 1; }
check() { if within 3 "$2"; then print -r -- "ok    $1"; else print -r -- "FAIL  $1"; fi; }
do_() { print -r -- "$1" > "$R/word.tmp" && mv -f "$R/word.tmp" "$R/listen.request"; within 2 '[[ ! -e $R/listen.request ]]'; sleep ${2:-0.1}; }
box() {   # box NAME [MS]: a listener with its own state folder $D and run folder $R; Dictation takes MS to start
  D=$T/$1 R=$T/$1/run.a; mkdir -p "$R"; sleep 50 & launcher=$!
  TEST_BOX=$D TEST_MIC_LANDS=${2:-100} FREEFALL_LISTEN_TEST=1 /usr/bin/osascript -l JavaScript "$js" "$R" $launcher "$D/listener" > /dev/null 2> "$D/log" &
  within 5 '(( $(seen ready) ))' || print "FAIL  $1: the listener didn't start"
}
leave() { kill $launcher 2>/dev/null; check "$1: the listener leaves when Freefall does, and cleans up" '! pgrep -f "listen.js.* $R " > /dev/null && [[ ! -e $D/listener && ! -e $D/listening ]]'; }

hold_part() (
  box hold
  do_ hold; check "holding the keys opens the box, and the AI's tools are told to wait" '(( $(seen "opened \(hold\)") == 1 )) && [[ -s $D/listening ]]'
  do_ "say open the  calculator" 0.3; do_ "let go"
  check "letting go sends the words" '[[ "$(<"$R/voice-task")" == "open the calculator" ]]'
  sleep 0.4; check "the AI's tools wait until Freefall has picked the words up" '[[ -e $D/listening ]]'
  rm -f "$R/voice-task"; check "and then go on" '[[ ! -e $D/listening ]]'
  do_ hold 0.5; do_ "say never mind this" 0.2; do_ esc; do_ "let go" 0.3
  check "Esc cancels, and letting go afterwards sends nothing" '(( $(seen "^[^ ]+ cancelled") == 1 )) && [[ ! -e $R/voice-task && ! -e $D/listening ]]'
  do_ hold 0.5; do_ "let go"; check "letting go without a word says so" '(( $(seen "note: .*catch anything") == 1 )) && [[ ! -e $R/voice-task ]]'
  leave hold
)
mic_part() (
  box mic
  do_ "tap mic" 0.4; check "a short tap on 🎤 only says to hold it" '(( $(seen "note: .*Keep holding the key") == 1 && $(seen opened) == 0 ))'
  do_ "hold mic"; check "holding 🎤 opens the box" '(( $(seen "opened \(hold\)") == 1 ))'
  do_ flicker 0.3; check "it stays open if the key looks up for a moment" '(( $(seen "sent|cancelled|nothing") == 0 ))'
  do_ "say turn it up" 0.3; do_ "let go"; check "letting go of 🎤 sends the words" '[[ "$(<"$R/voice-task")" == "turn it up" ]]'
  rm -f "$R/voice-task"; do_ shortcut 0.6; do_ "let go" 0.2
  check "a normal shortcut with Cmd and right Shift doesn't open it" '(( $(seen opened) == 1 ))'
  print $launcher > "$R/busy"; do_ shortcut; check "during a task, keys that the AI presses don't keep you from talking" '(( $(seen "opened \(hold\) during a task") == 1 ))'
  do_ esc; do_ "let go"; rm -f "$R/busy"
  leave mic
)
listening() { within 4 '(( $(seen "listening after") == '$1' ))' || print "FAIL  it never listened ($1)"; }
mic_off() { check "$1" '(( $(seen "mic: start") > 0 && $(seen "mic: start") == $(seen "mic: off") && $(seen "ANOTHER APP") == 0 ))'; }
dictation_hold_part() (
  js=$T/mic/listen.js; box dictation_hold
  do_ hold 0; within 2 '(( $(seen opened) == 1 ))'; sleep 0.15; do_ "let go"
  check "letting go before it listens cancels, and says to keep holding" '(( $(seen "cancelled: let go before") == 1 && $(seen "note: .*both keys") == 1 ))'
  do_ hold; listening 1; do_ "say open the calendar" 0.2; do_ "let go"
  check "it listens while you hold, and sends when you let go" '[[ "$(<"$R/voice-task")" == "open the calendar" ]] && (( $(seen "mic: off, keeps") == 1 ))'
  rm -f "$R/voice-task"; do_ hold; listening 2; do_ "say one two" 0.2; on=$(seen "mic: start"); : > "$D/stops"
  check "if Dictation stops while you hold, it starts again" '(( $(seen "mic: start") == on + 1 ))'
  do_ "let go"; check "and what you said before that is still sent" '[[ "$(<"$R/voice-task")" == "one two" ]]'
  rm -f "$R/voice-task"; do_ hold; listening 3; kill $launcher
  check "if Freefall closes while you talk, the box closes" '(( $(seen "cancelled: Freefall closed") == 1 )) && [[ ! -e $D/listening && ! -e $D/listener ]]'
  mic_off "the microphone is off after each of these"
)
dictation_press_part() (
  js=$T/mic/listen.js; box dictation_press
  do_ press; do_ release; listening 1; do_ "say wait for me" 0.2; : > "$D/stops"; within 3 '(( $(seen "stopped by itself") == 1 ))'; sleep 0.4
  check "after Cmd+Comma, a microphone that stopped stays off" '(( $(seen "mic: start") == 1 ))'
  do_ press; check "and your words are still sent" '[[ "$(<"$R/voice-task")" == "wait for me" ]]'
  do_ release; rm -f "$R/voice-task"; do_ press; do_ release; listening 2; do_ "say something else" 0.2; do_ esc
  check "Esc while it listens drops the words" '(( $(seen "mic: off, drops") == 1 && $(seen "^[^ ]+ cancelled") == 1 )) && [[ ! -e $R/voice-task ]]'
  mic_off "the microphone is off after each of these"
  leave dictation_press
)
dictation_slow_part() (   # the first start after a few minutes without Dictation takes much longer
  js=$T/mic/listen.js; box dictation_slow 800
  do_ hold 0; within 2 '(( $(seen "mic: start") == 1 ))'; do_ "let go"
  check "letting go before a slow microphone is on still switches it off" '(( $(seen "cancelled: let go before") == 1 && $(seen "mic: off, drops") == 1 ))'
  do_ press 0; do_ release 0; within 2 '(( $(seen "mic: start") == 2 ))'; do_ esc
  check "so does Esc" '(( $(seen "^[^ ]+ cancelled") == 2 && $(seen "mic: off, drops") == 2 ))'
  do_ press 0; do_ release 0; within 2 '(( $(seen "mic: start") == 3 ))'; : > "$D/click"; : > "$D/lost"
  check "and clicking into another app" '(( $(seen "cancelled: the keyboard") == 1 && $(seen "mic: off, drops") == 3 ))'
  mic_off "it never comes on in another app"
  leave dictation_slow
)
dictation_focus_part() (   # another window takes the keyboard
  js=$T/mic/listen.js; box dictation_focus
  : > "$D/lost"; do_ hold; listening 1; check "it waits for the keyboard before it starts the microphone" '(( $(seen "ANOTHER APP") == 0 ))'
  do_ "say remind me" 0.2; : > "$D/lost"; within 2 '(( $(seen "took the keyboard back") == 1 ))'; listening 1; sleep 0.8; do_ "say at noon" 0.2; do_ "let go"
  check "while you hold, it takes the keyboard back and keeps your words" '[[ "$(<"$R/voice-task")" == "remind meat noon" ]]'
  rm -f "$R/voice-task"; do_ press; do_ release; listening 2; do_ "say find the file" 0.8; : > "$D/lost"
  check "after Cmd+Comma it closes, says so, and sends nothing" '(( $(seen "note: Not sent: another window") == 1 )) && [[ ! -e $R/voice-task && ! -e $D/listening ]]'
  rm -f "$D/lost"; do_ press; do_ release; listening 3; do_ "say write to Anna" 0.2; : > "$D/stops"; within 3 '(( $(seen "stopped by itself") == 1 ))'
  do_ "hold mic" 1; do_ "say about lunch" 0.2; do_ "let go"
  check "holding the keys when it has paused switches it on again" '[[ "$(<"$R/voice-task")" == "write to Annaabout lunch" ]]'
  mic_off "the microphone is off after each of these"
  leave dictation_focus
)
press_part() (
  box press
  do_ press; do_ release; check "pressing the other shortcut opens the box, and it stays open" '(( $(seen "opened \(press\)") == 1 && $(seen "sent|cancelled|nothing") == 0 ))'
  do_ press 0.05; do_ release; check "a double tap doesn't send" '(( $(seen "sent|cancelled|nothing") == 0 ))'
  do_ "say He said \"hi\" & left" 0.8; do_ press; check "pressing it again sends the words" '[[ "$(<"$R/voice-task")" == "He said \"hi\" & left" ]]'
  do_ release; do_ press; do_ release; do_ "say and wave" 0.8; do_ press
  check "a second message sent before the first is picked up is added to it" '[[ "$(<"$R/voice-task")" == "He said \"hi\" & left and wave" ]]'
  rm -f "$R/voice-task"; do_ release
  do_ typed; do_ "say x" 0.8; do_ typed; check "/voice opens it too, and again sends" '[[ "$(<"$R/voice-task")" == x ]] && (( $(seen "opened \(typed\)") == 1 ))'
  leave press
)
task_part() (
  box task
  print $launcher > "$R/busy"; do_ hold; check "the box opens while its own Freefall works on a task" '(( $(seen "opened \(hold\) during a task") == 1 ))'
  do_ esc; do_ "let go"; check "cancelling lets the task go on" '[[ ! -e $D/listening && ! -e $R/voice-task ]]'
  rm -f "$R/busy"; mkdir "$D/run.b"; sleep 50 & other=$!
  print $other > "$D/run.b/busy"; do_ press; do_ release; check "it stays closed while another Freefall window works" '(( $(seen opened) == 1 && $(seen "note: .*Another") == 1 ))'
  kill $other; wait $other 2>/dev/null; do_ press; do_ release; check "a task file left by a Freefall that is gone doesn't block it, and is removed" '(( $(seen opened) == 2 )) && [[ ! -e $D/run.b/busy ]]'
  do_ esc; print $other > "$D/listening"; check "neither does the note to the AI's tools from a box that is gone" '[[ ! -e $D/listening ]]'
  leave task
)
two_windows_part() (
  box two; first=$launcher A=$R
  R=$D/run.z; mkdir "$R"; sleep 50 & second=$!
  FREEFALL_LISTEN_TEST=1 /usr/bin/osascript -l JavaScript "$js" "$R" $second "$D/listener" > /dev/null 2> "$D/log2" &
  check "a second window takes the keys" 'grep -q "ready.*right Shift.*right Control.*Cmd+Comma" "$D/log2" && (( $(seen "another Freefall window has the keys") == 1 ))'
  R=$A; do_ typed; check "/voice in the first window gets them back" 'grep -q "another Freefall window has the keys" "$D/log2" && (( $(seen ready) == 2 ))'
  kill $first $second 2>/dev/null; check "both leave" '! pgrep -f "$D/run" > /dev/null'
)

parts=(hold mic dictation_hold dictation_press dictation_slow dictation_focus press task two_windows) expected=51
for part in $parts; do ${part}_part > "$T/$part.result" 2>&1 & done; wait
for part in $parts; do print -r -- "[$part]"; cat "$T/$part.result"; done
if grep -q '^FAIL' "$T"/*.result; then for log in "$T"/*/log "$T"/two/log2; do print -r -- "--- ${log#$T/}"; cat "$log"; done; print FAIL; exit 1; fi
passed=$(cat "$T"/*.result | grep -c '^ok')
(( passed == expected )) && print PASS || { print "FAIL: $passed of $expected checks ran"; exit 1; }
