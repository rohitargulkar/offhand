# What to try in the new version (about 17 minutes)

Right-click the round button, choose **Quit Offhand**, and start it again with `offhand`.

First the comparison, if you have 5 minutes: [the otter search on the old and the new version](hand-tests-words.md). Then these.

## 1. Pasting

1. Copy a sentence of your own somewhere (Cmd+C).
2. Type: `Open Notes, make a new note and write a shopping list with five things`
3. The list should be right, with nothing of your own sentence in it. Then press Cmd+V somewhere: your sentence should still be there.

## 2. The lock

1. Type `/lock` and the name of your trading app or its website, for example `/lock robinhood.com`.
2. Open it yourself, and type: `Click on the search field`. It should say that this is locked, and do nothing.
3. `/apps` shows what is locked.

## 3. Questions only when they matter

1. Open a test note in Notes and type: `Delete this note`. It should do it without a question.
2. Open another one and type: `Clean up my notes`. Before it deletes anything, it should ask. Type `no` and press Return.

## 4. Does the background work on this Mac?

Run this in Terminal. It opens a small window behind the others, and doesn't touch your mouse:

```bash
~/offhand-more/test/background-live-test.sh
```

If a line says FAIL, show it to Claude, and skip the rest.

## 5. The background with a real app

1. Type `/background on`. Open Notes, and then put another window in front of it.
2. Type: `In the background, make a new note in Notes and write hello`
3. Go on using your Mac meanwhile. Notes should stay behind, your mouse should stay yours, and the note should be there at the end.

## 6. Speed

After a few normal tasks, type `/speed`. "checking" and "doing" should be lower than before for clicks and typing.

## 7. Sonnet instead of Opus

1. Type `/model`. It should say **Sonnet 5.6** and **low**.
2. Do a few of your usual tasks, best on real websites: the pretend Mac on which Sonnet was tested is tidier than those.
3. If it gets stuck, it should say "🔁 Switching to Opus 5.6" by itself, and go on.
4. Is something worse than before? Type `/model opus` and give the same task again. Then tell Claude which task it was.

## 8. A message to the right person

Take somebody who doesn't mind a test message. Your own number works, too.

1. Open Messages, and click on the chat of **somebody else**.
2. Type: `Text NAME that this is a test`. It should open the right chat first, and only then send.
3. Click on the chat of somebody else again, and type: `Tell NAME it worked`. It should go to NAME, and not to the chat that is open.

## 9. Short jobs in one go

Such a job is one line with 📋 in the Offhand window, for example `📋 open Notes, press cmd+n, type "Milk"`.

1. `Make a new note that says milk, eggs and bread`. It should be a new note, with all three in it.
2. `Put lunch with Kim tomorrow at 1 in my calendar`. Check the day and the time. Then: `Delete that lunch`.
3. `Solve 4*8 in calculator`, twice in a row. The second time shouldn't take longer, although the old result is still there.
4. With two people who don't mind: `Text NAME and NAME that this is a test`. Each of them should get it once.

## 10. Quitting several apps at once

1. Open a few apps, and type a sentence into a new TextEdit window without saving it.
2. Type: `Quit everything that isn't Claude or Terminal`. The others should close in one go. TextEdit should stay open, and Offhand should ask or say why. Your sentence must still be there.
3. With hands-free on, talk to somebody in the room for a moment. Offhand should do nothing, open no question window, and say at most "That wasn't for me, I think."

## 11. After the review of 26 December

ChatGPT read the code and found 21 weak spots, see `docs/review-2026-12-26.md`. All of this was tried on a pretend Mac only. On a real one:

1. Type: `Remind me to send NAME the file tomorrow`. It should make a reminder, and send nothing.
2. Make three notes called test 1, test 2 and test 3. Type: `Delete the note test 2`. Only that one should go, without a question.
3. Type: `Search my messages for dentist`, while a chat is open. The word must end up in the search field, and not in the chat.
4. Copy a word yourself. Then let Offhand write a note. Afterwards, Cmd+V must still give your own word.
5. While a task runs, type another one into the round button, and stop at once by moving the mouse to the top-left corner. The other one must not start.
6. Hold your talk key, and choose "Stop Listening" from the round button's right-click menu. The orange dot must go off and stay off.
7. If any of your usual requests now gets a question that it didn't get before, tell Claude the exact words.

## 12. Music, short commands, menus and pages

1. Play a song in Spotify or Music. Say "Offhand, pause", then "play", then "next song". Do the same with a YouTube video, without "next song".
2. With nothing playing, say "pause". Nothing should start to play.
3. Say "scroll down" on a long page. It should begin clearly sooner than before. Then say "scroll down and", think for a second, and go on. It should wait for the rest.
4. In TextEdit, type: `Use the menus to make the text bigger`. It should happen in one step, without a menu opening.
5. Type: `Open wikipedia.org and tell me what the page says`. It must not read an empty page.

## 13. Listening, talking and "Tell me when ..."

1. Close the MacBook for 20 seconds and open it again. It should listen again by itself.
2. Watch something with people talking in it, while Offhand listens. It should start nothing.
3. Without headphones, say "Talk to me", then ask something, and say "stop" while it answers. It should be quiet at once, and never answer itself.
4. With two chats side by side, say "What does the left side say?", and then "Tell me when the chat on the left is finished".

## 14. Quicker reactions

1. Say "scroll down". It should begin about half a second after your last word.
2. Quit Notes. Then say "Open Notes and write hello in a new note". Notes should come up before Claude has thought it through.
3. Ask for something with several clicks, such as ticking four boxes in a list. They should come right after each other, with one look at the end.
4. Say "Open SITE, reject the cookies if it asks, and tell me what's on the page", with a site that may ask. It should work with the question and without it.
5. If a click ever lands in the wrong place, or it writes into the wrong window, tell Claude at once: that would be worth more than the time saved.

## If something is worse than before

This brings the old version back. Quit Offhand and start it again afterwards:

```bash
ln -sfn ~/offhand-faster/offhand ~/.local/bin/offhand
```
