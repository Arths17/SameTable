# What is weaker or missing without Cloud Functions

Everything runs on Firebase Spark ($0, no card). With no server code, the app writes to Firestore directly and `firestore.rules` is the only thing standing between users and each other's data. The rules are tested (68 emulator tests). This is what that costs.

## Still enforced by the rules (tested)
- Nobody reads another person's private data (account, invite code, emergency counter, blocks, requests, activity).
- A lock needs: accepted friendship (or same group), the target's one-time yes (`permissions` / `groupPermissions`), the target's "let others lock me" switch on, and no other live lock on them.
- Length: a timed lock is 1 minute to a year; "until I unlock it" has no end. Break asks are 1 minute to a day.
- Start times are the server's, so a phone clock can't stretch or shorten a lock.
- Only the locker can unlock; only the locked person can ask; only the locker can answer. A break pauses for exactly the asked length.
- Emergency unblock: 2 a day, must tell the locker, and the counter can't be skipped or lowered.
- Turning blocking off and taking permission back always work and always tell the locker.
- Usernames and invite codes are unique; no one can claim for someone else.

## Weaker
1. **The 2 emergency unblocks a day are a promise, not a lock.** Rules count them, but a person can also turn blocking off (unlimited, by design) or revoke Screen Time. Nothing on a server can stop that: the shield lives on their phone.
2. **Day boundary is UTC midnight**, not the person's own midnight (rules can't know a time zone).
3. **No rate limiting.** Anyone can send many friend requests, group invites or reports, or lock someone again right after a lock ends. The locked person can always turn blocking off or take permission back. Cloud Functions would allow cooldowns.
4. **Group invites can reach people who aren't friends** if the sender knows their id. Joining gives nobody any power; the invitee can decline.
5. **Mute is only on your own phone.** It hides nothing from the server and doesn't stop locks (taking permission back does).
6. **Friends can read each other's push token** (needed so the relay can find a phone). A token alone can't send anything.
7. **Deleting an account is done by the app.** If the phone loses connection halfway, some leftovers can remain (the app finishes the account again on next sign-in, so it never leaves a half-account, but a half-*deleted* one can remain until the next try). A server would do it in one step.
8. **Account deletion doesn't revoke an Apple sign-in token**: not needed now, since only email and password exist.
9. **Push needs a separate free relay** (Cloudflare Worker). Without it, notifications don't exist at all: locks arrive when the app is opened.
10. **Search enumeration:** anyone signed in can test whether a username exists (one lookup at a time; listing is blocked).

## Stops working
- Server-side cleanup of expired locks. Expired locks stay in the database as "active" until replaced; apps treat them as over by the clock.
- Anything that needs scheduled jobs.
