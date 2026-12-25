#!/bin/zsh
# Tests lib/elements.swift, which reads the names of buttons and presses them, on a window of its own. That window is fully
# see-through, lets the mouse through, and can't take the keyboard. It touches no other app and needs no permission.
# Not covered: other apps, and what is at a point of the screen ("at"). That needs the permission. About 5 seconds.
emulate -R zsh
F=${0:A:h:h} tools=/Library/Developer/CommandLineTools
T=$(mktemp -d "${TMPDIR:-/tmp}/offhand elements test.XXXXXX") || exit 1; trap 'rm -rf "$T"' EXIT
OFFHAND_STATE=$T/state "$F/lib/elements" --prepare & p=$!
$tools/usr/bin/swiftc -sdk $tools/SDKs/MacOSX.sdk -parse-as-library -D FIXTURE "$F/lib/elements.swift" "$F/test/elements-fixture.swift" -o "$T/fixture" 2> "$T/errors" || { grep error "$T/errors"; print FAIL; exit 1; }
wait $p
front=$(lsappinfo front); "$T/fixture" > "$T/out"; after=$(lsappinfo front)
line() { sed -n "s/^$1	//p" "$T/out"; }
n=0 bad=0
check() { (( ++n )); if eval "$2"; then print -r -- "ok    $1"; else print -r -- "FAIL  $1"; bad=1; fi; }
check "it finds the buttons and fields with their names" '[[ $(line list) == *\"name\":\"Pay\ now\"* && $(line list) == *\"name\":\"Email\"* && $(line list) == *\"window\":\"Checkout\"* ]]'
check "it sees which one is disabled" '[[ $(line list) == *\"enabled\":false,\"h\":<->,\"name\":\"Disabled\"* && $(line disabled) == *disabled* ]]'
check "a password is never read" '[[ $(line list) == *\"secure\":true* && $(<"$T/out") != *hunter2* ]]'
check "it knows what has the keyboard, and the words in the window" '[[ $(line focus) == *\"name\":\"Email\"* && $(line focus) == *Total\ due* ]]'
check "a press arrives exactly once, and is never reported as not done" '[[ $(line hits) == "[\"Search\"]" && $(line press) == *\"done\"* ]]'
check "nothing is pressed after an emergency stop" '[[ $(line stopped) == *stopped* ]]'
check "nothing is pressed if the name or the place is another one" '[[ $(line renamed) == *changed* && $(line moved) == *changed* ]]'
check "without the permission it reads no other app" '[[ $(line other) == *permission* || $(line other) == *items* ]]'
check "the window stayed invisible, and the app in front is the same" '[[ $(line visible) == false && $front == $after ]]'
check "the program is compiled once, and then found again" '[[ -x $(print -r -- "$T"/state/elements-<->-<->) ]] && [[ $(OFFHAND_EARS_TOOLS=$T/none OFFHAND_STATE=$T/state "$F/lib/elements") == *usage* ]]'
check "without a compiler it says so, and asks for nothing" '[[ $(OFFHAND_EARS_TOOLS=$T/none OFFHAND_STATE=$T/new "$F/lib/elements" list 1) == *"no compiler"* ]]'
(( bad )) && { cat "$T/out"; print FAIL; exit 1; }
print "PASS: $n checks"
