#!/bin/zsh
# grow.sh LIB_DIR: an answer reaches the caption window bit by bit, as the AI writes it. No caption may start again.
emulate -R zsh; setopt no_bg_nice
W=${0:A:h} T=$(mktemp -d "${0:A:h}/grow.XXXXXX") || exit 1
trap 'kill $launcher $window 2>/dev/null; rm -rf "$T"' EXIT
cp "$1/captions.js" "$T/captions.js" && perl "$W/../see-through.pl" "$T/captions.js" || exit 1
mkdir "$T/run"; sleep 60 & launcher=$!
osascript -l JavaScript "$T/captions.js" "$T/run/caption" $launcher 2> "$T/log" & window=$!
put() { print -r -- "$1"$'\n'"$2" > "$T/run/caption.tmp" && mv -f "$T/run/caption.tmp" "$T/run/caption"; }
one="A parachute catches air." two="It slows you down." three="Then you land."
sleep 0.9; put live "🪂 On it…"; sleep 0.5; put live "$one"; sleep 0.5; put live "$one $two"; sleep 0.5; put live "$one $two $three"
sleep 0.2; put end "✅ $one $two $three"; sleep 3; put live "Something else"; sleep 0.5
shown=$(awk -F '\t' '$2 == "screen" { print $3 }' "$T/log")
wanted="show 🪂 On it…"$'\n'"show $one"$'\n'"show ✅ $one"$'\n'"show $two $three"$'\n'"show Something else"
took=$(awk -F '\t' -v one="show $one" -v two="show $two $three" '$3 == one { t = $1 } $3 == two { printf "%d", ($1 - t) * 1000 }' "$T/log")
[[ $shown == "$wanted" ]] || { print -r -- "FAIL  it showed:"$'\n'"$shown"; exit 1; }
(( took >= 2400 && took < 3300 )) || { print "FAIL  the first caption was up for $took ms, not about 2500"; exit 1; }
print PASS
