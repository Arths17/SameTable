# Real-device tests (nothing here is verified yet)

Needs: the paid team active, Family Controls and Push capabilities, the Firebase steps in `docs/setup.md`, and **two real iPhones** (A locks B).
Do **test 1 first, before building anything else on top of it.** It decides whether instant locking works.

## 1. Instant lock while Offlimits is closed (the big unknown)
Setup: B said yes to A and picked 1 or 2 apps. B has allowed notifications. B swipes the app away (force-quit).
1. A locks B for 15 min.
2. Within about 10 seconds, on B: does a banner show "A locked you"?
3. Open one of the picked apps on B **without opening Offlimits**. Is the custom shield showing?
   - Yes: the Notification extension works. Instant locking works. Go to 1b.
   - No, but it shows after opening Offlimits: the extension can't change ManagedSettings. Instant locking while closed is **not** reliable.
4. Repeat with B's phone locked (screen off), then in Low Power Mode, then on cellular only.
5. Repeat 3 times each. Write down hits and misses. "Reliable" means every time, not most of the time.

If it is not reliable, tell me. The fallback is already designed: B taps the notification once to accept, the app applies the lock, and then only A can unblock. It is one flag to switch.

## 1b. Does the lock end by itself?
Put B in airplane mode and force-quit the app after the lock goes up. At the end time, is the shield gone (without opening the app)? 15 min is the shortest the schedule allows.

## 2. Everything else
| # | Test | Expect |
|---|---|---|
| 2.1 | B opens a locked app | Shield with A's name and message |
| 2.2 | A unlocks | Shield gone within seconds when B is online; when B's app is closed, on next open |
| 2.3 | B asks A to unlock for 15 min, A approves | Shield drops, comes back after 15 min |
| 2.4 | B asks to unlock for good, A approves | Lock ends |
| 2.5 | B taps emergency unblock twice, then a third time | Third refused; A got told twice |
| 2.6 | B turns "Let others lock me" off during a lock | Lock ends, A told |
| 2.7 | B takes permission back | Lock ends, A told |
| 2.8 | "Until I unlock it", wait 12 h or lower the cap in a test build | Lock ends at the cap |
| 2.9 | B turns off Screen Time access for Offlimits in Settings, then opens Offlimits | A is told (can't detect while closed) |
| 2.10 | B deletes the app during a lock | Write down what happens to the shield. Tell A in the UI if it drops |
| 2.11 | A locks B who already has a lock | Refused: "They're already locked." |
| 2.12 | A tries 45 minutes (edit the build) or locks without permission | Server refuses |
| 2.13 | Group: B says yes to C only. A tries to lock B via the group | Refused. C can |
| 2.14 | Change B's phone clock back 1 hour during a lock | Write down what happens (clock tampering) |
