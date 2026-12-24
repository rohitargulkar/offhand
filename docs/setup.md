# Set up Freefall on your Mac (draft)

**Status: a draft.** The steps were only tried in a temporary folder on one Mac, never on a second one. Don't hand Freefall out before the microphone fix is in: today, Dictation can come on a moment after the listening box has closed.

Freefall lets an AI see your screen and use your mouse and keyboard. You use **your own** Claude or ChatGPT account, and it counts against your plan. Nobody else's account, key or data is part of this folder.

## What you need

- A Mac with macOS 26 or later. It was only tried on macOS 27.
- One of these, signed in with your own account: [Claude Code](https://claude.com/claude-code), or the ChatGPT app for the Mac.
- Only for hands-free mode: Apple's Command Line Tools (`xcode-select --install`).

If your account comes from a school or an employer, their rules apply, and they can see your usage.

## Install

1. Put the Freefall folder where it can stay, for example in your home folder. If you move it later, run `./setup` again.
2. Open **Terminal**, type `cd ` with a space, drag the folder into the window, and press Return.
3. See what would happen, without changing anything:
   ```bash
   ./setup --dry-run
   ```
4. Then do it:
   ```bash
   ./setup
   ```
   This adds one link, `~/.local/bin/freefall`, so that you can type `freefall` anywhere. It installs nothing, asks for nothing, and never replaces something it didn't make.
5. Sign in, if you haven't yet: `claude auth login`. Type your password only in the browser page that opens.
6. Allow the permissions below, then check everything:
   ```bash
   freefall --doctor
   ```

## Permissions, and why

You give these to **Terminal**, because Freefall runs in it. So **everything else you run in Terminal gets them, too.** If that bothers you, use a separate terminal app only for Freefall. They are all in System Settings → Privacy & Security.

| Permission | What it's for | Without it |
| --- | --- | --- |
| **Screen & System Audio Recording** | The AI gets pictures of your main screen, only while a task runs. They go to Claude or ChatGPT. | It can't see anything. |
| **System & App Protection Override** (on older macOS: **Accessibility**) | Clicking and typing for you | It can only look. |
| **Microphone** (macOS asks the first time) | Hands-free mode. Your speech becomes text on this Mac. | Type, or hold the keys to talk. |
| **Input Monitoring** (optional) | Holding Esc as an emergency stop | The other ways to stop still work. |

Holding the keys to talk uses macOS Dictation: turn that on in System Settings → Keyboard. After changing a permission, quit Terminal with Cmd+Q and open it again.

## Before your first task

- **Stop at any time:** push the mouse into the **top-left corner** of the screen, or press Ctrl+C in Terminal.
- Try it without risk first. In this mode the AI sees a pretend checkout page and can't touch anything:
  ```bash
  osascript -l JavaScript test/make-fake-screen.js /tmp/fake.png
  freefall --no-voice --dry-run --fake-screen /tmp/fake.png "click the Continue button"
  ```
- It asks before it sends, buys or deletes something. That is an instruction to the AI, not a lock, so stay nearby, and close what it mustn't see: passwords, bank pages, private chats.
- The orange dot at the top of the screen shows when a microphone is on.

## Remove it

```bash
./setup --uninstall --dry-run
```
```bash
./setup --uninstall
```

This switches off the Cmd+Comma login item and the 🎤 key if you had turned them on, and removes the link. With `--data` it also moves Freefall's logs to the Trash. Then turn off Terminal's permissions yourself, and delete the folder.

## For whoever hands it out

Don't send your own folder: its `.git` part holds names and email addresses. Make a clean copy, and look through it before you send it:

```bash
git archive --format=zip --prefix=freefall/ -o ~/Desktop/freefall.zip HEAD
```
