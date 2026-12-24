# Freefall as a small Mac window (draft)

**Status: a draft on its own branch. It has never been shown on a screen.** It compiles, and `test/window-test.sh` draws every state into image files and checks the buttons. `freefall --window` is meant to start it; try that only once the microphone fix is in. The Terminal version stays as it is.

## What it should feel like

A small panel in the top right corner, like a call window: always there, never in the way. You see at a glance what Freefall is doing, and the red Stop button is always in the same place.

| Part | Shows |
| --- | --- |
| Top | One word for what is happening: Ready, Listening, Thinking, Working, Question for you, Paused, Stopping. Each has its own symbol and color, and one line of help. |
| Middle | What Freefall says, the same words as the captions. |
| Text field | Type a task, or something new while it works. |
| Hands-free button | Whether hands-free listening is on (orange) or off. A click switches it. It doesn't claim that the microphone itself is off: only the orange dot that macOS shows is proof of that. |
| Stop button | Red while a task runs. It stops the task and hands-free listening, like the emergency stop. |
| Bottom | Usage: "Step 12 of 40" with a bar while it works, else how much of the window's limit is used. These numbers come from the version with usage limits, which isn't on this branch, so this row stays hidden here. |

## How it works

- Only what macOS already includes: one Swift file, compiled on first use like the listening part. That needs Apple's Command Line Tools, which hands-free mode already needs.
- The window has no power of its own. It reads the small files that Freefall writes anyway, and its buttons do exactly what the shortcuts do. If the window crashes, Freefall, the shortcuts and the emergency stop go on working.
- It never takes the keyboard from the app you're in, unless you click into its text field.
- The AI can't see the window in its pictures of the screen, so it won't click on it by mistake.

## Rules that stay

- Questions before risky steps keep their own dialog, with "No" as the default.
- More steps than the limit can only be allowed in Terminal, by typing `yes`. A button could be clicked by the AI.

## Not in this draft

- No app icon and no start without Terminal. A real app would need its own permissions for the screen, the mouse and the microphone, so that's a decision for you.
- No settings and no history of tasks.
- The AI is not yet kept from clicking on the spot where the window is. That should come before it is used for real.
