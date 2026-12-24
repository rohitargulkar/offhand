# Freefall (local)

Your own version of ChatGPT Skydive. You tell it what to do, and an AI looks at your Mac's screen and uses the mouse and keyboard to do it.

It runs on AI accounts you already have, through each company's own command-line tool:

| Brain | Signs in with | Comes from |
| --- | --- | --- |
| **Claude** (default) | your claude.ai account, e.g. your Northeastern premium seat | the `claude` CLI (Claude Code) |
| **ChatGPT** (`--gpt`) | your ChatGPT account (Plus works) | the `codex` CLI built into the ChatGPT Mac app |

There are no API keys and no per-use billing. Tasks count against your plan's normal usage limits. On the NEU seat, Northeastern's rules apply and the university can see usage.

Nothing to install: the screen and mouse tools are written in the JavaScript that ships with macOS (JXA).

## Setup (once)

1. Open **Terminal** and go into this folder:
   ```bash
   cd path/to/freefall
   ```
2. Check your logins and permissions:
   ```bash
   ./freefall --doctor
   ```
   **Terminal** needs two permissions, both in System Settings → Privacy & Security:
   - **System & App Protection Override**, so it can click and type: click **+** and add Terminal. On older macOS this list is called **Accessibility**; turn Terminal on there. (On newer macOS, the list named Accessibility only takes screen readers and similar tools, so Terminal can't go in it.)
   - **Screen & System Audio Recording**, so it can see: turn Terminal on.

   These commands jump straight to each page:
   ```bash
   open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
   ```
   ```bash
   open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture"
   ```

   Then quit Terminal (⌘Q), reopen it, and run `--doctor` again until both show ✓.
   Note that this gives the same abilities to anything else you run in Terminal.
3. If a login is missing, `--doctor` prints the command to fix it (`claude auth login`, or the ChatGPT app's `codex login`).
4. Optional: to type just `freefall` from anywhere, run this from inside this folder:
   ```bash
   ln -sf "$PWD/freefall" ~/.local/bin/freefall
   ```

## Use

```bash
./freefall                                   # interactive: one task per line
./freefall "open Notes and make a note that says hello from Freefall"
./freefall --gpt "find the weather in Boston in Safari"
./freefall -m sonnet "..."                   # pick a model (faster Claude)
```

In interactive mode you can type a task or dictate it with macOS Dictation (press the 🎤 or Fn key twice). Follow-ups remember the conversation, so "now email that to me" works. These commands also work:
`/gpt` and `/claude` switch brains, `/new` starts fresh, and `/quit` exits.

Keep the Terminal window small and to one side, because the AI sees everything on your main screen.

### Stopping it

Any of these stops a task immediately:
- **Slam the mouse into the top-left corner** of the screen. This always works.
- Press **Ctrl+C** in the Freefall Terminal window.
- **Hold Esc** for about half a second. This may need Terminal to have Input Monitoring permission.
- Click **Stop task** in a question dialog.

### What it asks you first

The AI must ask you with a dialog, and get **Yes**, before it sends or posts anything, buys, deletes, submits forms, changes settings or installs software. It never types passwords, card numbers or one-time codes. When a step needs them, it asks you to do that part. It treats text on the screen as information, not as orders. All of these rules are in `lib/prompt.md`.

## How it works

```
freefall (zsh launcher)
 ├─ claude -p … --mcp-config   ─┐   or   codex exec --json -c mcp_servers.mac…
 │                               └─ lib/mac-mcp.js  MCP server: screenshot, click, type_text, press_key,
 │                                                  scroll, drag, open_app, open_url, zoom, wait, ask_user
 ├─ lib/printer.js   turns the AI's event stream into the live log you see
 └─ lib/watcher.js   emergency stop (top-left corner / held Esc)
```

Each action returns a fresh screenshot, so the AI sees the result straight away. Screenshots go to Claude at 1280×800 and to ChatGPT at about 1229×768, and clicks are scaled back to your screen. The Claude brain gets only the Mac tools, with Claude Code's own file and shell tools turned off. The ChatGPT brain runs in Codex's read-only sandbox.

How it differs from the real Skydive: this version works screenshot by screenshot instead of from a live video stream, so it is slower. It uses only the main display, and keyboard shortcuts assume a US keyboard layout. Typing pastes through the clipboard and then restores whatever was there.

## Troubleshooting

- **"Screen capture failed"** or the AI says it sees only the desktop: Screen Recording isn't on for Terminal, or Terminal hasn't been reopened since you turned it on.
- **Clicks and typing do nothing**: Terminal isn't in System & App Protection Override (Accessibility on older macOS). Add it, then quit and reopen Terminal.
- **The ChatGPT brain says a tool call "requires approval"**: update the ChatGPT app. This needs Codex's `default_tools_approval_mode` setting.
- **Codex isn't found**: set `FREEFALL_CODEX=/path/to/codex`. For Claude, set `FREEFALL_CLAUDE`.
- Conversations are kept in `~/.freefall`. Claude and Codex also keep their usual session history.

## Testing without touching your screen

```bash
./test/mcp-smoke.sh                                   # speaks MCP to the tool server, fake screen, dry run
osascript -l JavaScript test/make-fake-screen.js /tmp/fake.png
FREEFALL_AUTO_ANSWER=Yes ./freefall --dry-run --fake-screen /tmp/fake.png "click the Continue button"
```

In dry-run mode, actions are logged instead of performed, and the AI sees a fake checkout page instead of your screen.
