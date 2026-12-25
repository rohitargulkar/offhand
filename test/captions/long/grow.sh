#!/bin/zsh
# grow.sh LIB_DIR: a long answer in the caption window. Every caption has its number, the total is the same from the first
# one on, and nothing starts again when the answer comes a second time, as the final one with a ✅.
emulate -R zsh; setopt no_bg_nice
W=${0:A:h} T=$(mktemp -d "${0:A:h}/grow.XXXXXX") || exit 1
trap 'kill $launcher $window 2>/dev/null; rm -rf "$T"' EXIT
cp "$1/captions.js" "$T/captions.js" && perl "$W/../see-through.pl" "$T/captions.js" && sed -i '' 's/^var MAX_CHARS = 170;/var MAX_CHARS = 50;/' "$T/captions.js" || exit 1
mkdir "$T/run"; sleep 60 & launcher=$!
osascript -l JavaScript "$T/captions.js" "$T/run/caption" $launcher 2> "$T/log" & window=$!
put() { print -r -- "$1"$'\n'"$2" > "$T/run/caption.tmp" && mv -f "$T/run/caption.tmp" "$T/run/caption"; }
one="A parachute catches a lot of air." two="It slows you down quite a bit." three="Then you land on your feet."
sleep 0.9; put live "🪂 On it…"; sleep 0.5; put live "$one $two $three"; sleep 0.5; put end "✅ $one $two $three"
sleep 8; put live "Something else"; sleep 0.5; put end "✅ Something else"; sleep 0.5
shown=$(awk -F '\t' '$2 == "screen" { print $3 }' "$T/log")
wanted="show 🪂 On it…"$'\n'"show (1/3) $one"$'\n'"show (1/3) ✅ $one"$'\n'"show (2/3) $two"$'\n'"show (3/3) $three"$'\n'"show Something else"$'\n'"show ✅ Something else"
took=$(awk -F '\t' -v one="show (1/3) $one" -v two="show (2/3) $two" '$3 == one { t = $1 } $3 == two { printf "%d", ($1 - t) * 1000 }' "$T/log")
[[ $shown == "$wanted" ]] || { print -r -- "FAIL  it showed:"$'\n'"$shown"; exit 1; }
(( took >= 2450 && took < 3500 )) || { print "FAIL  the first caption was up for $took ms, not about 2500 to 3000"; exit 1; }
# With the round button there, it only hands the captions over, and shows none by itself.
kill $window 2>/dev/null; mkdir "$T/run2"; print $launcher > "$T/run2/button"; seen=""
osascript -l JavaScript "$T/captions.js" "$T/run2/caption" $launcher 2> "$T/log2" & window=$!
sleep 0.9; print -r -- "live"$'\n'"$one $two" > "$T/run2/x" && mv -f "$T/run2/x" "$T/run2/caption"; sleep 0.6; seen+="$(<"$T/run2/said")|"
print -r -- "hide" > "$T/run2/x" && mv -f "$T/run2/x" "$T/run2/caption"; sleep 0.5; [[ -e $T/run2/said ]] && seen+="still there"
[[ $seen == "(1/2) $one|" ]] || { print -r -- "FAIL  the button got: $seen"; exit 1; }
grep -q $'\tscreen\tshow' "$T/log2" && { print "FAIL  it also showed them by itself"; exit 1; }
print PASS
