#!/bin/zsh
# Tests the launcher's limits, long jobs, fresh starts and stops, with a stand-in for the AI. About 40 seconds.
# Can't reach the microphone, Dictation, the keyboard or the shortcuts: the copy of Freefall that runs here doesn't have
# those files at all (lib/listen.js, lib/ears, ...), and is started with --no-voice. It shows no window either: in place
# of the captions there is a script that only writes them down. The screen is a file, and no action is ever done.
# The checks themselves are shared with voice-flow-test.sh, which also needs the listener.
#   limits-test.sh [PART...]     all parts by default: just_before limits afresh review
emulate -R zsh
setopt null_glob no_bg_nice extended_glob
zmodload zsh/datetime || exit 1
F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall limits test.XXXXXX") || exit 1
T=${T:A}
trap 'rm -rf "$T"' EXIT
source "$F/test/refuse.zsh" && (( $+functions[refuse] )) || exit 2

A="$T/a copy"
mkdir -p "$A/lib" && cp -p "$F/freefall" "$A/" && cp -p "$F"/lib/{mac-mcp.js,printer.js,watcher.js,prompt.md} "$A/lib/" || exit 1
from="$F/test/voice-flow-test.sh"
piece() { local s=$(sed -n "$1" "$from"); [[ -n $s ]] || refuse "voice-flow-test.sh has changed: $1"; print -r -- "$s"; }
piece '/captions.js" <<.EOF.$/,/^EOF$/p' | sed '1d;$d' > "$A/lib/captions.js"
piece '/^cat > "\$T\/brain" <<.EOF.$/,/^EOF$/p' | sed '1d;$d' > "$T/brain"; chmod +x "$T/brain"
eval "$(piece '/^within() {/,/^slot() /p')"
eval "$(piece "/ STOPPED='/p")"
eval "$(piece '/^halts() {/,/^questions_part() /p' | sed '$d')"
started() {
  within 10 'shows /quit && RUN=($D/state/run.*) && [[ -n $RUN ]] && grep -q ready "$D/captions"' || print "FAIL  ${D:t}: the window didn't start"
  RUN=$RUN[1]
}
disarmed() { [[ ! -e $1 ]]; }   # there is no listener in this copy at all
functions -c prepare prepare_any
prepare() { prepare_any "$@" --no-voice; }
[[ -z $(print -rl -- "$A"/lib/(listen*|ears*|starter*|freefall-*)) && "$(<"$A/lib/captions.js")" != *(NSWindow|NSPanel|Cocoa|AppKit)* ]] || refuse "the copy isn't free of the listener and of windows"
[[ "$(functions prepare)" == *--no-voice* ]] && grep -q '^  (( voice )) || return 0$' "$A/freefall" || refuse "--no-voice may no longer keep the listener off"

review_part() (   # found by reading the code
  open_window review; local rule='Rule: never send anything.'
  types "$rule This is big."; within 6 '(( $(tasks) == 1 )) && free'
  types "silent one"; within 6 '(( $(tasks) > 1 )) && free'; : > "$D/tasks"
  types "What now?"; check "if a fresh start fails, the next task still brings your rules along" 6 'grep -qF -- "User: $rule This is big." "$D/tasks" && grep -q "What now?" "$D/tasks"'
  within 6 'free && shows "All done"'; : > "$D/tasks"; types "And then?"; check "once the AI has them, they aren't repeated" 6 '[[ "$(<"$D/tasks")" == "And then?" ]]'
  within 6 free; types "/long 70"; within 3 'shows "Type yes to allow it"'; types "yes"; within 3 'shows "Now type or say the long job"'
  halts "Esc held down"; types "a long one"; check "a stop just before a long job also ends the permission for it" 4 'shows "The long job is off again" && free'
  sleep 0.6; types "all the steps"; check "so the next task pauses at the usual limit" 8 'shows "This task has taken 40 steps."'
  within 6 free; types "wait for it"; within 6 '[[ $(last_task) == *"wait for it" ]] && ! free'; sleep 0.5
  pkill -KILL -P $WINDOW -f "watcher.js $RUN/STOP"; check "if the emergency stop crashes, the task stops, and says why" 4 'shows "Stopping: the emergency stop had stopped working" && free'
  types "one more"; check "and the next task works" 6 '[[ $(last_task) == *"one more" ]] && free'
  types "wait again"; within 6 '[[ $(last_task) == *"wait again" ]] && shows "Working on it."'; sleep 0.3; n=$(tasks)
  says "and then this"; within 3 '[[ -e $RUN/STOP ]]'; says "words that wait"; kill -INT $WINDOW; within 6 free; sleep 1
  check "after Ctrl+C, words that were waiting don't start by themselves" 1 'free && [[ ! -e $RUN/voice-task ]] && ! grep -q "words that wait" "$D/tasks"'
  types "the steps"; within 6 '[[ $(last_task) == *"the steps" ]] && ! free'; types "continue"; within 8 '(( $(grep -c "Paused to save" "$D/out") == 2 )) && free'; sleep 0.6
  check "a \"continue\" typed before a pause doesn't count" 1 'free && [[ $(last_task) == *"the steps" ]]'
  types "/gpt"; check "with the other AI, it says that your rules are gone" 4 'shows "this AI doesn'\''t know what you said before, including any rules"'
  exec 3>&-; check "nothing is left running" 6 'gone $WINDOW && ! pgrep -f "$D/state" > /dev/null'
)

parts=(just_before limits afresh review) expected=34
(( $# )) && parts=("$@") expected=0
for part in $parts; do
  (( $+functions[${part}_part] )) || refuse "there is no part $part"
done
for part in $parts; do
  slot
  { ${part}_part > "$T/$part.result" 2>&1; (( $? > 128 )) && print "FAIL  this part ended early" >> "$T/$part.result"; } &
done
wait
for part in $parts; do print -r -- "[$part]"; cat "$T/$part.result"; done
if grep -q '^FAIL' "$T"/*.result; then
  print "FAIL"
  for log in "$T"/*/{out,tasks,captions}; do [[ -s $log ]] && { print -r -- "--- ${log#$T/}"; tail -n 25 "$log"; }; done
  exit 1
fi
passed=$(cat "$T"/*.result | grep -c '^ok')
(( passed > 0 && (expected == 0 || passed == expected) )) && print "PASS: $passed checks" || { print "FAIL: $passed checks ran, not $expected"; exit 1; }
