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

## 1c. Breaks shorter than iOS's 15-minute minimum (check this early too)
iOS DeviceActivity schedules must be at least 15 minutes. For a 5 minute break (or a 1-minute custom one) the app asks iOS for a 15 minute window and uses `warningTime` so the "will end" callback fires when the short time is up (`ShieldController.schedule`, `OfflimitsMonitor`). That relies on `intervalWillEndWarning`, which I could not confirm.
Test: B asks for a 5 minute break, A approves, B force-quits Offlimits and uses a locked app. At 5:00 is the shield back? If not, when? (The 15 minute window's real end is the backstop.) Tell me the result and I'll adjust.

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
| 2.8 | "Until I unlock it", leave it overnight | Still on in the morning (there is no expiry); A can unlock |
| 2.9 | B turns off Screen Time access for Offlimits in Settings, then opens Offlimits | A is told (can't detect while closed) |
| 2.10 | B deletes the app during a lock | Write down what happens to the shield. Tell A in the UI if it drops |
| 2.11 | A locks B who already has a lock | Refused: "They're already locked." |
| 2.12 | A tries 45 minutes (edit the build) or locks without permission | Server refuses |
| 2.13 | Group: B says yes to C only. A tries to lock B via the group | Refused. C can |
| 2.14 | Change B's phone clock back 1 hour during a lock | Write down what happens (clock tampering) |

---

# Results: real iPhone + Simulator as the locker (Sat 5 Dec 2026)
iPhone = the person locked (Atharv), Simulator = Maya, live Firebase project, **no push relay**. Reported by the tester, cross-checked against Maya's History where possible.

| Test | Result |
|---|---|
| 1. Lock while Offlimits is open: lock screen appears, picked app shows the custom shield with Maya's name, time left and message | **Pass** |
| 2. A 15-minute lock ends by itself, Offlimits swiped away (18:57:58, no shield at 18:58) | **Pass**. Server history shows it ran out, no unlock/emergency |
| 2B. A 3-minute lock ends by itself, Offlimits swiped away; tester checked before the 15-minute window could have closed | **Pass** on the tester's report. The short-lock `warningTime` trick works. Exact lift time was not recorded |
| 3a. Maya unlocks while the app is open: shield lifts | **Pass** |
| 3b. Maya unlocks while the app is closed | **Inconclusive** (app was still open) |
| 4. A 5-minute break returns by itself | **Partial pass**: the lock came back with Offlimits in the background (not swiped away). Force-quit variant not tested |
| 5. Emergency unblock frees the phone, Maya told, counts 1 of 2 | **Pass** (note: this also ended the first 3-minute lock early, so the first run of test 2 was void) |
| 6. A lock sent while Offlimits is closed | **Pass (expected gap)**: not applied while closed; applied about 2 seconds after opening Offlimits, shield up |
| 7. Take permission back during a lock | **Pass**: freed instantly, Maya told, Maya can no longer lock |

## Not tested / still open
- **Instant locking with the app closed** needs the push relay (not deployed) and the Notification Service Extension. Unknown: whether that extension may change shields. Nothing here shows it works.
- The break returning with Offlimits **force-quit**.
- Unlock while closed (3b).
- Focus modes, Low Power Mode, airplane mode, no network.
- Lock/shield behaviour after the iPhone restarts.

## Found during the test
- The shield's OK button was unreadable and the icon dark on dark. Fixed in `ShieldConfigurationExtension` (commit "Shield: readable OK button…"); needs a fresh install on the phone to see.
- An early test mix-up: a lock on the phone was ended by the emergency button, not by the timer. Don't use the emergency button during timing tests.
