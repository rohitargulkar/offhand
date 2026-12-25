# 7 quick tests of the new version (about 12 minutes)

Automatic tests can't check these: they need your voice, your microphone and real apps. Do them in this order, and stop at the first one that goes really wrong.

**Before you start:** close every open Offhand window with `/quit`. Open a new Terminal window, type `offhand` and press Return. Type `/model`: it should show **Opus 5.6** and **medium**. (If it says "There is no command /model", the old version is still running.)

**If something goes wrong at any time:** push the mouse into the top-left corner.

## 1. Noise filter (your voice)

1. Open System Settings → Sound → Input, so that you can see the bars.
2. Press **Cmd+Comma** and wait for "Listening". Say in your normal voice "What is seven times eight?" It should answer.
3. Say the same very quietly, or let somebody talk in the next room. The sign should say "Too quiet, so ignored (… of 15 bars, needs 5)", and nothing should be sent.
4. If your normal voice is ignored, type `/noise 3`. If the other room still gets through, type `/noise 7`. Note the number that works.
5. Say "stop" quietly while it works on something: it must still stop.

## 2. It asks before a risky click

1. Type: `Open Mail, write a new email to me with the subject test, and send it`
2. Before it presses Send, a question must appear. Click **No**.
3. Nothing may be sent. Check the Sent folder.

## 3. Buttons in your real apps

1. Type: `In Safari, open wikipedia.org and search for otters`
2. It should get there without clicking the wrong things. Too many questions for harmless clicks? Note which ones.

## 4. Memory after a restart

1. Type: `Never use Chrome.` It should say "Kept as a rule".
2. Type: `Make a note in Notes that says red apples`. Then `/quit`.
3. Start `offhand` again. It should say "Last time: …" and do nothing by itself.
4. Type: `now make it green apples`. It should change that same note.
5. Type: `what do you remember?` Your rule should be there. `forget that rule` removes it.

## 5. Effort by voice

1. Press **Cmd+Comma** and say "Effort high". The bubble should say "Effort: high", and no task starts.
2. Say "Effort automatic" to go back.

## 6. ChatGPT: Terra and Sol (uses a little of your ChatGPT limit)

1. Type `/gpt`, then: `search YouTube for lofi and play it`. It should say **Terra · medium**.
2. Type: `open ChatGPT and ask it to build a mini game`. It should say **Sol · medium**.
3. Type: `now make it bigger`. It should know that you mean the game.
4. Type `/claude` to go back.

## 7. Numbers in long answers

1. Type: `Tell me about the history of parachutes in ten sentences`
2. The parts should begin with (1/…), (2/…) and so on, with the same total from the first one.

## Going back to the old version

```bash
ln -sfn ~/freefall-button/freefall ~/.local/bin/freefall
```

Then close Offhand with `/quit` and type `freefall`: this is the last version with the old name, Freefall. To use the new one again, close Freefall with `/quit` and type `offhand`.
