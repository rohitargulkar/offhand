#!/bin/zsh
# long-run.sh FREEFALL_FOLDER NAME: long answers through the whole of Freefall, with a stand-in AI and a see-through caption
# window. Takes about two minutes. Logs in run-NAME/, which must not exist yet.
emulate -R zsh; setopt no_bg_nice
setopt null_glob
zmodload zsh/datetime zsh/zpty || exit 1
W=${0:A:h} H=${0:A:h:h} out=${0:A:h}/run-$2
mkdir "$out" "$out/app copy" || exit 1
cp -p "$1/freefall" "$out/app copy/" && cp -Rp "$1/lib" "$out/app copy/" && perl "$H/see-through.pl" "$out/app copy/lib/captions.js" || exit 1
unset FREEFALL_CAPTIONS FREEFALL_VOICE FREEFALL_BRAIN FREEFALL_MODEL
export FREEFALL_CLAUDE=$H/brain FREEFALL_CODEX=$H/brain LONG_ANSWER=$W/long.json
command=("$out/app copy/freefall" --dry-run --no-voice --fake-screen "$out/app copy/lib/prompt.md")
osascript -l JavaScript "$W/plain.js" "$out/app copy/lib/printer.js" "$W/long.md" > "$out/long.txt"
osascript -l JavaScript "$W/parts.js" "$out/app copy/lib/captions.js" "$out/long.txt" > "$out/parts"

within() { local n=$(( $1 * 20 )); while (( n-- > 0 )); do eval "$2" && return 0; sleep 0.05; done; print -r -- "FAIL  timed out waiting for: $2"; return 1; }
start_part() { D="$out/$1"; mkdir -p "$D/state"; export FREEFALL_STATE=$D/state TEST_TASKS=$D/tasks; : > "$D/user"; perl "$H/record.pl" "$D/state" > "$D/file" & recorder=$!; }
end_part() {
  within ${1:-15} '! pgrep -f "captions.js $D/state/" > /dev/null' && user "the caption window has gone"
  kill $recorder; wait $recorder 2>/dev/null
  sort -n "$D/user" "$D/file" <(grep $'\tscreen\t' "$D/state/captions.log") > "$D/timeline"
}
user() { print -r -- "$EPOCHREALTIME"$'\tuser\t'"$1" >> "$D/user"; }
types() { user "types: $1"; zpty -w W "$1"; }
finish_task() { within 5 '[[ -e $RUN/busy ]]' && within 15 '[[ ! -e $RUN/busy ]]'; user "the task is done"; }

one_shot() { start_part one-shot; user "runs: freefall \"zebra long\""; $command "zebra long" > "$D/out" 2>&1 < /dev/null; user "freefall has ended"; end_part 120; }
window() {
  start_part window
  zpty -b W "${(j: :)${(@q)command}} > ${(q)D}/out 2>&1"
  within 8 'RUN=($D/state/run.*); [[ -n $RUN ]] && grep -q quit "$D/out"'; RUN=${RUN[1]}
  types "zebra long one"; finish_task; sleep 7
  types "zebra two"; finish_task; sleep 0.5
  types "zebra long three"; finish_task; sleep 2
  user "starts to talk"; print -r -- hide > "$RUN/caption.tmp" && mv "$RUN/caption.tmp" "$RUN/caption"   # what the listening box does
  sleep 12; zpty -w W "/quit"; within 5 '! zpty -t W 2>/dev/null'
  end_part
}
one_shot > "$out/one-shot.problems" 2>&1 & window > "$out/window.problems" 2>&1 & wait
cat "$out"/*.problems; perl "$W/judge-run.pl" "$out"
