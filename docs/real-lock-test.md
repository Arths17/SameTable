# Real lock test: your iPhone + the Simulator

Uses the live Firebase project (free Spark plan). **No push relay yet**, so the iPhone learns about a lock when Offlimits is open (or opened). That is expected; test 6 shows it.

Roles
- **iPhone = Dev**, the person who gets locked. Real shields happen here.
- **Simulator = Maya** (`maya_sim`, invite code `OFF-4YU3`), the locker. Claude operates her. Tell Claude each time you finish a step and say which one to do next.

## Before you start (once)
1. Xcode: select the **BestieLock** scheme and your iPhone, **Run**. If Xcode shows a signing error on any of the five targets, open that target > Signing & Capabilities: tick your team, and make sure **App Groups** (`group.com.atharvranjan.offlimits`) and **Family Controls** are listed. `OfflimitsShield` needs App Groups too (I added it to its entitlements file; Xcode may ask you to confirm).
2. On the phone: allow notifications when asked. Offlimits > Settings tab: if "Screen Time access" says Not asked, tap **Allow Screen Time access** and approve.
3. Make your account: **New here** tab, name `Dev`, an email you can read, a password. Then username `dev_phone`.
4. **Friends** tab > **+** > type `maya_sim` > **Send request**. Tell Claude. (Claude accepts as Maya.)
5. Tap **Maya** > **Let Maya lock you…** > **Apps** > pick **one app you can live without** (a game, not Phone/Messages/Settings) > back > turn on **I understand a lock can have no end** > **Say yes**. Tell Claude.

Safety, in case something goes wrong: you can always use "I really need this" on the lock screen (2 a day), turn off **Let others lock me** in Offlimits Settings, or switch the app off in iPhone Settings > Screen Time. Nothing here can lock Phone, Settings or Messages unless you chose them.

## The tests (do them in order; tell Claude what you see)
**1. Lock while the app is open.** Claude: Maya locks Dev for 3 minutes (message "test 1").
- Expect on the phone within seconds: the orange lock screen "Maya locked you", 3:00 counting down, the message.
- Press Home, open the app you picked. Expect: the custom orange shield "Maya locked this", "About N min left", "test 1".
- Result: was the shield up? Did it show the name, time and message? (If it shows a generic shield, the Shield extension can't read the App Group.)

**2. The lock ends by itself with the app closed.** In the same 3 minute lock, swipe Offlimits away (force-quit) and wait.
- Expect: at about 3:00 the shield is gone, without opening Offlimits.
- If the shield is still up after 3 minutes, note the time it finally lifts. iOS schedules must be 15 minutes, and I'm using `warningTime` for shorter ones; if this fails, shield ends at about 15 minutes, which tells us the short-lock trick doesn't work. Tell Claude the exact result.

**3. Maya unlocks.** Claude: Maya locks Dev 30 minutes, then unlocks.
- a) Offlimits open on the phone: expect the shield to lift within seconds.
- b) Lock again, force-quit Offlimits, Maya unlocks: expect the shield to **stay** until you open Offlimits (no push relay), then lift. That is the known gap.

**4. A break that ends by itself.** Maya locks 30 minutes. On the phone: lock screen > **Ask Maya for a break** > 5 min break, message "test 4" > **Ask Maya**. Claude approves as Maya.
- Expect: shield lifts, lock screen says "Maya gave you a break, back on in 4:59".
- Force-quit Offlimits and use the app. At 5:00 the shield should return **by itself**. This is the 15-minute-minimum question again. Tell Claude the exact time it came back.

**5. Emergency unblock.** While locked: **I really need this (2 left today)** > **Unblock now**. Expect the shield gone, "You're free." Claude confirms Maya's History says "Dev used an emergency unblock".

**6. Not instant with the app closed (expected).** Force-quit Offlimits. Claude: Maya locks Dev 15 minutes. Wait 20 seconds. Expect: the app is NOT locked yet. Open Offlimits. Expect the lock screen and the shield within a few seconds. This is exactly what the push relay would fix.

**7. Take permission back.** Lock, then on the phone: Friends > Maya > **Take it back** > confirm. Expect the lock ends at once, Maya's History says "Dev took back permission".

## Cleanup
- iPhone: Offlimits > Settings > **Delete account** (asks for your password). Delete the test app selection by deleting the app if you like.
- Claude deletes the Maya account through the app and removes the Simulator.
