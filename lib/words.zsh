# What you say while a task runs goes to Claude at once, between two of its steps, and a long wait ends for it. Claude then goes on, changes course, or
# does both. Nothing is started anew. Read by ../offhand with `source`; only functions and settings here, nothing runs.
#
# Claude's program keeps its input open for that. Each message is a file in a folder of its own: "1" is the task, "2", "3" and so on is what you say later.
# feed_brain hands them over in that order. The program repeats each one at the moment when Claude gets it; lib/printer.js counts them (the file "got"),
# and lets the input end (the file "over" in that folder) when the answer is there and nothing is left to read.
# ChatGPT's program can't do this: there, what you say in hands-free mode waits for the end of the task.
#   takes-words   it is there while a running task can take words
#   words         what the listener has heard for it (lib/listen.js)
#   said-now      how many messages were sent; more than in "got" means: you have just said something (lib/mac-mcp.js ends its waits then)
#   talk          the folder with the messages

TALK_DIR="" SENT=0 MEANWHILE="" LEFT=""
typeset -a SAID_LATER=()          # what was sent after the task, in your words

feed_brain() {   # feed_brain FOLDER: the input of Claude's program
  local dir=$1 n=1
  while [[ -d $dir ]] && kill -0 $$ 2>/dev/null; do
    if [[ -e $dir/$n ]]; then cat "$dir/$n"; n=$(( n + 1 ))
    elif [[ -e $dir/over ]]; then break
    else zselect -t $(( n > 1 ? 5 : 2 )); fi
  done
}
message() {   # message FOLDER NUMBER TEXT
  print -r -- '{"type":"user","message":{"role":"user","content":'"$(json_text "$3")"'}}' > "$1/new" && mv -f "$1/new" "$1/$2"
}
talk_in() { TALK_DIR=$1 SENT=1 SAID_LATER=(); rm -f "$RUN/said-now" "$RUN/got"; print -r -- "$1" > "$RUN/talk"; }   # this folder is for the task that begins now
new_talk() {   # new_talk TASK: a folder with the task
  local dir=$(mktemp -d "$RUN/talk.XXXXXX") || return 1
  talk_in "$dir"; message "$dir" 1 "$1"
}
say_to_brain() {   # say_to_brain WORDS: to the task that is running
  SENT=$(( SENT + 1 )); SAID_LATER+=("$1")
  message "$TALK_DIR" $SENT "(I say this while you are working.) $1"
  print -r -- $SENT > "$RUN/said-now.new" && mv -f "$RUN/said-now.new" "$RUN/said-now"
}
for_offhand() { ( means_restart "$1" || setting_words "$1" || memory_words "$1" || lock_words "$1" || [[ -n $(find_rules "$1") ]] ) > /dev/null 2>&1; }   # is it about Offhand itself, or a rule?
hear_words() {   # called while a task runs. Fails if the task has to be interrupted for them: then they are in SAID
  local heard=""
  mv -f "$RUN/words" "$RUN/words-taken" 2>/dev/null || return 0
  heard=$(<"$RUN/words-taken"); PICKED=$(written_at "$RUN/words-taken") BY_FILE=1; rm -f "$RUN/words-taken"
  [[ $heard == *[[:alnum:]]* ]] || return 0
  if means_stop "$heard"; then print -r -- "you said \"$heard\"" > "$RUN/STOP"; return 0; fi
  if for_offhand "$heard"; then SAID=$heard; return 1; fi
  say "🎤 $heard"
  say_to_brain "$heard"; own_words "$heard" same
}
talk_over() {   # the program has ended: what did Claude get, and what is LEFT?
  local got=1 n
  LEFT=""; rm -f "$RUN/takes-words"
  [[ -n $TALK_DIR ]] || return 0
  [[ -d $TALK_DIR ]] && : > "$TALK_DIR/over"
  [[ -s $RUN/got ]] && got=$(<"$RUN/got"); [[ $got == <1-> ]] || got=1
  for (( n = 1; n <= $#SAID_LATER; n++ )); do
    if (( n < got )); then MEANWHILE+="${MEANWHILE:+ }\"$SAID_LATER[n]\""; else LEFT+="${LEFT:+ }$SAID_LATER[n]"; fi
  done
  [[ -s $RUN/words ]] && { LEFT+="${LEFT:+ }$(<"$RUN/words")"; rm -f "$RUN/words"; }
  TALK_DIR="" SENT=0 SAID_LATER=(); rm -f "$RUN/said-now" "$RUN/got" "$RUN/talk"
}
also_said() { [[ -n $MEANWHILE ]] && print -r -- " (While you were working, I also said: $MEANWHILE)"; return 0; }
