# compiled NAME: makes the program NAME from NAME.swift in this folder, if it's new or has changed, and sets PROGRAM to its
# path. If that doesn't work it returns 1, with the reason in WHY. Read with `source` by the small starters (elements, button).
compiled() {
  local name=$1 source=$LIB_HERE/$1.swift state=${FREEFALL_STATE:-$HOME/.freefall} new old
  local tools=${FREEFALL_EARS_TOOLS:-/Library/Developer/CommandLineTools}      # tests point this at an empty folder
  # The program's name contains a checksum of its source, so an old one is never used after a change.
  PROGRAM=$state/$name-$(/usr/bin/cksum < "$source" | /usr/bin/tr ' ' '-') WHY=""
  [[ -x $PROGRAM ]] && return 0
  # Without the tools, calling a compiler would make macOS open a window that offers to install them.
  [[ -x $tools/usr/bin/swiftc && -d $tools/SDKs/MacOSX.sdk ]] || { WHY="no compiler"; return 1; }
  mkdir -p "$state" && new=$(mktemp -d "$state/$name-new.XXXXXX") || { WHY="no folder"; return 1; }
  trap 'rm -rf "$new"' EXIT; trap 'exit 1' INT TERM HUP
  "$tools/usr/bin/swiftc" -sdk "$tools/SDKs/MacOSX.sdk" -parse-as-library -O "$source" -o "$new/$name" > "$new/errors" 2>&1 || { WHY="not compiled"; return 1; }
  old=("$state"/$name-<->-<->(N))
  mv -f "$new/$name" "$PROGRAM" && rm -f -- ${old:#$PROGRAM}
  rm -rf "$new"; trap - EXIT INT TERM HUP
}
