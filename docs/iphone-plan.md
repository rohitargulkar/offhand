# Plan: sending tasks to Freefall from the iPhone

**A plan only. Nothing here is built or tested.**

## What it should do

You press a button on the iPhone, say a task, and Freefall on your Mac does it. Only you can send tasks. The Mac must be awake, with you logged in.

## What iOS allows

- **An app or shortcut can't control the Mac by itself.** It can only deliver a message. Freefall on the Mac has to pick it up.
- **Apple's Shortcuts app is enough to begin with.** A shortcut can take your spoken words, save a file to iCloud Drive or run a command on the Mac, and can start from the Home Screen, Siri or the [Action button](https://support.apple.com/guide/shortcuts/apdfea15680b/ios) (iPhone 15 Pro or later).
- **The locked screen is uncertain.** Steps that open an app [ask you to unlock first](https://support.apple.com/guide/shortcuts/apd07c25bb38/ios). Whether speaking a task works while locked has to be tried out.
- **An app of our own costs money or effort.** With a free Apple account it [stops opening after 7 days](https://developer.apple.com/forums/thread/62300) and must be installed again. The paid membership avoids that.

## The options

| | Works away from home | What it needs | Main risk |
| --- | --- | --- | --- |
| **A. Shortcut + iCloud Drive** | Yes | Nothing new on the Mac except a folder | Delivery may take from seconds to minutes (not measured) |
| **B. Shortcut + SSH** (a direct, encrypted command) | Only at home, or with a VPN | "Remote Login" switched on, which [Apple says makes a Mac less secure](https://support.apple.com/guide/mac-help/mchlp1066/mac) | Opens a door into the Mac |
| **C. Texting yourself in Messages** | Yes | Freefall reading your messages | **Not advised:** others can text you too, and Freefall would see private chats |
| **D. An iPhone app of our own** | Yes, with a server | Paid membership, much more work | Most to build and look after |

**Recommendation: A.** It opens nothing on the Mac and works everywhere. Move to B or D only if A turns out too slow.

## How to make sure it's really you

1. **Your Apple account.** Only devices signed in to it can write to your iCloud Drive. The folder is never shared.
2. **A secret code.** Freefall makes it once and shows it on the Mac; you enter it in the shortcut. Each task carries a check value made from the code, the time and the words. If one letter is changed or the code is wrong, Freefall ignores the task and tells you.
3. **No second use.** Each task counts once, and only within 10 minutes.
4. **Risky steps still ask on the Mac.** A task from the iPhone can never approve one, or allow a long job. If nobody answers, Freefall doesn't do it.
5. **Off by default.** You switch it on for a window, and the Mac shows "From your iPhone: …" before it starts. "Stop" from the iPhone always counts.

If the iPhone is lost: switch it off on the Mac, or make a new code. The old one is then worthless.

## Steps, when you want it

1. Try by hand how long a small file takes from the iPhone to the Mac, at home and on mobile data. **If it's often over 30 seconds, stop and look at B.**
2. Freefall reads the folder and checks each task, with tests for wrong, old, changed and repeated ones.
3. The shortcut, with a one-page guide.
4. Short answers back to the iPhone, as a file or a notification.

## What you'd have to decide

- Is a delay of some seconds fine?
- Should answers come back to the iPhone, although they may contain private things?
- Which iPhone do you have (for the Action button)?
