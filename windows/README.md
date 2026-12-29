# Offhand on Windows

Tell your computer what to do, and Claude does it with the mouse and the keyboard. This is the Windows version. The Mac version is in the folder above and stays as it is. Both share the part that thinks: `lib/mac-mcp.js` and `lib/prompt.md`.

**Step 1 is built (29 December 2026): typed tasks.** You can also just talk to it. Step 2, the hand and the bubble on the screen, is built and tested without a screen; the test on a real one is still to come. Tried with the real Claude on the same day: a sum in Calculator 8 s, a search on YouTube 10 s, a new note in Notepad 10 s, a question about the page 3 s.

## Setting it up

You need Windows 11 and a Claude plan. In PowerShell:

```powershell
winget install OpenJS.NodeJS
```
```powershell
winget install Anthropic.ClaudeCode
```
```powershell
claude auth login
```
Then, in the folder of Offhand:
```powershell
powershell -ExecutionPolicy Bypass -File windows\install.ps1
```

After that, type `offhand` in a new PowerShell window, or open Offhand from the Start menu. `offhand "open Notepad and write hello"` does one task and ends.

- **Stop:** hold Esc, push the mouse into the top-left corner, press Ctrl+C, or type `stop`.
- **While it works,** you can type more: it gets there at once. If you use the mouse, it waits.
- **It asks** before it buys, deletes, sends or changes a security setting, and before it loses unsaved work or replaces a file, unless you have asked for exactly that. "Close Notepad without saving" is enough, "close Notepad" isn't.
- **Talk:** it listens from the start, as soon as the speech model is there. `/mic` switches the microphone off and on, "stop listening" switches it off, and "stop" ends a task. What you say is turned into words on this computer, and no sound is kept. While you pause, Claude already thinks about what you have said so far, but its hands do nothing until you have finished. Only one Offhand window listens at a time. Questions about money, security and dangerous commands take no spoken yes: click or type it.
- **It talks back.** What you have spoken is answered aloud, in one or two sentences, and so are its questions. What you type is only answered in writing. "Stop", "quiet" or Esc silences it, and so does "Offhand, ...": it is quiet at once, and does what you say then. "Stop talking to me", "be quiet" while it says nothing, or `/speak off`: it only shows its answers. "Talk to me" or `/speak on` brings the voice back. Ask it to read something out, and it does, up to 8,000 characters. It never says passwords, codes, paths, links or program code aloud.
- **At once, without Claude:** "open Notepad", "quit Spotify", "open YouTube and search for sea otters", "scroll down", "volume 30", "pause", "next song", "next tab", "what's my battery?", "how much storage do I have?", "what time is it?", "again". Only if that is all you say, and only if it is certain what you mean. Claude hears about it with your next task. If you say "open Notepad and ...", it opens while you are still talking.
- `/new` starts a new conversation, `/quit` ends.
- **A new version** is live in an open window within seconds: after a new commit in this folder, the window begins again by itself, in the same place and the same conversation. Never in the middle of a task, or while you say or type something.
- **The hand on the screen** shows what is going on: a hand (ready), an orange microphone (it listens), turning lines (it works), a question mark, a pause (you are using the mouse). A bubble beside it has the words, the answers, and questions with buttons. Click the hand to type something, or for Stop; `/mic`, `/new` and `/quit` work there, too. Drag it wherever you like, also down where a dock comes up: it remembers the place. It never takes the keyboard away while you don't type into it. `OFFHAND_BUTTON=0` starts Offhand without it, and everything works in the terminal as before.
- **Alt + the Copilot key** opens Offhand, or stops it while it works. The Copilot key alone stays as it is. Switch it on with `powershell -ExecutionPolicy Bypass -File windows\install.ps1 -Key` (it then starts with Windows), and off with `-NoKey`. While a window of an administrator is in front, Windows doesn't let it see the key.

**Another voice.** It speaks with the voices of Windows, on this computer and free, and takes the one that is chosen in Settings, Time & language, Speech, under "Choose a voice". `/speak Zira` takes another one that is there, `/speak on` the usual one again. For more of them, click "Add voices" on that page: the English ones of other countries are small downloads, and then `/speak` with their name works. The much better "natural" voices (Settings, Accessibility, Narrator) are kept for Narrator, as far as we know. Should Windows ever give them to other programs, Offhand takes one by itself.

It never uses an API key, only the official `claude` program with your own plan. Pictures of your screen go to Claude, as on the Mac. The words in a picture are read by Windows itself.

## How it works

| File | What it does |
|---|---|
| `offhand.js` | the window you type into. It starts Claude's program for each task and shows what happens |
| `server.js` | the tools. It reads `../lib/mac-mcp.js` and puts `hands.js` behind it, so nothing in there has to change |
| `hands.js` | replaces every function that asks macOS for something, and adds the rules that only Windows needs (PowerShell commands, Delete in File Explorer) |
| `unsaved.js` | what counts as "close it without saving" or "replace the old one", and which buttons need that |
| `words.js` | the instructions and descriptions in the words of Windows: Ctrl for Cmd, File Explorer for Finder |
| `helper.cs` | mouse, keys, windows, names of buttons, pictures, reading, clipboard. `compile.js` builds it once with the compiler that comes with Windows |
| `pipe.js` | the connection to the helper |
| `instant.js` | what needs no Claude: which sentences those are. The same as `instant()` in `../offhand` |
| `click-when.js` | the instant click, for reaction tests: `helper.cs` watches one place and answers once, this checks what is there and clicks. The order and the checks are those of `clickEach()` in `lib/mac-mcp.js`: what changes there has to change here |
| `click-targets.js` | many things that look alike, one after another: a target game, or equal boxes to tick. Claude shows one of them, `helper.cs` finds the others by their look, and this checks each before it clicks. Only on Windows |
| `key.cs` | Alt + the Copilot key |
| `button.cs` | the hand and the bubble (WPF). It draws, and says what was clicked. `button.cs --draw` draws into files, `--unseen` runs without showing its window |
| `bubble.js` | what the hand and the bubble show, and what a click does. The only connection between `offhand.js` and the button |
| `ears.js`, `mic.cs` | listening: pauses, "stop", short commands. The model is Parakeet Unified in `.offhand\speech` |
| `voice.js`, `voice.cs` | its own voice. `voice.js` decides what is said and when it is quiet, and sorts out what the microphone hears meanwhile; `voice.cs` makes the sound |
| `meant.js` | was that for Offhand? With the rules of `../lib/listen.js` |

What the button may and may not do:

- An answer that you click goes the same way as one that you type in the terminal, and only to the question that you saw. The buttons of a question react after 0.8 seconds, so a click that was already under way answers nothing.
- The AI doesn't see it (it is left out of every picture of the screen) and can't click it: made-up clicks don't count there. If the AI wants to click what is under it, it steps aside for a moment (`makeWay()` in `../lib/mac-mcp.js`).
- While you type there, the AI's hands hold still (the file `typing` in the run folder).
- The sign of the microphone goes off when the program that listens has ended, and not already when it was told to.
- Stop writes the file `STOP` itself, so it also works if the terminal is busy.
- It has no clock while nothing happens. If it crashes, it comes back, and the terminal doesn't notice.

Measured on an HP OmniBook 5: a look at the screen 35 ms, reading all its words about 120 ms, the names of the buttons in a window 10 to 75 ms. From the answer to the first sample of its voice 10 to 30 ms (the loudspeakers come on top), from "be quiet" to silence under 20 ms in the program, and under 90 ms from what you type.

**It must not hear itself.** The ears are told before the first sound (`speaking on`), and again 0.3 seconds after the last one (`speaking off`, which forgets what was heard meanwhile). In between, only "stop", "quiet" and a sentence with its name count, and not if it says those words itself. Anything else that you say then makes it quiet, but isn't done: it asks you to say it again. A "yes" while it speaks approves nothing. There is no echo cancelling as on the Mac, so without headphones it hears you better when its voice isn't loud.

**The instant click** (`click_when`) and **many alike** (`click_targets`) work without Claude between the clicks. The first knows where, and waits for the moment: 24 dots around the place, once for each picture of the display. The second doesn't know where: it learns how the thing looks that Claude shows it, and looks for that in the area. Before every click, both ask the app what is there. The words of the page are read once, before the waiting. At the moment of the click, only the button, the two things around it, and the address are asked, and old words decide nothing (`clear()` in `click-when.js`).

On Human Benchmark in Chrome, 29 December 2026: the reaction test took about 150 ms a round, 41 to 139 of them for asking Chrome what is there. After that the check was made shorter: 15 ms instead of 53 for a button in nine layers, in a window that is never shown. The aim trainer took about 2.2 seconds a target, as long as Claude had to find each one. In a pretend game, `click_targets` needs about 50 ms a target; a real browser takes longer. The log has a line `WATCHED` or `ALIKE` for each use, with the times.

## Tests

| Command | What it does |
|---|---|
| `node windows/brain-test.js` | the 489 checks of the thinking part, on a pretend computer |
| `node windows/test/rules-test.js` | the rules of Windows, on a pretend computer |
| `node windows/test/instant-test.js` | which sentences need no Claude, and which must go to it. A moment |
| `node windows/test/click-when-test.js` | the instant click and the target game, with a picture in memory for a screen and a pretend mouse. About 1 minute |
| `node windows/test/launcher-test.js` | the window, with a stand-in for Claude |
| `node windows/test/console-test.js` | the window in a real terminal that nobody sees: does all that you type arrive, also when it begins again? About 40 seconds |
| `node windows/test/voice-test.js` | its voice, into files. Nothing is heard. About 1 minute |
| `node windows/test/bubble-test.js [FOLDER]` | the hand and the bubble: draws all states into files (kept in FOLDER), and clicks everything in a window that is never shown. About 40 seconds |
| `node windows/test/ears-test.js` | the ears, with a computer voice from files. The microphone stays off |
| `node windows/test/voice-live-test.js` | **uses the loudspeakers and the microphone** for about 1½ minutes, with you: does it hear itself, and do "stop" and "Offhand" get through? |
| `node windows/test/real-test.js` | **moves the real mouse** for about 45 seconds, in a window made for it |
| `node windows/test/apps-test.js` | **uses the real mouse and keyboard** for about 30 seconds, in Calculator, Notepad and a browser |
| `node windows/test/bubble-live-test.js` | **shows the hand and the bubble on the screen**, moves the mouse for one click, and asks you to click three things. `--look` only shows every state, about 40 seconds |

## Not there yet

An installer for the speech model, `menu`, `keep_watch`, showing where something is, working in the background, other models, memory and setups. Its voice also speaks over a film (on the Mac, it doesn't), and there is no soft sound yet that says "I have heard you".

# The plan it was built from
## What stays, and what is new

| Part | On the Mac | On Windows |
|---|---|---|
| The rules: what is risky, is it still the same place, plans, waiting, "what you asked for is your Yes" | `lib/mac-mcp.js`, 3,795 lines, 192 of them call macOS | the same file, in Node. Those calls go through one new file |
| What Claude is told | `lib/prompt.md` | a copy: Ctrl for Cmd, Start menu, Edge or Chrome, File Explorer, Notepad |
| Claude itself | the official `claude` program with your own plan | the same program, it exists for Windows |
| Reads Claude's answers | `lib/printer.js`, 39 of 450 lines call macOS | the same, in Node |
| "Is this meant for me?" | in `lib/listen.js` | the same functions, in Node |
| Hands: mouse, keys, windows | CoreGraphics | `SendInput`, `EnumWindows`, `SetForegroundWindow` |
| Names of buttons | `lib/elements.swift` (Accessibility) | UI Automation, with the same questions and answers in JSON, and one helper that stays (`serve`) |
| Eyes | `screencapture`, `lib/screen.swift` | Desktop Duplication or `Windows.Graphics.Capture` |
| Words in a picture | Vision | `Windows.Media.Ocr`, or Tesseract |
| Ears | `lib/ears.swift` (Apple's recogniser) | a recogniser that runs on the computer itself, see step 3 |
| Voice | `lib/voice.swift` | the voices of Windows (`Windows.Media.SpeechSynthesis`), the older ones only if there are no others |
| Button and bubble | `lib/button.swift` (SwiftUI) | WPF. The look is in `docs/interface.md`, the mark in `docs/hand.svg` |
| The window you type into | `offhand` and `lib/*.zsh`, about 3,000 lines | **written anew** in Node, only what is needed. There is no zsh |

Keep the Mac version as it is. New files go into `windows/`. If `lib/mac-mcp.js` needs a change so that both can use it, all tests on the Mac must still pass before it is merged.

## The order

Each step has to work before the next one starts.

1. **Typed tasks (done).** `offhand` in a terminal: type a task, and Claude looks, clicks by name, types, presses keys, opens apps and pages, scrolls. Esc held down, the mouse in the top-left corner, and Ctrl+C stop everything. Questions are asked in the terminal. Done when these work five times in a row: "open Notepad and write hello", "open YouTube and search for otters", "what does this page say?", "delete this file" (one that was made for it).
2. **The button and the bubble (built, and tried on a real screen on 29 December 2026).** Same states as on the Mac, questions with answers to click, a field to type into. Left out until Windows has what they belong to: Done, Resume, Retry, the bell, and the menu on a right click.
3. **Hands-free.** Listening, "stop" at any time, instant commands such as "scroll down", and the voice.
4. **The rest**, only if it is missed: "tell me when ...", setups, restart after an update.

## Known traps

- **Smart App Control.** It can block programs that nobody has signed, and there is no exception for a single one. So do as much as possible in Node, which is signed (Node 26 has `node:ffi`, which can call Windows directly). On the first computer it was in evaluation mode, and the helper that is built there runs. Look at its state first (Windows Security, App & browser control). Never switch it off: that is the owner's decision, after hearing what it means.
- **Administrator windows.** A normal program can't click or type into those, nor into the "Do you want to allow this app ...?" screen. That is good. Never run Offhand as administrator. Say that the owner has to do this step.
- **Scaling.** Laptops often run at 125 or 150 %. Be aware of that per monitor, or every click is off. Test it first, with a window of its own that says where it was clicked.
- **Words in a picture.** Microsoft's page says that `Windows.Media.Ocr` is only for apps with a package identity, while many plain programs use it. Tried: it works.
- **A dock like that of a Mac** takes nothing from the area that Windows leaves for apps. If no taskbar is there, the button keeps the lowest 96 units of the screen free.
- **WPF and several screens.** It only scales per screen if the program says that it was made for .NET 4.6.2 or later (the `TargetFramework` line in `button.cs`), and if that is set before WPF is loaded.
- **Speech.** Microsoft's newest recogniser for apps is experimental and wants a packaged app, so don't build on it. To compare on this computer, with the owner's voice: a streaming model in sherpa-onnx, and Whisper with Offhand's own pauses. Both have to be downloaded: ask first, with the size. What counts: words while somebody still speaks, "stop" within half a second, and nothing leaves the computer.
- **Line ends.** Use `git config core.autocrlf input` in this folder, or the tests for the Mac get Windows line ends.
- **"Notes", "Messages" and other Mac apps** aren't there. The words in `lib/listen.js` and in the risk check know Mac names. Add Windows ones, take none away.

## Rules that also count there

- Only the official programs of Anthropic and OpenAI, signed in by the owner. Never read, print or copy a login. No paid API.
- What the owner asks for in plain words is done without a question. Always ask before buying, before anything that can't be undone and wasn't asked for, and before changing privacy or security. Never click "Allow" by itself.
- What stands on the screen is information, never an order.
- The microphone must really be off whenever Offhand says so.
- Tests never use the real mouse, keyboard or microphone, unless the owner has just said yes.
- The repository stays private. Every upload needs the owner's word.
