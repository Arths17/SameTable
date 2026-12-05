# Instant locking while the other phone's app is closed

Goal: you lock a friend, their phone locks right away, even if Offlimits is closed. Cost: $0, no card, no Cloud Functions, no Firebase Blaze.

**Status: designed and built, not deployed, and NOT proven on a real iPhone.** Two things decide whether this works and neither can be tested without two real phones:
1. whether iOS lets a Notification Service Extension change Screen Time shields (nobody has documented a yes or no), and
2. whether the notification reaches a phone whose app was force-quit, on cellular, in Focus, and so on.

Run `docs/real-device-tests.md` test 1 before relying on any of this. If it fails, `SharedConfig.tapToAccept = true` is the fallback (one tap to accept, then only the locker can unlock).

## What each part has to do

A push from your phone can't be sent from your phone: sending needs a secret credential, and secrets must never be inside the app. So something outside the app has to hold that credential and send the push. Firebase's own tool for this is Cloud Functions, which needs the Blaze plan (a card). So we need a free place to run a few lines of code.

## Options compared

| Option | Card? | Where the secret lives | Verdict |
|---|---|---|---|
| **A. Cloudflare Worker, then FCM** | Cloudflare's Free plan: 100,000 requests/day, 10 ms CPU per request ([limits](https://developers.cloudflare.com/workers/platform/limits/)). Sign-up page not checked for a card; Cloudflare's docs list the free plan as the entry plan. | A Google service account key with only the FCM role, stored as a Worker secret (`wrangler secret put`) ([secrets](https://developers.cloudflare.com/workers/configuration/secrets)). The APNs key goes to Firebase (one console upload), never to Cloudflare. | **Recommended** |
| B. Cloudflare Worker, straight to APNs | Same | The APNs `.p8` key in a Worker secret | Rejected. Apple's push API needs HTTP/2 ([Apple](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns)) and I could not confirm Workers can speak it directly to Apple (a third-party package for it exists but I haven't verified it). Also puts the more sensitive key (can push to every user of the app) outside Firebase. |
| C. Third-party push service (OneSignal etc.) | Free tiers exist | Their dashboard holds your APNs key | Rejected. Another company holds every device token and sees who locks whom. |
| D. Firestore listener only | None | None | Free and already built, but iOS suspends the app in the background, so the lock only arrives when the app is opened. This is the fallback. |
| E. Silent (background) push | n/a | n/a | Rejected. Apple throttles it and it isn't delivered if the app was force-quit ([forum](https://developer.apple.com/forums/thread/803102)). |

**Why A:** nothing in the app is secret, the Worker holds one narrow credential, Google already delivers to APNs for free, and the Worker can prove the caller really sent a lock without trusting the app (see "Only an accepted friend with consent can trigger a lock" below).

## What iOS allows (and what is not known)

Confirmed by Apple's docs ([Modifying content in newly delivered notifications](https://developer.apple.com/documentation/usernotifications/modifying-content-in-newly-delivered-notifications)):
- A Notification Service Extension runs only for an **alert** push that has `mutable-content: 1`. It does not run for silent pushes.
- It gets about **30 seconds** to finish.
- Needs: the app's notifications not switched off by the user.

Not confirmed (forum reports conflict, no Apple statement):
- **Force-quit app:** one forum reply says the extension still runs, another says it doesn't. Test it.
- **Focus modes:** I found nothing. A Focus may hide the banner; whether the extension still runs is unknown. Test it.
- **No internet / airplane mode:** nothing can arrive. The lock then shows up when the phone is back online and the app is opened (or the next push arrives). Nothing here can change that.
- **Low Power Mode:** not documented as blocking alert pushes, but test it.
- **Can an extension change `ManagedSettingsStore`?** Unknown. This is the make-or-break question. If it can't, the push still shows "Maya locked you", and the shield goes up when the person taps the notification (the app opens and applies it).

## The design that was built

```
Maya's phone                       Cloudflare Worker                 Google             Dev's phone
-----------                        -----------------                 ------             -----------
1. writes the lock to Firestore
   (rules check consent etc.)
2. POST /notify  + her Firebase ID token
                                   3. checks the token is really Maya's
                                   4. reads the lock from Firestore AS MAYA (rules apply)
                                      and Dev's push token (readable by his friends)
                                   5. sends an FCM message  ------>  6. FCM -> APNs  ------>  7. extension
                                                                                              puts the shield up
```

### Only an accepted friend with consent can trigger a lock
The Worker never decides who may lock whom. It re-reads the lock document **using Maya's own login token**, so Firestore's security rules answer. That document only exists if the rules allowed it: friends, Dev said yes, 15/30/60... any length, Dev's switch on, one lock at a time. The Worker additionally checks:
- the token is a valid Firebase ID token for this project (signature, issuer, audience, expiry),
- the lock's sender is the token's user,
- the lock is active and was created in the last 2 minutes (no replaying old locks),
- the recipient is the lock's `toId`, never a value from the request.
So a forged call, an old lock, a lock that was refused, or a call for someone else's lock all get nothing sent.

What the Worker can still be abused for: a real sender calling it repeatedly for a real lock sends repeat notifications about that same lock. It rate-limits to one push per lock per kind (in memory, best effort).

### Message kinds
`block` (lock), `unblock` (locker unlocked), `ask` (a break/unlock request, to the locker), `answer` (approved or declined, to the locked person; an approved break also carries `pausedUntil` so the phone can drop the shield and bring it back), `activity` (emergency unblock, blocking turned off, permission taken back, to the locker).

## What it costs
$0 on Cloudflare Free and Firebase Spark, within limits: Workers 100,000 requests a day; Firestore Spark quotas (50,000 reads a day) ... each push uses 3 reads. FCM is free.

## What you have to set up (in this order). I will not do any of this without asking.
Nothing here needs a card. Never paste a key into chat or put it in Git.

1. **Apple (needs your paid account, which you have):** developer.apple.com > Certificates, IDs & Identifiers > Keys > + > tick *Apple Push Notifications service (APNs)* > Continue > Register > **Download** the `.p8` once. Note the **Key ID** (10 characters) and your **Team ID** (HA7CF43GX7).
2. **Firebase console > Project settings > Cloud Messaging > Apple app configuration** (the *Offlimits* iOS app, com.atharvranjan.offlimits): upload the `.p8`, enter Key ID and Team ID. This is the only place the APNs key goes.
3. **Xcode:** Signing & Capabilities for the Offlimits target: add **Push Notifications** and Background Modes > Remote notifications. Create the Notification Service Extension target `OfflimitsNotification` (see `docs/setup.md` part 1, step 8).
4. **A narrow Google service account (Google Cloud console, project offlimits-ed459):** IAM & Admin > Service Accounts > Create service account `offlimits-relay`. Grant it only the role **Firebase Cloud Messaging API Admin**. Then Keys > Add key > Create new key > JSON. This downloads a file. Keep it out of the project folder.
5. **Cloudflare:** create a free account at dash.cloudflare.com. In a terminal in the `relay/` folder: `npm install`, `npx wrangler login`, then `npx wrangler secret put FCM_SERVICE_ACCOUNT` and paste the contents of the JSON file **into that prompt** (it goes straight to Cloudflare). Then delete the JSON file from your Mac. Ask me and I'll run `npx wrangler deploy` when you say so.
6. Tell me the Worker's URL. I put it in `AppConfig.pushRelayURL` and the app starts calling it.
7. Run `docs/real-device-tests.md` test 1 on two iPhones.

If Cloudflare asks for a card at sign-up, stop and tell me: then option D (no push) stays, and the app works but locks only arrive when the app is opened.

## Local tests that exist
`relay/test/*.test.mjs` run with `npm test` in `relay/`: token checks (good, expired, wrong project, forged), routing, refusal cases, message shape, and an end-to-end test against the real Firestore rules in the emulator. They use no network and no real credentials.
