#!/bin/zsh
# Draws Freefall's window into image files, in each of its states, and checks what its buttons do.
#   window-test.sh [IMAGE_FOLDER]     keeps the images there; without it they are deleted
# Nothing appears on the screen, and nothing takes the focus. It doesn't start Freefall, its listener or the microphone:
# it compiles the window without the code that shows it, and stops if that code is in the program after all.
emulate -R zsh
F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall-window.XXXXXX") || exit 1; T=${T:A}
trap 'rm -rf "$T"' EXIT
images=${1:-$T/images}; mkdir -p "$images" || exit 1; images=${images:A}
tools=/Library/Developer/CommandLineTools
refuse() { print -u2 -r -- "REFUSED, nothing was run: $1"; exit 2; }

[[ -x $tools/usr/bin/swiftc && -d $tools/SDKs/MacOSX.sdk ]] || refuse "Apple's Command Line Tools are missing"
"$tools/usr/bin/swiftc" -sdk "$tools/SDKs/MacOSX.sdk" -parse-as-library -D RENDER_ONLY "$F/lib/window.swift" -o "$T/window" 2> "$T/errors" || { cat "$T/errors"; refuse "the window doesn't compile"; }
shows='orderFront|makeKeyWindow|activateIgnoringOtherApps|startDictation|AVCapture|AVAudioEngine|CGEventPost'
/usr/bin/strings -a "$T/window" > "$T/strings" || refuse "can't look into the program"
grep -q "This build can't show a window" "$T/strings" || refuse "this isn't the build that only draws"
grep -qE "$shows" "$T/strings" && refuse "the program could show a window or listen: $(grep -oE "$shows" "$T/strings" | sort -u | tr '\n' ' ')"

passed=0 failed=0
check() { if eval "$2"; then print -r -- "ok    $1"; (( ++passed )); else print -r -- "FAIL  $1"; (( ++failed )); fi; }
state() {   # state NAME: an empty run folder for the next image
  R=$T/state-$1/run; mkdir -p "$R"
}
draw() {   # draw NAME: light and dark
  local mode
  for mode in light dark; do "$T/window" --render "$images/$1-$mode.png" "$R" ${mode:#light}; done
  check "$1: drawn in light and dark" '[[ "$(/usr/bin/sips -g pixelWidth "$images/'$1'-light.png" "$images/'$1'-dark.png" | grep -c "pixelWidth: [1-9][0-9][0-9]")" == 2 ]] && ! cmp -s "$images/'$1'-light.png" "$images/'$1'-dark.png"'
}
state 1-ready; draw 1-ready
state 2-listening; print -rn -- '🎤 Listening… “open the calculator and”' > "$R/sign"; draw 2-listening
state 3-thinking; print 1 > "$R/busy"; print -n 'live\n🪂 On it…' > "$R/caption"; draw 3-thinking
state 4-working; print 1 > "$R/busy"; print '2026-01-01T00:00:00Z DO  click at (1, 2)' > "$R/actions.log"; print -n 'live\nI opened the calculator. Now I am typing 7 times 8.' > "$R/caption"; print "12 5 4000" > "$R/usage"; print -l 40 60 300 Claude > "$R/limits"; draw 4-working
state 5-question; print 1 > "$R/busy"; print '2026-01-01T00:00:00Z ASK Send this email to Anna?' > "$R/actions.log"; print -n 'live\nThe email is ready. May I send it?' > "$R/caption"; draw 5-question
state 6-stopping; print 1 > "$R/busy"; print 'Stop was clicked' > "$R/STOP"; print -n 'live\n■ Stopping: Stop was clicked' > "$R/caption"; draw 6-stopping
state 7-long; print 1 > "$R/busy"; print -n "live\n$(repeat 12 print -n 'This is a very long answer that does not fit. ')" > "$R/caption"; draw 7-long
state 8-box; : > "$R/../listening"; draw 8-box
check "the images of different states differ" '(( $(cksum "$images"/<1-8>-*-light.png | awk "{print \$1}" | sort -u | wc -l) == 8 ))'

R=$T/buttons; mkdir "$R"
"$T/window" --do mic "$R"; check "the hands-free button asks the listener to switch" '[[ "$(<"$R/listen.request")" == talk ]]'
"$T/window" --do send $'  open  Notes\n now ' "$R"; check "Send hands the words over as one line" '[[ "$(<"$R/voice-task")" == "open Notes now" ]]'
rm "$R/voice-task"; "$T/window" --do send "  " "$R"; check "nothing is sent without words" '[[ ! -e $R/voice-task ]]'
print waiting > "$R/voice-task"; "$T/window" --do stop "$R"
check "Stop also drops a task that hasn't begun" '[[ ! -e $R/voice-task && "$(<"$R/halted")" == <->" Stop was clicked" ]]'
check "and leaves nothing behind that would stop the next one" '[[ ! -e $R/STOP ]]'
print 1 > "$R/busy"; "$T/window" --do stop "$R"; check "Stop stops a running task" '[[ "$(<"$R/STOP")" == "Stop was clicked" ]]'
"$T/window" "$R" $$ > "$T/said"; code=$?; check "this build refuses to show the window" '(( code == 3 )) && grep -q "can.t show a window" "$T/said"'

if (( failed == 0 && passed == 16 )); then print PASS; else print "FAIL: $passed ok, $failed failed, 16 expected"; exit 1; fi
