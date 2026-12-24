# 7 quick tests with your real voice (about 5 minutes)

The most important ones come first. If you run out of time, stop after test 4.

## Before you start

- No automatic tests should be running meanwhile.
- Close every other Freefall window, and pause music and videos.
- Start the version that you want to test: in Terminal, go into its folder and type `./freefall`.
- Keep that window small and to one side. Then click into another app, such as Notes.
- The **orange dot** at the top right of the screen means that the microphone is on.

**If the orange dot ever stays on:** press **Esc**. Still there? Press the **Dictation key** (🎤). Still there? Close the Freefall window. Then stop testing, and note what you did and the time.

## 1. Let go very quickly

- **Do:** Press **Cmd + right Shift** and let go at once, without talking. Do it 5 times, and wait each time until the box is gone.
- **Should happen:** Nothing is sent. The box may say "Keep holding…" or "Switching the microphone off…". The orange dot may appear briefly, then goes away. Watch for another 20 seconds after the last try: it must not come back.
- **If not:** Follow the orange dot steps above. A message that the microphone *may* still be on is honest, but note it too.

## 2. Hold, talk, let go

- **Do:** Hold **Cmd + right Shift**. Wait for **Listening**, say "What is seven times eight?", and let go.
- **Should happen:** Your words appear as you speak. After you let go, the answer comes as a caption, and the orange dot goes away.
- **If not:** If the box says the microphone didn't start, turn on Dictation in System Settings → Keyboard and try once more. If the words are wrong or missing, note what you said and what it wrote.

## 3. Hands-free on and off

- **Do:** Press **Cmd+Comma** once. When the sign at the top says **Listening**, say "What is the capital of France?" and stay quiet for 2 seconds. After the answer, press **Cmd+Comma** again.
- **Should happen:** It answers without another key press. After the second press, the sign says the microphone is off, and the orange dot goes away.
- **If not:** The first time, getting ready takes a moment, and macOS may ask about the microphone: allow it. If it doesn't switch off, move the mouse quickly into the top-left corner.

## 4. Emergency stop with the mouse

- **Do:** Hold **Cmd + right Shift** and say "Open TextEdit and write a long story about a cat". When it starts to work, push the mouse quickly into the **top-left corner** of the screen.
- **Should happen:** It stops immediately and types nothing more.
- **If not:** Click the Freefall window and press **Ctrl+C**. Don't use Freefall until this is fixed.

## 5. Stop with your voice

- **Do:** Press **Cmd+Comma**, and say "Open TextEdit and write a long story about a dog". When it starts to work, say just **"stop"**.
- **Should happen:** The task stops at once. Hands-free mode stays on, and the sign says Listening again.
- **If not:** Use the top-left corner. Note whether the sign showed the word "stop".

Leave hands-free mode on for test 6.

## 6. A voice can't say yes

- **Do:** Say "Ask me in a dialog whether you may open Calculator". When the question appears, say **"yes"** and wait 5 seconds. Then click **No**.
- **Should happen:** Saying "yes" does nothing, and the question stays open. After you click No, Calculator doesn't open.
- **If not:** If your voice answered the question, press **Cmd+Comma** and don't use hands-free mode until this is fixed. If no question appeared, just note that.

Press **Cmd+Comma** to switch hands-free mode off, and check the orange dot once more.

## 7. The usage limit

- **Do:** In the Freefall window, type `/limit 1` and press Return. Then type `Open TextEdit, make a new document and write hello`.
- **Should happen:** After one step it says "Paused to save your AI usage".
- **Then:** Type `/limit 40 300`, and answer `yes`. This puts the normal limit back. Type `continue`, and it finishes the task.
- **If not:** Press **Ctrl+C** to stop the task. Type `/limit` to see which limit counts now; it should say 40 and 300 at the end.

## When you're done

Type `/quit` and check that the orange dot is gone. Then write down the numbers of the tests that didn't work, with what you saw. You can close the TextEdit documents without saving.
