#!/bin/zsh -f
# Tries setup and its uninstall in a temporary folder that stands in for the home folder.
#   setup-test.sh
# It never touches the real home folder, login items, permissions or settings, and never starts Freefall. The switches
# for the shortcut and the 🎤 key are replaced by files that only write down that they were called, and nothing may call them.
emulate -R zsh
F=${0:A:h:h}
T=$(mktemp -d "${TMPDIR:-/tmp}/freefall setup.XXXXXX") || exit 1; T=${T:A}
trap 'rm -rf "$T"' EXIT
refuse() { print -u2 -r -- "REFUSED, nothing was run: $1"; exit 2; }
A="$T/a copy/freefall" H=$T/home; mkdir -p "$A" "$H" "$T/nobody"
cp -Rp "$F/freefall" "$F/setup" "$F/lib" "$A/" || exit 1
for part in shortcut mic-key; do print -l '#!/bin/zsh -f' "print called $part \$1 >> ${(q)T}/called" > "$A/lib/freefall-$part"; done
[[ $(cat "$A"/lib/freefall-{shortcut,mic-key} | grep -c '^print called') == 2 ]] || refuse "the stand-ins don't fit"
grep -q '^    elif (( pretend )); then say "  would: switch off' "$A/setup" || refuse "this setup could change the real login items in a test"
[[ $H == ${TMPDIR:A}/* || $H == /private/tmp/* ]] || refuse "$H isn't a temporary folder"

passed=0 failed=0
try() { out=$(HOME=$T/nobody PATH=/usr/bin:/bin "$A/setup" "$@" --into "$H" 2>&1); code=$?; }
check() { if eval "$2"; then print -r -- "ok    $1"; (( ++passed )); else print -r -- "FAIL  $1"; print -r -- "$out" | sed 's/^/        /'; (( ++failed )); fi; }
files() { (cd "$H" && find . | sort | tr '\n' ' '); }
link=$H/.local/bin/freefall

try --check; check "--check changes nothing" '[[ $code == 0 && $(files) == ". " ]]'
check "and says which AI tools are there or missing" '[[ $out == *"command-line tool"* ]]'
try --dry-run; check "a dry run says what it would do, and changes nothing" '[[ $code == 0 && $(files) == ". " && $out == *"would: add the link"* ]]'
try; check "setup adds the link and nothing else" '[[ $code == 0 && $(files) == ". ./.local ./.local/bin ./.local/bin/freefall " && ${link:A} == "$A/freefall" ]]'
check "and says how to make Terminal find it" '[[ $out == *".zshrc"* && ! -e $H/.zshrc ]]'
try; check "a second time, it changes nothing" '[[ $code == 0 && $out == *"already there"* ]]'
mkdir -p "$H/.freefall" "$H/Library/LaunchAgents"; print log > "$H/.freefall/listen.log"; : > "$H/Library/LaunchAgents/com.freefall.shortcut.plist"
before=$(files); try --uninstall --data --dry-run; check "a dry run of the uninstall changes nothing" '[[ $code == 0 && $(files) == "$before" && $out == *"would: remove the link"* ]]'
sleep 30 & print -n $! > "$H/.freefall/listener"; try --uninstall; check "it doesn't uninstall while Freefall runs" '[[ $code == 1 && $(files) == *bin/freefall* && $out == *"still running"* ]]'
kill %1; wait 2>/dev/null; rm "$H/.freefall/listener"
try --uninstall; check "uninstall removes the link and keeps the logs" '[[ $code == 0 && ! -L $link && -e $H/.freefall/listen.log ]]'
try --uninstall --data; check "--data moves the logs to the Trash, so nothing is lost" '[[ $code == 0 && ! -e $H/.freefall && -n $(echo "$H"/.Trash/freefall-logs-*/listen.log(N)) ]]'
print mine > "$link"; try; check "setup never replaces somebody else's file" '[[ $code == 1 && $(<"$link") == mine ]]'
try --uninstall; check "and uninstall never removes it" '[[ $code == 0 && $(<"$link") == mine ]]'
rm "$link"; ln -s /somewhere/else/freefall "$link"; try; check "the same for a link to another Freefall" '[[ $code == 1 && $(readlink "$link") == /somewhere/else/freefall ]]'
try --uninstall; check "which uninstall leaves alone, too" '[[ $code == 0 && -L $link ]]'
try --nonsense; check "a wrong option is refused" '[[ $code == 2 ]]'
out=$(HOME=$H "$A/setup" --into "$H" 2>&1); code=$?; check "--into refuses the home folder" '[[ $code == 2 ]]'
check "the folder that stood for the real home stays empty" '[[ -z $(ls -A "$T/nobody") ]]'
check "the switches for the shortcut and the 🎤 key were never called" '[[ ! -e $T/called ]]'
if (( failed == 0 && passed == 18 )); then print PASS; else print "FAIL: $passed ok, $failed failed, 18 expected"; exit 1; fi
