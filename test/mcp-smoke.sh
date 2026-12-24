#!/bin/zsh
# Smoke test for lib/mac-mcp.js in dry-run mode against a fake screen: speaks MCP to it
# over stdin/stdout and checks the replies. Touches nothing on the real screen.
emulate -R zsh
HERE=${0:A:h}
LIB=${HERE:h}/lib
WORK=$(mktemp -d "${TMPDIR:-/tmp}/freefall-test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

/usr/bin/osascript -l JavaScript "$HERE/make-fake-screen.js" "$WORK/fake.png" >/dev/null || { print "could not draw the fake screen"; exit 1; }

requests=(
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}'
  '{"jsonrpc":"2.0","method":"notifications/initialized"}'
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"screenshot","arguments":{}}}'
  '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"click","arguments":{"x":960,"y":578}}}'
  '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"press_key","arguments":{"keys":"cmd+shift+t"}}}'
  '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"press_key","arguments":{"keys":"cmd+banana"}}}'
  '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"zoom","arguments":{"x":850,"y":540,"width":240,"height":80}}}'
  '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"type_text","arguments":{"text":"SAVE10 ✓ é","press_return":true}}}'
  '{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"ask_user","arguments":{"question":"Submit the order?"}}}'
  '{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"nope","arguments":{}}}'
)
print -rl -- $requests > "$WORK/in.jsonl"

FREEFALL_DRY_RUN=1 FREEFALL_FAKE_SCREEN="$WORK/fake.png" FREEFALL_LOG="$WORK/actions.log" \
FREEFALL_STOP_FILE="$WORK/STOP" FREEFALL_AUTO_ANSWER="Yes" \
  /usr/bin/osascript -l JavaScript "$LIB/mac-mcp.js" --serve smoke < "$WORK/in.jsonl" > "$WORK/out.jsonl" 2> "$WORK/err.txt"
print "exit: $?"

# Summarize each reply with jq: id, result kind, image size, first text line, isError.
/usr/bin/jq -r '
  if .error then "id \(.id): ERROR \(.error.message)"
  elif .result.tools then "id \(.id): \(.result.tools | length) tools: \([.result.tools[].name] | join(", "))"
  elif .result.protocolVersion then "id \(.id): initialize ok, protocol \(.result.protocolVersion), server \(.result.serverInfo.name)"
  elif .result.content then "id \(.id): \(if .result.isError then "isError " else "" end)\([.result.content[] | if .type == "image" then "[image \(.data | length) b64 chars]" else (.text | split("\n") | .[0:2] | join(" / ")) end] | join(" + "))"
  else "id \(.id): \(.result)" end' "$WORK/out.jsonl"

print -r -- "--- action log"
sed 's/^[^ ]* //' "$WORK/actions.log"
[[ -s $WORK/err.txt ]] && { print -r -- "--- stderr"; cat "$WORK/err.txt"; }

# Decode the first screenshot so a human can eyeball it.
/usr/bin/jq -r 'select(.id == 3) | .result.content[] | select(.type == "image") | .data' "$WORK/out.jsonl" | base64 -D > "${FREEFALL_SMOKE_SHOT:-$WORK/shot.jpg}"
/usr/bin/sips -g pixelWidth -g pixelHeight "${FREEFALL_SMOKE_SHOT:-$WORK/shot.jpg}" | tail -2
