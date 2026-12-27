# 5 quick tests of the faster Offhand (about 5 minutes)

Automatic tests can't check these, because they need your real microphone, your headphones and real apps.

**Before you start:** right-click the round button, choose **Quit Offhand**, then type `offhand` in Terminal.

**If something goes wrong at any time:** push the mouse into the top-left corner.

## 1. Headphones and music

1. Connect your Sony headphones and play some music.
2. Press **Cmd+Comma**. It should listen within about a second, and the music should sound exactly as before.
3. Say "Offhand, what is seven times eight?" It should answer. (While music plays, begin with "Offhand".)
4. If it says "Too quiet", type `/noise 3` and try again. Note the number that works.

## 2. AirPods

1. Connect your AirPods and press **Cmd+Comma**. It may take two or three seconds. Music sounds worse during this, because AirPods can't do both.
2. Walk away from the Mac and ask it something. It should hear you.

## 3. Hold to talk

1. Hold **Cmd + right Shift**, wait until the bubble says "Listening", say "What is the capital of Spain?", and let go.
2. Your words should appear beside the round button, and no dark box at the bottom of the screen. The orange dot goes away.
3. If your words don't arrive, start it with `OFFHAND_BOX=1 offhand`: that brings the dark box back. Tell Claude.

## 4. Faster answers

1. Press **Cmd+Comma** and say "Tell me about the history of parachutes in six sentences." The first sentence should appear about three seconds after your last word, while it still writes the rest.
2. Does it cut you off when you think for a moment? Then type `/pause 2`.

## 5. Faster actions

1. Type: `Open Notes, make a new note, and write a shopping list with five things`. Watch whether it clicks in the wrong place or goes on before a window is ready.
2. Type `/speed`. It shows how long each kind of action took.

## Going back to the version before this one

```bash
ln -sfn ~/offhand-before/offhand ~/.local/bin/offhand
```

Then quit Offhand and start it again.
