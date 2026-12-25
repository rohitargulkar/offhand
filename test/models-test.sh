#!/bin/zsh
# Tests which model and effort a task gets, with a stand-in for the AI. Nothing here uses Claude, ChatGPT, the internet, the
# microphone, the mouse or the real screen: see limits-test.sh, whose safe copy of Offhand this uses.
#   models-test.sh [PART...]
emulate -R zsh
setopt null_glob no_bg_nice extended_glob
zmodload zsh/datetime || exit 1
F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/offhand models test.XXXXXX") || exit 1
T=${T:A}
trap 'rm -rf "$T"' EXIT
source "$F/test/refuse.zsh" && (( $+functions[refuse] )) || exit 2
head=$(sed -n '/^A="\$T\/a copy"$/,/^\[\[ "\$(functions prepare)" ==/p' "$F/test/limits-test.sh"); [[ $head == *'no-voice'* ]] || refuse "limits-test.sh has changed"
eval "$head"
unset OFFHAND_EFFORT OFFHAND_TERRA OFFHAND_MODEL
arg() { grep -xA1 -- "$1" "$D/args" 2>/dev/null | tail -n 1; }   # what the AI's program was started with
runs_on() { [[ $(arg $([[ -n $GPT ]] && print -- -m || print -- --model)) == $1 && $(arg --effort) == $2 ]]; }
OPUS=claude-opus-5-6 TERRA=gpt-6.1-terra SOL=gpt-6.1-sol ASTRA=gpt-6.3-astra
task() { local end=${1##* }; : > "$D/args"; types "$1"; within 8 '[[ -s $D/args && $(last_task) == *"$end" ]] && free'; }   # and wait until it is done

words_part() (   # what counts as a setting, without starting anything
  brain=gpt; say() { :; }; source "$F/lib/choice.zsh"
  hears() { local got=no; setting_words "$1" && got="$SAYS_MODEL/$SAYS_EFFORT/$SAYS_ONCE/$SAYS_ASK"; [[ $got == $2 ]] && print "ok    \"$1\" -> $2" || print "FAIL  \"$1\" -> $got, not $2"; }
  hears "Effort high." /high/0/0;               hears "set the effort to extra high" /xhigh/0/0
  hears "Offhand, effort automatic, please" /auto/0/0; hears "high effort" /high/0/0
  hears "use high effort for this" /high/1/0;   hears "Use Sol." sol//0/0
  hears "switch to soul" sol//0/0;              hears "use Astra" astra//1/0
  hears "automatic model" auto//0/0;            hears "Which model are you using?" //0/1
  hears "what effort" //0/1;                    hears "maximum effort" /max/0/0
  hears "open the high effort workout" no;      hears "use sol to open notes" no
  hears "text Saul" no;                         hears "effort" no
  hears "write about effort high and low" no;   hears "stop" no
  once() { local got=no; ONCE_MODEL="" ONCE_EFFORT=""; once_words "$1" && got="$ONCE_MODEL/$ONCE_EFFORT"; [[ $got == $2 ]] && print "ok    in a task: \"$1\" -> $2" || print "FAIL  in a task: \"$1\" -> $got, not $2"; }
  once "Use Astra for this: build a game" astra/;       once "use sol with high effort to sort my notes" sol/high
  once "use high effort for this: sort my notes" /high; once "sort my notes, use max effort" /max
  once "sort my notes with extra high effort for this" /xhigh
  once "open notes, use terra" terra/;                  once "search for astra" no
  once "write a high effort essay" no;                  once "find a video on sol" no
  once "open the page on low effort recipes" no
)
claude_part() (   # Claude: always Opus 5.6 at medium, unless you say otherwise
  open_window claude
  task "first"; check "Claude runs on Opus 5.6 at medium effort" 1 'runs_on $OPUS medium && shows "Opus 5.6 · medium (automatic)"'
  check "the bubble says so, too" 1 'bubble | grep -q "On it… Opus 5.6 · medium"'
  types "/effort high"; task "second"; check "/effort high counts from the next task on, in the same conversation" 1 'runs_on $OPUS high && grep -qx -- --resume "$D/args"'
  task "third"; check "and stays" 1 'runs_on $OPUS high'
  task "use low effort for this: fourth"; check "for one task, your words with it win" 1 'runs_on $OPUS low'
  task "fifth"; check "after that, your setting is back" 1 'runs_on $OPUS high'
  : > "$D/args"; n=$(tasks); says "Effort automatic."; check "by voice: automatic again, and no task starts for that" 3 'shows "effort: medium (automatic)" && (( $(tasks) == n )) && [[ ! -s $D/args ]]'
  task "sixth"; check "so it is medium again" 1 'runs_on $OPUS medium'
  types "/model sol"; check "a ChatGPT model isn't taken for Claude" 3 'shows "Sol runs on ChatGPT. Type /gpt first."'
  types "/effort banana"; check "nor a level that doesn't exist" 3 'shows "Like this: /effort high."'
  types "wait for it"; within 6 '[[ $(last_task) == "wait for it" ]] && ! free'; : > "$D/args"; says "Effort high."
  check "said in the middle of a task, it goes on with the new effort and the same conversation" 6 'runs_on $OPUS high && grep -qx -- --resume "$D/args" && [[ $(last_task) == *"I only said something to Offhand itself. Go on with the task."* ]]'
  within 6 free; types "ask me"; within 6 '[[ $(last_task) == "ask me" ]] && ! free'; says "Effort low."
  check "while a question is open, that is no answer to it" 6 '[[ $(last_task) == *"I haven'\''t answered your question yet"* ]] && [[ ! -e $RUN/said-yes ]] && runs_on $OPUS low'
  within 6 free; types "/effort automatic"; types "use max effort for this: wait here"; within 6 '[[ $(last_task) == *"wait here" ]] && ! free'; : > "$D/args"; says "And scroll down."
  check "what you add to a task keeps the effort of that task" 6 'runs_on $OPUS max'
  within 6 free; types "/effort automatic"; types "use max effort for this: wait there"; within 6 '[[ $(last_task) == *"wait there" ]] && ! free'; : > "$D/args"; says "Effort low."
  check "\"effort low\" in the middle of a task wins over what you said with it" 6 'runs_on $OPUS low'
  within 6 free; types "/effort automatic"; task "seventh"; check "but the next task doesn't" 1 'runs_on $OPUS medium'
)
gpt_part() (   # ChatGPT: Sol unless you say otherwise
  export OFFHAND_TERRA=0; GPT=1; open_window gpt --gpt   # the rules for Terra have a part of their own
  task "first"; check "ChatGPT runs on Sol at medium effort, not on Astra" 1 'runs_on $SOL medium && shows "Sol · medium (automatic)"'
  types "/model terra"; task "second"; check "/model terra" 1 'runs_on $TERRA medium && shows "Terra · medium (model: you chose this, effort: automatic)"'
  types "/model automatic"; task "third"; check "/model automatic" 1 'runs_on $SOL medium'
  types "/model astra"; task "fourth"; check "Astra, by name, at low effort" 1 'runs_on $ASTRA low'
  task "fifth"; check "and only for one task" 1 'runs_on $SOL medium'
  says "Use Astra."; within 3 '(( $(grep -c "Astra for the next task only" "$D/out") == 2 ))'; task "sixth"; check "by voice, too" 1 'runs_on $ASTRA low'
  types "/model astra"; task "use high effort for this: sixth and a half"; check "an effort that you say with a task doesn't drop the model you chose for it" 1 'runs_on $ASTRA high'
  types "/claude"; within 5 'shows "Brain: Claude"'; GPT=""; task "seventh"; check "/claude goes back to Opus" 1 'runs_on $OPUS medium'
  types "/gpt"; within 5 'shows "Brain: ChatGPT"'; GPT=1; task "eighth"; check "/gpt takes Sol, not the program's own choice" 1 'runs_on $SOL medium'
)
launch_part() (   # at the start
  one() { : > "$D/args"; "${command[@]}" "$@" > "$D/out" 2>&1 < /dev/null; }
  prepare launch; GPT=1; one --gpt -m sol --effort high "one"; check "offhand --gpt -m sol --effort high" 1 'runs_on $SOL high'
  one --gpt -m astra "two"; check "-m astra" 1 'runs_on $ASTRA low'
  GPT=""; one -m sonnet "three"; check "-m sonnet, as before" 1 'runs_on sonnet medium'
  OFFHAND_EFFORT=max one "four"; check "OFFHAND_EFFORT" 1 'runs_on $OPUS max'
  CLAUDE_CODE_EFFORT_LEVEL=max one "five"; check "a setting of Claude Code can't change it behind your back" 1 'runs_on $OPUS medium && ! grep -q CLAUDE_CODE_EFFORT_LEVEL "$D/env"'
  one -m sol "six"; code=$?; check "-m sol without --gpt is refused" 1 '(( code == 2 )) && shows "Add --gpt" && [[ ! -s $D/args ]]'
  one --effort banana "seven"; code=$?; check "so is an unknown effort" 1 '(( code == 2 )) && [[ ! -s $D/args ]]'
)

rules_part() (   # which model the rules pick
  brain=gpt; say() { :; }; SESSION_ID="" TALK="" NOTE=""; OFFHAND_TERRA=1; source "$F/lib/choice.zsh"; source "$F/lib/memory.zsh"; source "$F/lib/apps.zsh"
  picks() { choose "$1"; local got=$(model_name $NOW_MODEL); [[ $got == $2 ]] && print -r -- "ok    $2: $1" || print -r -- "FAIL  $1 -> $got, not $2"; }
  for s in "open YouTube" "Open YouTube and play some jazz." "search YouTube for jazz and play it" "show me the weather" "play lofi music" "pause the video" "search for pasta recipes" \
    "open Spotify" "find a video about volcanoes" "go to wikipedia" "what's the weather today" "mute the sound" "look up the capital of Peru" "Please open the calculator" "check the weather"; do picks "$s" Terra; done
  for s in "open ChatGPT and build me a mini game" "text Mom I'm late" "delete that file" "buy it" "sort this out" "open Mail and reply to Ann" "send the report" "open Amazon and order batteries" \
    "make a playlist" "open settings" "open Terminal" "log in to my bank" "open the notes and write a poem" "find the best laptop" "compare these prices" "download the file" "open Chrome then clear history" \
    "open the form and fill it in" "rename the folder" "cancel my subscription" "do my homework" "scroll" "hello" "open YouTube, find a long video about the history of Rome and start it at minute five" \
    "show me the page. Accept the cookies" "find a gift for \$20" "accept the invitation" "book a table" "post this" "quit Safari" "move the window" "open my email and unsubscribe" "install Zoom" "öffne YouTube"; do picks "$s" Sol; done
  SESSION_ID=x SESSION_BRAIN=gpt TALK="User: a"; SESSION_MODEL=$TERRA
  picks "play it again" Terra; picks "now send it to Ann" Sol; picks "make it bigger" Sol; picks "open the second one" Terra
  SESSION_MODEL=$SOL; picks "play it again" Sol; picks "open the cheaper one" Sol; picks "open YouTube" Terra
  [[ $HOW == new ]] && print "ok    down to Terra is a new conversation" || print "FAIL  down to Terra is a new conversation"
  NOTE="(I had stopped you.)"; picks "open YouTube" Sol; NOTE=""; TALK=${(l:30001::x:)}; picks "open YouTube" Sol; TALK=""
  SESSION_MODEL=$ASTRA; picks "make it bigger" Sol; SESSION_MODEL=$SOL
  SESSION_MODEL=$TERRA RAISED=1; choose "open YouTube" same; [[ $NOW_MODEL == $SOL ]] && print "ok    Sol keeps a task that it has taken over" || print "FAIL  Sol keeps a task that it has taken over"; RAISED=0 SESSION_MODEL=$SOL
  choose "open YouTube" same; [[ $NOW_MODEL == $SOL ]] && print "ok    in the middle of a task, never down" || print "FAIL  in the middle of a task, never down"
  SET_MODEL=$SOL; picks "open YouTube" Sol; SET_MODEL=$TERRA; picks "send it" Terra; SET_MODEL=""
  TERRA_ON=0; SESSION_ID=""; picks "open YouTube" Sol; brain=claude; picks "open YouTube" "Opus 5.6"
  # the ladder for the AI
  brain=gpt; step() { local got; NOW_MODEL=$1 NOW_EFFORT=$2 MODEL_BY=$3 EFFORT_BY=$4; got=$(ladder $5) || got=no; [[ $got == $6 ]] && print -r -- "ok    ladder $5 from ${(j: :)@[1,4]}: $6" || print -r -- "FAIL  ladder $5 from ${(j: :)@[1,4]}: $got, not $6"; }
  step $TERRA medium rules rules up "$SOL medium"; step $SOL medium rules rules up "$SOL high"; step $SOL high rules AI up no
  step $SOL medium rules you up no;                step $TERRA low rules you up "$SOL low";     step $TERRA medium you rules up "$TERRA high"
  step $ASTRA low you rules up no;                 step $OPUS medium rules rules up "$OPUS high"; step $OPUS high rules AI up no
  step $OPUS xhigh rules rules up no;              step $OPUS medium rules rules down "$OPUS low"; step $OPUS low rules AI down no
  step $OPUS max rules you down no
)

# The handover with the real tool server in dry-run mode: test/fake-brain.py is a stand-in for the AI that uses it.
tools_window() { prepare "$@"; osascript -l JavaScript "$F/test/make-fake-screen.js" "$D/screen.png" > /dev/null; command[4]=$D/screen.png; export OFFHAND_CLAUDE="$F/test/fake-brain.py" OFFHAND_CODEX="$F/test/fake-brain.py"; mkfifo "$D/in"; $command < "$D/in" > "$D/out" 2>&1 & WINDOW=$!; exec 3> "$D/in"; started; }
runs() { grep -c "^run" "$D/calls"; }
run_nr() { grep "^run" "$D/calls" | sed -n "$1p"; }
does() { : > "$D/calls"; : > "$D/tasks"; n=$(grep -c "Done in" "$D/out"); types "$1"; within ${2:-20} '(( $(grep -c "Done in" "$D/out") > n )) && free'; }
handover_part() (
  export OFFHAND_TERRA=1; GPT=1; tools_window handover --gpt
  does "open risky page"; check "before a risky step, Terra hands over to Sol, in the same conversation" 1 '[[ "$(run_nr 1)" == "run $TERRA medium new"* && "$(run_nr 2)" == "run $SOL medium resume"* ]] && (( $(runs) == 2 ))'
  check "nothing risky was done, and Terra got nothing more done after that" 1 'grep -q "^$TERRA click Send -> .*Offhand now changes" "$D/calls" && grep -q "^$TERRA click After -> Nothing was done" "$D/calls" && ! grep -q "DRY .*After" "$RUN/actions.log"'
  check "Sol gets the log, and hears that a Yes doesn't count and nothing is to be repeated" 1 'grep -q "Don'\''t repeat what is already done" "$D/tasks" && grep -q "DRY click.*Menu" "$D/tasks" && grep -q "ask again" "$D/tasks"'
  check "you see it" 1 'shows "🔁 Switching to Sol · medium: this step needs more care" && bubble | grep -q "Switching to Sol"'
  types "/new"; does "open stuck page"; check "two failed steps: Sol takes over" 1 '[[ "$(run_nr 2)" == "run $SOL medium resume"* ]] && shows "two steps didn'\''t work" || shows "two steps didn’t work"'
  types "/new"; does "open endless page"; check "twelve steps: Sol takes over" 1 '[[ "$(run_nr 2)" == "run $SOL medium resume"* ]] && (( $(grep -c "^$TERRA scroll -> Done" "$D/calls") == 12 ))'
  types "/new"; : > "$D/quiet-end"; does "open risky page"; rm -f "$D/quiet-end"; check "even if Terra ends by itself at that moment" 1 '(( $(runs) == 2 )) && [[ "$(run_nr 2)" == "run $SOL medium resume"* ]]'
  types "/new"; : > "$D/no-takeover"; does "open risky page"; rm -f "$D/no-takeover"
  check "if Sol can't take over the conversation, Terra takes notes, and Sol starts a new one with them" 1 '[[ "$(run_nr 2)" == "run $SOL medium resume"* && "$(run_nr 3)" == "run $TERRA "*" resume notes" && "$(run_nr 4)" == "run $SOL medium new"* ]]'
  check "with your words, the notes and the log" 1 'grep -q "in the user'\''s words: open risky page" "$D/tasks" && grep -q "Clicked Menu, then came to Send" "$D/tasks" && grep -q "Another AI model began it" "$D/tasks" && (( $(runs) == 4 ))'
  types "/new"; : > "$D/no-takeover"; : > "$D/no-notes"; does "open risky page"; rm -f "$D/no-takeover" "$D/no-notes"
  check "and without notes, it goes by the log" 1 '[[ "$(run_nr 4)" == "run $SOL medium new"* ]] && grep -q "(none: go by the log" "$D/tasks" && grep -q "DRY click.*Menu" "$D/tasks"'
  types "/new"; types "/model terra"; does "open risky page"; check "if you chose Terra yourself, there is no handover" 1 '(( $(runs) == 1 )) && [[ "$(run_nr 1)" == "run $TERRA medium new"* ]] && ! grep -q "Offhand now changes" "$D/calls"'
  types "/model automatic"; types "/new"; : > "$D/calls"; types "open lazy page"; within 10 'grep -q "^$TERRA scroll" "$D/calls"'; says "Stop."; within 6 free
  check "a stop is still a stop" 1 '(( $(runs) == 1 )) && shows "Stopped."'
  types "/new"; : > "$D/calls"; : > "$D/slow-takeover"; types "open risky page"; within 15 '(( $(runs) == 2 ))'; halts "Esc held down"; within 6 free; rm -f "$D/slow-takeover"
  check "also while Sol takes over" 1 '(( $(runs) == 2 )) && ! grep -q "^$SOL" "$D/calls"'
)
effort_part() (   # the AI asks for more or less
  tools_window effort
  does "greedy job"; check "more effort: once, in the same conversation, and never above high" 1 '[[ "$(run_nr 1)" == "run $OPUS medium new"* && "$(run_nr 2)" == "run $OPUS high resume"* ]] && (( $(runs) == 2 )) && shows "Switching to Opus 5.6 · high: this is hard"'
  check "then the AI doesn't even have the tool for more any longer" 1 'grep "^tools" "$D/calls" | sed -n 1p | grep -q "more,less" && [[ $(grep "^tools" "$D/calls" | sed -n 2p) == "tools less" ]]'
  does "plain job"; check "the next task is at medium again" 1 '[[ "$(run_nr 1)" == "run $OPUS medium resume"* ]]'
  does "lowering job"; check "less effort works, too" 1 '[[ "$(run_nr 2)" == "run $OPUS low resume"* ]] && (( $(runs) == 2 ))'
  types "/effort medium"; does "greedy job"; check "if you have set the effort, the AI can't change it" 1 '(( $(runs) == 1 )) && [[ $(grep "^tools" "$D/calls") == "tools none" ]]'
  types "/effort automatic"; types "/long 100"; within 4 'shows "Type yes to allow it"'; types "yes"; within 4 'shows "Now type or say the long job"'
  does "greedy endless job" 40; check "in a long job, more effort ends after 20 steps" 1 '[[ "$(run_nr 2)" == "run $OPUS high resume"* && "$(run_nr 3)" == "run $OPUS medium resume"* ]] && (( $(runs) == 3 ))'
  : > "$D/calls"; types "asking job"; within 10 'grep -q "^run" "$D/calls"'; within 10 free; check "a made-up request in the file can't get Astra or max" 1 '! grep -qE "astra|max" "$D/calls"'
)

parts=(words claude gpt launch rules handover effort) expected=158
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
  for log in "$T"/*/{out,tasks,bubble}; do [[ -s $log ]] && { print -r -- "--- ${log#$T/}"; tail -n 25 "$log"; }; done
  exit 1
fi
passed=$(cat "$T"/*.result | grep -c '^ok')
(( passed > 0 && (expected == 0 || passed == expected) )) && print "PASS: $passed checks" || { print "FAIL: $passed checks ran, not $expected"; exit 1; }
