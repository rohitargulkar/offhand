#!/bin/zsh
# The real button for about two seconds: does its field take the keyboard, send, and give the keyboard back?
# This one does show the button, and takes the keyboard for less than a second. It doesn't start Freefall or the microphone.
emulate -R zsh
F=${0:A:h:h} tools=/Library/Developer/CommandLineTools
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall-button.XXXXXX") || exit 1; T=${T:A}
trap '[[ $T == */freefall-button.* ]] && rm -rf -- "$T"' EXIT
mkdir "$T/run"; "$tools/usr/bin/swiftc" -sdk "$tools/SDKs/MacOSX.sdk" -parse-as-library -D PROBE "$F/lib/button.swift" -o "$T/button" || exit 1
sleep 10 & said=$("$T/button" "$T/run" $!); kill $!; print -r -- "$said"
[[ $said == *"keyboard: true, field: true, text: open Notes, tools hold still: true, front stays: true"*"sent: open Notes, closed: true, keyboard back: true, tools go on: true, front stays: true"* ]] && print PASS || { print FAIL; exit 1; }
