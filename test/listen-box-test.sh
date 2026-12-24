#!/bin/zsh
# Checks the listening box (lib/listen.js): holding the key, tapping it, and staying closed while a task runs.
#   test/listen-box-test.sh
#
# The box shows on your screen and takes the keyboard for about 4 seconds. The microphone stays off, no
# key is really pressed (a request file stands for the key), and Freefall's own window isn't touched.
P=${0:A:h:h} fails=0
D=$(mktemp -d "${TMPDIR:-/tmp}/freefall-box.XXXXXX") && mkdir "$D/run" || exit 1
sleep 60 & launcher=$!
FREEFALL_LISTEN_NO_MIC=1 /usr/bin/osascript -l JavaScript "$P/lib/listen.js" "$D/run" $launcher "$D/owner" > /dev/null 2> "$D/log" &
listener=$!
finish() { kill $launcher 2> /dev/null; rm -rf "$D/run"; sleep 1.3; kill $listener 2> /dev/null; rm -rf "$D" }
trap finish EXIT

key() { print -r -- "$1" > "$D/run/key.tmp" && mv -f "$D/run/key.tmp" "$D/run/listen.request" }   # key down | key up
seen() { grep -cE "$1" "$D/log" }                                     # how often the log says this
await() { local i; for i in {1..60}; do (( $(seen "$1") >= $2 )) && return 0; sleep 0.05; done; return 1 }
check() { if (( $1 )); then print "ok    $2"; else print "FAIL  $2"; (( fails++ )); fi }

await 'ready' 1;                                          check $(( ! $? )) "the listener starts"
key down; await 'opened by key; has the keyboard: yes' 1; check $(( ! $? )) "pressing the key opens the box, and it has the keyboard"
sleep 0.8; key up; await 'nothing to send: let go' 1;     check $(( ! $? )) "letting go after a hold sends"
sleep 0.2; key down; await 'opened by key' 2; key up; sleep 0.5
check $(( $(seen 'nothing to send|sent|cancelled') == 1 )) "a quick tap leaves the box open"
sleep 0.3; key down; sleep 0.15; key up; await 'nothing to send' 2; check $(( ! $? )) "the next tap sends"
sleep 0.2; print $launcher > "$D/run/busy"; await "Cmd+Comma works as usual" 1; check $(( ! $? )) "while a task runs, Cmd+Comma is given back"
key down; sleep 0.4; key up; sleep 0.1; rm -f "$D/run/busy"; await "opens the box again" 1; check $(( ! $? )) "and taken again afterwards"
check $(( $(seen 'opened') == 2 )) "the box stays closed while a task runs"

if (( fails )); then print "FAILED: $fails"; print "The listener's log:"; cat "$D/log"; exit 1; fi
print PASS
