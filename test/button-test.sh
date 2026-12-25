#!/bin/zsh
# Draws Freefall's button into image files, in each of its states, and checks what its clicks do.
#   button-test.sh [IMAGE_FOLDER]     keeps the images there; without it they go away with the test's own folder
# Nothing appears on the screen, and nothing takes the focus. It doesn't start Freefall, its listener or the microphone:
# it compiles the button without the code that shows it, and stops if that code is in the program after all.
emulate -R zsh
F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall-button.XXXXXX") || exit 1; T=${T:A}
trap '[[ $T == */freefall-button.* ]] && rm -rf -- "$T"' EXIT
images=${1:-$T/images}; mkdir -p "$images" || exit 1; images=${images:A}
tools=/Library/Developer/CommandLineTools
refuse() { print -u2 -r -- "REFUSED, nothing was run: $1"; exit 2; }

[[ -x $tools/usr/bin/swiftc && -d $tools/SDKs/MacOSX.sdk ]] || refuse "Apple's Command Line Tools are missing"
"$tools/usr/bin/swiftc" -sdk "$tools/SDKs/MacOSX.sdk" -parse-as-library -D RENDER_ONLY "$F/lib/button.swift" -o "$T/button" 2> "$T/errors" || { cat "$T/errors"; refuse "the button doesn't compile"; }
shows='orderFront|makeKeyWindow|makeKeyAndOrder|activateIgnoringOtherApps|startDictation|AVCapture|AVAudioEngine|CGEventPost'
/usr/bin/strings -a "$T/button" > "$T/strings" || refuse "can't look into the program"
grep -q "This build can't show the button" "$T/strings" || refuse "this isn't the build that only draws"
grep -qE "$shows" "$T/strings" && refuse "the program could show a window or listen: $(grep -oE "$shows" "$T/strings" | sort -u | tr '\n' ' ')"

passed=0 failed=0
check() { if eval "$2"; then print -r -- "ok    $1"; (( ++passed )); else print -r -- "FAIL  $1"; (( ++failed )); fi; }
state() { R=$T/state-$1/run; mkdir -p "$R"; }   # state NAME: an empty run folder for the next image
draw() {   # draw NAME [open [TEXT]]: light and dark
  local name=$1; shift
  "$T/button" --render "$images/$name-light.png" "$R" "$@"
  if (( $# > 1 )); then "$T/button" --render "$images/$name-dark.png" "$R" dark "$@"; else "$T/button" --render "$images/$name-dark.png" "$R" "$@" dark; fi
  check "$name: drawn in light and dark" '[[ -s $images/$name-light.png && -s $images/$name-dark.png ]] && ! cmp -s "$images/$name-light.png" "$images/$name-dark.png"'
}
phase() { print 1 > "$R/busy"; print $1 > "$R/phase"; }

state 01-ready; draw 01-ready
state 02-listening; print -r -- '🎤 Listening  ·  ⌘, turns it off' > "$R/sign"; draw 02-listening
state 03-words; print -r -- '🎤 “open the calculator and add twelve”' > "$R/sign"; draw 03-words
state 04-thinking; phase thinking; draw 04-thinking
state 05-working; phase working; draw 05-working
state 06-typing; phase typing; draw 06-typing
state 07-question; phase asking; draw 07-question
state 08-too-quiet; print -r -- '🎤 Too quiet, so ignored (3 of 15, needs 6)' > "$R/sign"; draw 08-too-quiet
state 09-field; draw 09-field open; draw 10-text open "Open YouTube and play jazz"
state 11-stop; phase working; draw 11-stop open
state 12-next; phase thinking; print -r -- '💭 Thinking  ·  next: “Then read the news.”' > "$R/sign"; draw 12-next
state 13-stopping; phase working; print 'you said "stop"' > "$R/STOP"; draw 13-stopping
state 14-problem; print -r -- '⚠️ Hands-free mode stopped working. The microphone is off.' > "$R/sign"; draw 14-problem
state 17-answer; print -rn -- '✅ I opened YouTube, and the first jazz video is playing.' > "$R/said"; draw 17-answer
state 18-long; print -rn -- '(2/4) In 1783, Louis-Sébastien Lenormand demonstrated a parachute by jumping from a tower in France. He wanted to help people escape from burning buildings.' > "$R/said"; draw 18-long
state 19-note; phase working; print -rn -- 'Opening Safari' > "$R/said"; draw 19-note
state 20-left; print -rn -- 'The button is near the left edge, so the text goes to the right.' > "$R/said"; draw 20-left right
state 21-top; print -rn -- '(1/2) Near the top edge, a longer answer grows downwards, so that it always stays whole on the screen, wherever the button is.' > "$R/said"; draw 21-top top
check "the images of different states differ" '(( $(cksum "$images"/*-light.png | awk "{print \$1}" | sort -u | wc -l) == 19 ))'

state again; print -r -- '🎤 Listening  ·  ⌘, turns it off' > "$R/sign"; draw 15-same; check "a state looks the same every time" 'cmp -s "$images/15-same-light.png" "$images/02-listening-light.png"'
print 1 > "$R/busy"; print 'the user said something new' > "$R/STOP"; draw 16-goes-on; check "what you say during a task doesn't look like a stop" 'cmp -s "$images/16-goes-on-light.png" "$images/04-thinking-light.png"'

state heard; print -rn -- 'The answer' > "$R/said"; print -r -- '🎤 “open the calculator and add twelve”' > "$R/sign"; draw 22-both; check "your own words come before an answer" 'cmp -s "$images/22-both-light.png" "$images/03-words-light.png"'
state onit; phase thinking; print -rn -- '🪂 On it… Sol · medium' > "$R/said"; draw 23-onit; check "\"On it\" adds nothing to the emoji" 'cmp -s "$images/23-onit-light.png" "$images/04-thinking-light.png"'
R=$T/clicks; mkdir "$R"
"$T/button" --do talk "$R"; check "Listen Hands-Free asks the listener to switch" '[[ "$(<"$R/listen.request")" == talk ]]'
said=$("$T/button" --do send "open Notes" "$R"); check "a typed task goes to Freefall" '[[ $said == sent && "$(<"$R/voice-task")" == "open Notes" ]]'
said=$("$T/button" --do send "second" "$R"); check "and never replaces words that are still waiting there" '[[ $said == waits && "$(<"$R/voice-task")" == "open Notes" ]]'
"$T/button" --do stop "$R"; check "Stop also drops a task that hasn't begun" '[[ ! -e $R/voice-task && "$(<"$R/halted")" == <->" you clicked Stop" ]]'
check "and leaves nothing behind that would stop the next one" '[[ ! -e $R/STOP ]]'
print 1 > "$R/busy"; "$T/button" --do stop "$R"; check "Stop stops a running task" '[[ "$(<"$R/STOP")" == "you clicked Stop" ]]'
"$T/button" "$R" $$ > "$T/said"; code=$?; check "this build refuses to show the button" '(( code == 3 ))'

if (( failed == 0 && passed == 35 )); then print "PASS: $passed checks"; else print "FAIL: $passed ok, $failed failed, 35 expected"; exit 1; fi
