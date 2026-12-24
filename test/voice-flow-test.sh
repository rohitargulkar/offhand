#!/bin/zsh
# Tests how spoken and typed tasks reach Freefall's prompt, and which window has the voice keys.
# Uses a stand-in for the AI. Shows no windows, doesn't use the microphone, and takes about 10 seconds.
#   voice-flow-test.sh [PART...]     PART is spoken, typed, piped, two_windows or killed; all of them by default
emulate -R zsh
setopt null_glob

F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall voice test.XXXXXX") || exit 1   # a path with spaces, on purpose
T=${T:A}
trap 'rm -rf "$T"' EXIT

cat > "$T/brain" <<'EOF'
#!/bin/sh
if [ "$1" = auth ]; then echo '{"loggedIn":true,"orgName":"stand-in (test)"}'; exit 0; fi
for task; do :; done; [ "$1" = -p ] && [ "${2#--}" = "$2" ] && task=$2
printf '%s\n' "$task" >> "$TASKS"
printf '%s\n' '{"type":"system","subtype":"init","session_id":"test","model":"stand-in","mcp_servers":[{"name":"mac","status":"connected"}]}'
sleep 0.6
printf '%s\n' '{"type":"result","subtype":"success","is_error":false,"result":"Done."}'
EOF
chmod +x "$T/brain"

within() {   # within SECONDS 'condition': wait until it is true
  local n=$(( $1 * 20 ))
  while (( n-- > 0 )); do eval "$2" && return 0; sleep 0.05; done
  return 1
}
check() {   # check "what" SECONDS 'condition'
  if within $2 "$3"; then print -r -- "ok    $1"; else print -r -- "FAIL  $1"; fi
}
prepare() {   # files for one Freefall window, in $D
  mkdir -p "$D"; : > "$D/tasks"
  export FREEFALL_CLAUDE=$T/brain FREEFALL_STATE=$D/state TASKS=$D/tasks FREEFALL_LISTEN_NO_MIC=1
  command=("$F/freefall" --dry-run --fake-screen "$F/README.md" --no-captions)
}
wait_for_window() {
  within 8 '[[ -s $D/state/listen.log ]]' || print "FAIL  the window didn't start"
  RUN=($D/state/run.*); RUN=${RUN[1]:-$D/none}
}
open_window() {   # interactive mode, with nothing typed
  prepare; mkfifo "$D/in"
  $command < "$D/in" > "$D/out" 2>&1 &
  WINDOW=$!
  exec 3> "$D/in"
  wait_for_window
}
speak() { print -r -- "$1" > "$RUN/spoken.tmp" && mv "$RUN/spoken.tmp" "$RUN/voice-task"; }   # what the listening box does
listener_gone() { ! pgrep -f "listen.js $1" > /dev/null; }

spoken_part() (
  D="$T/spoken"; open_window
  check "the listener starts with interactive mode" 1 'grep -q ready "$D/state/listen.log"'
  odd='He said "hi" & paid $5 for `café` \n 🪂'
  speak "$odd"
  check "Freefall is marked busy while a task runs" 3 '[[ -e $RUN/busy ]]'
  check "a spoken task reaches the AI word for word" 3 '[[ "$(<"$D/tasks")" == "$odd" ]]'
  check "Freefall is free again afterwards" 6 '[[ ! -e $RUN/busy ]]'
  check "the window shows what was said" 1 'grep -qF -- "🎤 $odd" "$D/out"'
  speak "Quit."
  check "saying Quit closes Freefall" 4 '! kill -0 $WINDOW 2>/dev/null'
  check "its listener goes too" 4 'listener_gone "$RUN"'
  check "nothing is left in the state folder" 2 '[[ ! -d $RUN && ! -e $D/state/listener ]]'
)

typed_part() (   # in a real terminal, where half a line waits for Return
  zmodload zsh/zpty || exit 1
  D="$T/typed"; prepare
  zpty -b W "${(j: :)${(@q)command}} > ${(q)D}/out 2>&1"
  wait_for_window
  zpty -w -n W "typed ta"; sleep 0.5
  speak "spoken first"
  check "a spoken task runs while a line is half typed" 4 '[[ "$(<"$D/tasks")" == "spoken first" ]]'
  within 6 '[[ ! -e $RUN/busy ]]'
  zpty -w W "sk"
  check "the half-typed line then arrives whole" 4 '[[ "$(tail -n 1 "$D/tasks")" == "typed task" ]]'
  within 6 '[[ ! -e $RUN/busy ]]'
  zpty -w W ""; zpty -w W "/quit"
  check "typing /quit closes Freefall" 4 '! zpty -t W 2>/dev/null'
  check "an empty line isn't sent as a task" 1 '(( $(wc -l < "$D/tasks") == 2 ))'
)

piped_part() (
  D="$T/piped"; prepare
  print -r -- $'first task\nsecond task' | $command > "$D/out" 2>&1 &
  WINDOW=$!
  check "piped-in tasks run one after another" 10 '[[ "$(<"$D/tasks")" == $'\''first task\nsecond task'\'' ]]'
  check "Freefall closes at the end of the input" 5 '! kill -0 $WINDOW 2>/dev/null'
)

two_windows_part() (
  D="$T/two"; mkdir -p "$D/a" "$D/b"
  export FREEFALL_LISTEN_NO_MIC=1
  sleep 40 & a=$!
  sleep 40 & b=$!
  osascript -l JavaScript "$F/lib/listen.js" "$D/a" $a "$D/owner" 2> "$D/a.log" &
  within 5 'grep -q ready "$D/a.log"'
  osascript -l JavaScript "$F/lib/listen.js" "$D/b" $b "$D/owner" 2> "$D/b.log" &
  check "a second window gets both voice keys" 5 'grep -q "ready.*F18.*Cmd+Comma" "$D/b.log"'
  check "the first window gives them up" 4 'grep -q another "$D/a.log"'
  rm -rf "$D/b"
  check "the first window gets both back when the second closes" 5 '(( $(grep -c "ready.*F18.*Cmd+Comma" "$D/a.log") == 2 ))'
  kill $a $b 2>/dev/null
  check "a listener leaves when its Freefall is gone" 4 'listener_gone "$D/a"'
)

killed_part() (
  D="$T/killed"; open_window
  kill -KILL $WINDOW
  check "the listener leaves even if Freefall is killed" 4 'listener_gone "$RUN"'
)

parts=(spoken typed piped two_windows killed) expected=19
(( $# )) && parts=("$@") expected=0
for part in $parts; do ${part}_part > "$T/$part.result" 2>&1 & done
wait
for part in $parts; do print -r -- "[$part]"; cat "$T/$part.result"; done
if grep -q '^FAIL' "$T"/*.result; then
  print "FAIL"
  for log in "$T"/*/out "$T"/*/state/listen.log "$T"/two/*.log; do print -r -- "--- ${log#$T/}"; tail -n 15 "$log"; done
  exit 1
fi
passed=$(cat "$T"/*.result | grep -c '^ok')
(( passed > 0 && (expected == 0 || passed == expected) )) && print "PASS" || { print "FAIL: some checks didn't run"; exit 1; }
