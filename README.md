# Freefall (local)

Your own version of ChatGPT Skydive. You tell it what to do, and an AI looks at your Mac's screen and uses the mouse and keyboard to do it.

It runs on AI accounts you already have, through each company's own command-line tool:

| Brain | Signs in with | Comes from |
| --- | --- | --- |
| **Claude** (default) | your claude.ai account, e.g. a university premium seat | the `claude` CLI (Claude Code) |
| **ChatGPT** (`--gpt`) | your ChatGPT account (Plus works) | the `codex` CLI built into the ChatGPT Mac app |

There are no API keys and no per-use billing. Tasks count against your plan's normal usage limits. Freefall also ignores any API keys set in your Terminal, because these tools would otherwise use them and send you a bill. If your seat comes from a university or an employer, their rules apply and they can see usage.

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
./freefall                                   # interactive: type or say one task after another
./freefall "open Notes and make a note that says hello from Freefall"
./freefall --gpt "find the weather in Boston in Safari"
./freefall -m sonnet "..."                   # pick a model (faster Claude)
```

In interactive mode you can type a task or say it (see below). Follow-ups remember the conversation, so "now email that to me" works. These commands also work:
`/voice` opens the listening box, `/gpt` and `/claude` switch brains, `/new` starts fresh, and `/quit` exits.

Keep the Terminal window small and to one side, because the AI sees everything on your main screen.

### Talking to it

Keep a Freefall window open in the background. Then talk to it from any app, in one of two ways:

- **Hold Cmd and the right Shift key**, talk, and let go. Letting go sends it.
- **Press Cmd+Comma**, talk, and press it again to send. You can also fix the words by typing, and send with Return.

A dark box appears at the bottom of the screen. Wait until it says **Listening**; your words appear as you speak. **Esc** or a click somewhere else cancels.

You can also talk while Freefall is busy. It holds still while you speak, then drops what it was doing and does what you said, and it still knows what you talked about before. If you cancel, it goes on with its task. If you only say "stop", "cancel" or "never mind", it stops. When it asks you something in a dialog, you can say the answer the same way.

The box uses macOS Dictation, so Dictation must be on in System Settings → Keyboard. Typing `/voice` in the Freefall window opens the same box.

While a Freefall window is open, Cmd+Comma doesn't open Settings in your other apps. Use their menus instead, or start Freefall with `--no-voice`, which leaves out the box and all its keys.

#### With the 🎤 key

You can give the 🎤 key to Freefall. Then you hold just that key, talk, and let go:

```bash
./freefall --mic-key on
```

After that, the key no longer opens Siri or normal Dictation, and without a Freefall window it does nothing. In other apps you can still dictate with Edit → Start Dictation. This puts the key back to normal:

```bash
./freefall --mic-key off
```

`on` makes macOS treat 🎤 as a right Control key, which MacBook keyboards don't have. This applies to the built-in keyboard only. It also adds a small login item called `freefall-mic-key`, because macOS forgets the change when it restarts. `off` removes both, and `./freefall --mic-key status` shows how things stand.

Any other keyboard or button that sends right Control while you hold it should work the same way, without `--mic-key`.

### Captions

While a task runs, the AI's short notes appear as captions at the bottom of your screen, followed by the result. Long answers come in several parts, like movie subtitles, and go away after a few seconds. Your own words aren't repeated there.

- To turn them off, use `./freefall --no-captions`.
- The AI's screenshots leave the captions out (checked on macOS 27.3), so they never cover what it needs to see. Screen recordings leave them out too. To record them, start Freefall with `FREEFALL_CAPTIONS_RECORDABLE=1`; the AI then sees them as well.

### Stopping it

Any of these stops a task immediately:
- **Slam the mouse into the top-left corner** of the screen. This always works, also in the middle of a drag. With several displays, each one has its own corner.
- Press **Ctrl+C** in the Freefall Terminal window.
- **Hold Esc** for about half a second. This may need Terminal to have Input Monitoring permission.
- Say **"stop"**.
- Click **Stop task** in a question dialog.

Anything you had typed into the Freefall window during that task is dropped, so it can't start by itself. The next task still knows the conversation.

### What it asks you first

The AI is told to ask you with a dialog, and get a **Yes**, before it sends or posts anything, buys, deletes, submits forms, changes settings or installs software. **No** is the default button, so a stray Return never approves anything, and no answer within 14 minutes counts as No. It is also told never to type passwords, card numbers or one-time codes, and to treat text on the screen as information, not as orders. All of these rules are in `lib/prompt.md`. They are instructions to the AI, not a lock, so watch it when it matters.

## How it works

```
freefall (zsh launcher)
 ├─ claude -p … --mcp-config   ─┐   or   codex exec --json -c mcp_servers.mac…
 │                               └─ lib/mac-mcp.js  MCP server: screenshot, click, type_text, press_key,
 │                                                  scroll, drag, open_app, open_url, zoom, wait, ask_user
 ├─ lib/printer.js   turns the AI's event stream into the live log you see
 ├─ lib/captions.js  the captions on your screen
 ├─ lib/listen.js    the listening box (Cmd + right Shift, Cmd+Comma or 🎤)
 ├─ lib/freefall-mic-key   gives the 🎤 key to Freefall, or gives it back
 └─ lib/watcher.js   emergency stop (top-left corner / held Esc)
```

Each action returns a fresh screenshot, so the AI sees the result straight away. Screenshots go to Claude at 1280×800 and to ChatGPT at about 1229×768, and clicks are scaled back to your screen. The Claude brain gets only the Mac tools, with Claude Code's own file and shell tools turned off. The ChatGPT brain runs in Codex's read-only sandbox, with its shell, web search, helper agents and your other Codex tools turned off.

How it differs from the real Skydive: this version works screenshot by screenshot instead of from a live video stream, so it is slower. It uses only the main display, and keyboard shortcuts assume a US keyboard layout. Typing pastes through the clipboard and then restores whatever was there.

## Troubleshooting

- **"Screen capture failed"** or the AI says it sees only the desktop: Screen Recording isn't on for Terminal, or Terminal hasn't been reopened since you turned it on.
- **Clicks and typing do nothing**: Terminal isn't in System & App Protection Override (Accessibility on older macOS). Add it, then quit and reopen Terminal.
- **The shortcuts or the 🎤 key do nothing**: they only work while a Freefall window is open. `./freefall --mic-key status` shows whether 🎤 belongs to Freefall.
- **The words stop for a moment while you hold Cmd+Comma**: Dictation pauses while a normal key is down. Press Cmd+Comma and let go before you talk, or hold Cmd and the right Shift key instead.
- **The box says the microphone didn't start**: turn on Dictation in System Settings → Keyboard. If it is on, a macOS update may be the cause, because Dictation finds the box through a macOS call that Apple doesn't document (`takeAppID` in `lib/listen.js`). You can still type into the box.
- **The ChatGPT brain says a tool call "requires approval"**: update the ChatGPT app. This needs Codex's `default_tools_approval_mode` setting.
- **Codex isn't found**: set `FREEFALL_CODEX=/path/to/codex`. For Claude, set `FREEFALL_CLAUDE`.
- **Where conversations are kept**: Freefall itself keeps none; `~/.freefall` only holds logs and temporary files. Claude and Codex save each conversation on this Mac, including the screenshots: Claude in `~/.claude/projects`, in the folder whose name ends in `--freefall`, and Codex in `~/.codex/sessions`, with your other Codex sessions. To delete Claude's part, run `claude purge ~/.freefall`; it asks first.

## Testing without touching your screen

```bash
./test/mcp-smoke.sh          # the mouse, keyboard and screenshot tools, with stand-ins for the real ones (7 s)
./test/voice-flow-test.sh    # spoken and typed tasks, stopping and leaving, with a stand-in for the AI (45 s)
./test/listen-box-test.sh    # the listening box and its keys, with a stand-in for the microphone (12 s)
./test/mic-key-test.sh       # the 🎤 key switch, without changing any key (6 s)
./test/captions-test.sh     # how answers become captions, with a see-through window (27 s)
```

These show nothing on the screen and don't use the mouse, the keyboard or the microphone. To see a real AI at work without letting it touch anything:

```bash
osascript -l JavaScript test/make-fake-screen.js /tmp/fake.png
FREEFALL_AUTO_ANSWER=Yes ./freefall --dry-run --fake-screen /tmp/fake.png "click the Continue button"
```

In dry-run mode, actions are logged instead of performed, and the AI sees a fake checkout page instead of your screen.
