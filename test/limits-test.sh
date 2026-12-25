#!/bin/zsh
# Tests the launcher's limits, long jobs, fresh starts and stops, with a stand-in for the AI. About 40 seconds.
# Can't reach the microphone, Dictation, the keyboard or the shortcuts: the copy of Freefall that runs here doesn't have
# those files at all (lib/listen.js, lib/ears, ...), and is started with --no-voice. It shows no window either: in place
# of the captions there is a script that only writes them down. The screen is a file, and no action is ever done.
# The checks themselves are shared with voice-flow-test.sh, which also needs the listener.
#   limits-test.sh [PART...]     all parts by default: just_before limits afresh review one_at_a_time race
#                                  fresh fresh_gpt voice_hint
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

one_at_a_time_part() (   # two windows: only one may work, however the tasks were given
  open_window one; local first=$D firstrun=$RUN shared=$D/state
  types "wait for a while"; within 6 'shows "Working on it."'
  D2="$T/one-b"; mkdir -p "$D2"; : > "$D2/tasks"; : > "$D2/captions"; mkfifo "$D2/in"
  D=$D2 CAPTION_LOG=$D2/captions $command < "$D2/in" > "$D2/out" 2>&1 & second=$!
  exec 4> "$D2/in"; within 8 'grep -qF /quit "$D2/out"'
  two() { grep -c "Another Freefall window is working on a task" "$D2/out"; }
  print "typed in the second" >&4; check "a typed task doesn't start while another window works" 5 '(( $(two) == 1 )) && [[ ! -s $D2/tasks ]]'
  R2=(${shared}/run.*(om)); R2=${R2:#$firstrun}; print -r -- "said in the second" > "$R2/x" && mv "$R2/x" "$R2/voice-task"
  check "nor does a spoken one" 5 '(( $(two) == 2 )) && [[ ! -s $D2/tasks ]]'
  out=$(D=$D2 $command "a single task" 2>&1 < /dev/null); code=$?
  check "nor does freefall \"task\", and it says so" 1 '[[ $out == *"Another Freefall window is working"* ]] && (( code == 1 )) && [[ ! -s $D2/tasks ]]'
  says "and one more thing, wait"; within 6 '(( $(tasks) == 2 ))'; print "in between" >&4
  check "what you add in the first window keeps its turn" 5 '(( $(two) == 3 )) && [[ ! -s $D2/tasks ]]'
  says "stop"; within 6 'free'; print "now it is free" >&4
  check "once the first is done, the second may" 6 '[[ $(<"$D2/tasks") == "now it is free" ]]'
  types "wait once more"; within 6 '(( $(tasks) == 3 )) && ! free'; kill -KILL $WINDOW; within 3 '! kill -0 $WINDOW 2>/dev/null'
  print "after the crash" >&4; check "a window that was ended by force doesn't block the others" 6 '[[ "$(tail -n 1 "$D2/tasks")" == "after the crash" ]]'
  kill $(tail -n 1 "$first/brains") 2>/dev/null; sleep 0.8
  mkdir "$shared/run.older"; print $second > "$shared/run.older/busy"; print "third" >&4
  check "a window of an older version, without the lock, counts too" 5 '(( $(two) == 4 ))'
  rm -r "$shared/run.older"; print "last" >&4; check "and then it works again" 6 '[[ "$(tail -n 1 "$D2/tasks")" == *last ]]'
  exec 4>&-; within 6 '! kill -0 $second 2>/dev/null'
)
race_part() (   # both start at the same moment, 10 times: never both at once
  prepare race; both=0 none=0
  for i in {1..10}; do
    : > "$D/tasks"
    $command "wait a" > "$D/out.a" 2>&1 < /dev/null & a=$!
    $command "wait b" > "$D/out.b" 2>&1 < /dev/null & b=$!
    within 8 '(( $(tasks) >= 1 )) && grep -q "Another Freefall" "$D/out.a" "$D/out.b"'; sleep 0.2
    (( $(tasks) > 1 )) && both=1; (( $(tasks) == 0 )) && none=1
    kill -INT $a $b 2>/dev/null; wait $a 2>/dev/null; wait $b 2>/dev/null; within 5 '! kill -0 $a 2>/dev/null && ! kill -0 $b 2>/dev/null'
  done
  check "two that start at the same moment: always exactly one works" 1 '(( ! both && ! none ))'
)
fresh_part() (   # a long job goes on in a fresh conversation, with the AI's notes and all of your words
  export FREEFALL_FRESH_DURING=80000; open_window fresh
  types "/limit 200 300"; within 3 'shows "Type yes"'; types "yes"; within 3 'shows "after 200 steps"'
  types "Rule: never send anything."; within 6 '(( $(tasks) == 1 )) && free'
  types "a long job with letters"; check "in the middle of a long job, it takes notes and goes on" 15 'shows "Freefall takes notes" && [[ "$(<"$D/tasks")" == *"Go on with the task." ]] && free'
  notes=$(sed -n '/^(You are in the middle/,$p' "$D/tasks")
  check "the AI is asked for the notes in the old conversation" 1 'grep -q "^(This is from Freefall, not from the user" "$D/tasks"'
  check "the new one has your earlier words and the task, word for word" 1 '[[ $notes == *"User: Rule: never send anything."* && $notes == *"in the user'\''s words: a long job with letters"* ]]'
  check "and the notes, and the last things from the log" 1 '[[ $notes == *"Ann owes 42.17 dollars"* && $notes == *"click \"Next letter\" number 15"* ]]'
  check "and all that you answered in dialogs, however long, and what failed" 1 '[[ $notes == *"only under 20 dollars, never Bob"* && $notes == *"ERROR click: it failed"* ]]'
  check "an earlier Yes doesn't count for the next step" 1 '[[ $notes == *"before anything hard to undo, ask again"* ]]'
  check "it really is a new conversation, and nothing was done between the stop and the notes" 1 '! grep -qx -- --resume "$D/args" && [[ ! -s $D/after-stop ]]'
  within 6 free; types "/usage"; check "all the steps count" 3 'shows "This window so far: 2 tasks, 27 steps"'
  types "/limit 25 300"; within 3 'shows "after 25 steps"'; : > "$D/tasks"
  types "another long job"; check "the limit for one task counts across a fresh start" 15 'shows "This task has taken 25 steps." && free'
  types "/limit 200 900"; within 3 '(( $(grep -c "Type yes" "$D/out") == 2 ))'; types "yes"; within 3 'shows "after 900 in one"'
  : > "$D/notes-fail"; : > "$D/tasks"; n=$(grep -c "takes notes" "$D/out")
  types "the third long job"; check "if the notes don't work out, the old conversation goes on, once and for all" 15 'shows "it goes on in the old conversation" && [[ "$(tail -n 1 "$D/tasks")" == *"go on with the task. Don'\''t repeat"* ]] && free && grep -qx -- --resume "$D/args" && (( $(grep -c "takes notes" "$D/out") == n + 1 ))'
  rm -f "$D/notes-fail"; : > "$D/notes-slow"
  for how in "Ctrl+C" "Esc" "word"; do
    : > "$D/tasks"; types "a long job, $how"; within 15 'grep -q "^(This is from Freefall, not" "$D/tasks"'; sleep 0.3
    case $how in Ctrl+C) kill -INT $WINDOW ;; Esc) halts "Esc held down" ;; word) says "Stop." ;; esac
    check "a stop while it takes notes ends the job: $how" 6 'free && [[ "$(tail -n 1 "$D/tasks")" != *"Go on with the task." ]] && (( $(grep -c "^Stopped" "$D/out") >= 1 ))'; sleep 0.6; free || print "FAIL  it went on"
  done
  rm -f "$D/notes-slow"; : > "$D/slow-end"; : > "$D/tasks"; types "a long job, once more"; within 15 'grep -q "getting a fresh" "$RUN/STOP"'; halts "Esc held down"
  check "a stop just before it takes notes ends the job, too" 6 'free && ! grep -q "^(You are in the middle" "$D/tasks"'; sleep 0.6; free || print "FAIL  it went on"
  rm -f "$D/slow-end"; types "and now"; check "the next task then works, and the AI knows about the stop" 6 '[[ $(last_task) == "$STOPPED and now" ]] && free'
  exec 3>&-; check "nothing is left running after all that" 6 'gone $WINDOW && ! pgrep -f "$D/state" > /dev/null'
)
fresh_gpt_part() (   # the same with ChatGPT, whose program doesn't tell the size: it is estimated from the pictures
  export FREEFALL_FRESH_DURING=30000 FREEFALL_FRESH_ABOVE=10000 JOB_STEPS=30; open_window fresh_gpt --gpt
  types "a long job"; check "ChatGPT: a long job goes on in a fresh conversation, too" 15 'shows "takes notes" && [[ "$(<"$D/tasks")" == *"Go on with the task." ]] && free'
  types "/usage"; check "ChatGPT: the size of the conversation is known" 3 'grep -oE "about [0-9]+,000 tokens" "$D/out" | grep -vq "about 0,"'
  : > "$D/tasks"; types "What now?"; check "ChatGPT: and between two tasks as well" 6 '[[ "$(<"$D/tasks")" == *"starts afresh"*"User: a long job"*"What now?" ]] && free'
)
voice_hint_part() (   # the tools know whether anybody listens in this window
  open_window voice_hint; types "hello"; within 6 '(( $(tasks) == 1 ))'
  check "without voice, a question doesn't suggest to speak" 2 'grep -qF "\"FREEFALL_NO_VOICE\":\"1\"" "$D/args"'
)

parts=(just_before limits afresh review one_at_a_time race fresh fresh_gpt voice_hint) expected=63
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
